# frozen_string_literal: true

require "test_helper"

# Views::Shell, the layout every app's is: its hooks, its places, its rail when the app has one
class ShellTest < UiTest
  class WithRail < Views::Shell
    private

    def places
      [Views::Shell::Place.new(key: :home, label: "Home", href: "/", icon: :home),
       Views::Shell::Place.new(key: :nodes, label: "Nodes", href: "/nodes", icon: :system)]
    end

    def rail_menu
      nodes = Views::Rail::Entry.new(label: "Nodes", href: "/nodes", icon: :system)
      Views::Rail::Menu.new(home: Views::Rail::Entry.new(label: "Home", href: "/", icon: :home),
                            sections: [Views::Rail::Section.new(key: :fleet, label: "Fleet", entries: [nodes])],
                            path: "/nodes")
    end
  end

  def page(klass = Views::Shell, **)
    klass.new(title: "Nodes", show: "nodes", nonce: "n0", content: Views::Markdown.new("x"), **).call
  end

  test "titles the page with the app's brand, and has no rail unless the app gives one" do
    html = page

    assert_has html, "<title>Nodes · kit</title>", '<a href="#main" class="skip-link">'
    refute_has html, "md:pl-14", 'class="rail"'
  end

  test "draws the app's places in the top bar and the tab bar, and its rail" do
    html = page(WithRail)

    assert_has html, 'class="md:pl-14 lg:pl-60"', 'aria-label="Places (rail)"', 'href="/nodes"', ">Fleet<"
  end

  class WithBadge < Views::Shell
    private

    def badge_count = 7
  end

  # anfs-k8nhl: the installed app's badge and its reload when another process serves it
  test "puts the app's count on <body> for the badge, 0 when it gives none, and the serving process" do
    assert_has page(WithBadge), 'data-controller="keys link-status badge reload"', 'data-badge-count-value="7"',
               %(data-reload-served-value="#{Anfs::UIKit.boot}")
    assert_has page, 'data-badge-count-value="0"',
               %(<span id="anfs-served" hidden data-reload-target="served" data-served="#{Anfs::UIKit.boot}"></span>)
  end

  test "has no page updates when told" do
    refute_has page(updates: false), "/updates/"
    assert_has page, 'src="/updates/nodes"' # which page is the path's (anfs-ucuop), never ?show=
    refute_has page, "show="
  end
end
