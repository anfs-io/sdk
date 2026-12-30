# frozen_string_literal: true

require "test_helper"
require "anfs/tokens"

# The design tokens as data (anfs-1fws Q8: DTCG is the source of truth; elk Q9's roles):
# design/tokens/ in DTCG 2025.10's shapes, public/tokens.css their build, the roles' contrast
class TokensTest < UiTest
  SETS = Anfs::Tokens.load
  # Text on the surfaces it sits on, 4.5:1 (WCAG AA); a mark (a bar's segment, a lit path) 3:1
  TEXT = %w[foreground ink-2 ink-3 you].freeze
  SURFACES = %w[paper background card muted-surface].freeze
  MARKS = %w[mute accent-strong].freeze

  test "public/tokens.css is what design/tokens/ builds (bin/tokens)" do
    assert_equal Anfs::Tokens.css, File.read(Anfs::Tokens::CSS), "run bin/tokens"
  end

  test "every colour has a light and a dark value, in DTCG's colour shape or an alias" do
    light, dark = SETS.values_at("light", "dark")
    assert_equal light.keys.sort, dark.keys.sort
    light.merge(dark).each_value do |token|
      assert token.color?, token.path
      value = token.value
      next assert_match(Anfs::Tokens::ALIAS, value, token.path) if value.is_a?(String)

      assert_equal "oklch", value["colorSpace"], token.path
      assert_equal 3, value["components"].size, token.path
    end
  end

  test "elk Q9's roles are there, on the variables Tailwind maps (bg-paper, text-ink-3, ...)" do
    css = File.read(Anfs::Tokens::CSS)
    tailwind = File.read(File.join(Anfs::UIKit::ASSETS, "app.tailwind.css"))
    %w[paper ink-2 ink-3 line-soft you you-surface accent-strong].each do |role|
      assert_match(/^  --#{role}: /, css)
      assert_includes tailwind, "--color-#{role}: var(--#{role});"
    end
    assert_includes css, "--ink-3: var(--muted-foreground);"
  end

  test "the base set: the radii, the motion by kind (an exit shorter than its entry), the mono face" do
    css = File.read(Anfs::Tokens::CSS)
    { "--radius" => "0.625rem", "--radius-panel" => "12px", "--radius-control" => "8px", "--radius-chip" => "5px",
      "--motion-ease-enter" => "cubic-bezier(0.16, 1, 0.3, 1)", "--motion-sheet-in" => "240ms" }.each do |name, value|
      assert_includes css, "  #{name}: #{value};"
    end
    base = SETS.fetch("base")
    %w[popover dialog sheet backdrop collapsible].each do |kind|
      entry, exit = %w[in out].map { base.fetch("motion.#{kind}-#{it}").value.fetch("value") }
      assert_operator exit, :<, entry, kind
    end
    assert_equal "fontFamily", base.fetch("type.mono").type
  end

  test "text 4.5:1 and marks 3:1 on paper, surface and muted, light and dark" do
    %w[light dark].each do |theme|
      context = SETS.fetch(theme)
      SURFACES.each do |surface|
        TEXT.each do |text|
          ratio = Anfs::Tokens.contrast(context, "color.#{text}", "color.#{surface}")
          assert_operator ratio, :>=, 4.5, "#{theme}: #{text} on #{surface} is #{ratio}:1"
        end
      end
      %w[paper card].each do |surface|
        MARKS.each do |mark|
          ratio = Anfs::Tokens.contrast(context, "color.#{mark}", "color.#{surface}")
          assert_operator ratio, :>=, 3, "#{theme}: #{mark} on #{surface} is #{ratio}:1"
        end
      end
      assert_operator Anfs::Tokens.contrast(context, "color.you", "color.you-surface"), :>=, 4.5, theme
    end
  end

  test "an alias is var() of the token it names; an unknown one, a colour in one theme only, refused" do
    assert_includes Anfs::Tokens.css, "--accent-strong: var(--primary);"
    broken = SETS.merge("dark" => SETS.fetch("dark").except("color.paper"))
    assert_raises(ArgumentError) { Anfs::Tokens.css(broken) }
    token = Anfs::Tokens::Token.new(path: "color.x", type: "color", value: "{color.nothing}", description: nil,
                                    css: "--x")
    assert_raises(ArgumentError) { Anfs::Tokens.value(token, {}) }
  end
end
