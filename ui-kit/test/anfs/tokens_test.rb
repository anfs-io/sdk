# frozen_string_literal: true

require "test_helper"
require "anfs/tokens"

# The design tokens as data (anfs-1fws Q8: DTCG is the source of truth; elk Q9's roles):
# design/tokens/ in DTCG 2025.10's shapes, public/tokens.css their build, the roles' contrast
class TokensTest < UiTest
  SETS = Anfs::Tokens.load
  # Text on the surfaces it sits on, 4.5:1 (WCAG AA); a mark (a bar's segment, a lit path) 3:1
  # (the accent, primary: links and the selected tab; the states: the legend and the marks, AA as text)
  TEXT = %w[foreground ink-2 ink-3 you primary state-ready state-active state-blocked state-waiting
            state-done].freeze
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

  test "the base set: the radii, the motion by kind (an exit shorter than its entry), the faces" do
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
    # the faces, Geist's, self-hosted with their licence (elk Q10)
    assert_equal "Geist", base.fetch("type.sans").value.first
    assert_equal "Geist Mono", base.fetch("type.mono").value.first
    %w[Geist-Variable.woff2 GeistMono-Variable.woff2 OFL.txt].each do |file|
      assert File.file?(File.expand_path("../../public/fonts/#{file}", __dir__)), file
    end
    styles = File.read(File.expand_path("../../public/styles.css", __dir__))
    assert_includes styles, 'src: url("/fonts/Geist-Variable.woff2") format("woff2")'
  end

  test "text 4.5:1 and marks 3:1 on paper, surface and muted, light and dark" do
    %w[light dark].each do |theme|
      context = SETS.fetch("base").merge(SETS.fetch(theme)) # (the themes' primary names the accent's)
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

  test "the accent is a modifier: each of its contexts the themes' primary, the default the logo's indigo" do
    assert_equal %w[indigo teal blue], Anfs::Tokens.accents
    assert_includes Anfs::Tokens.css, "--accent-light: oklch(0.457 0.24 277);"
    teal = Anfs::Tokens.css(Anfs::Tokens.load(accent: "teal"))
    assert_includes teal, "--accent-light: oklch(0.511 0.096 186.4);"
    assert_includes teal, "--primary: light-dark(var(--accent-light), var(--accent-dark));"
    %w[indigo teal blue].each do |accent|
      sets = Anfs::Tokens.load(accent:)
      %w[light dark].each do |theme|
        context = sets.fetch("base").merge(sets.fetch(theme))
        %w[background card paper].each do |surface|
          ratio = Anfs::Tokens.contrast(context, "color.primary", "color.#{surface}")
          assert_operator ratio, :>=, 4.5, "#{accent} #{theme}: primary on #{surface} is #{ratio}:1"
        end
        ratio = Anfs::Tokens.contrast(context, "color.primary-foreground", "color.primary")
        assert_operator ratio, :>=, 4.5, "#{accent} #{theme}: a primary button's text is #{ratio}:1"
      end
    end
    assert_raises(ArgumentError) { Anfs::Tokens.load(accent: "puce") }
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
