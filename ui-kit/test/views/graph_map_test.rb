# frozen_string_literal: true

require "test_helper"

# Views::GraphMap (elk Q4, Q5) and Views::Peek (Q7): the map's cards placed by the layout, its
# edges, the first selection lit, the bar; the narrow list's text; the empty map; the peek's dialog
class GraphMapTest < UiTest
  Card = Views::GraphMap::Card

  CARDS = [Card.new(id: "a", step: 0, title: "Start here", href: "/items/a", status: "ready", reasons: ["Makes b ready"]),
           Card.new(id: "b", step: 1, blockers: ["a"], title: "Then this", href: "/items/b", reasons: ["Blocked by a"]),
           Card.new(id: "c", step: 1, blockers: ["a"], title: "And this", href: "/items/c", outside: true),
           Card.new(id: "i", step: 0, title: "On its own", href: "/items/i", status: "ready"),
           Card.new(id: "s", step: nil, title: "In a loop", href: "/items/s")].freeze

  def html(**) = Views::GraphMap.new(cards: CARDS, **).call

  test "the cards over the edges in one SVG, each placed by the layout, the columns' heads counted" do
    page = html(recommended: "a")
    assert_match(/<svg class="graph-canvas" width="432" height="232" role="group"/, page)
    assert_match(%r{<foreignObject x="0" y="85" width="194" height="84"><button type="button" class="graph-card"[^>]*data-id="a"}, page)
    assert_match(/<foreignObject x="234" y="36" width="194" height="84"><button[^>]*data-id="[bc]"/, page)
    assert_match(/<foreignObject x="234" y="134" width="194" height="84"><button[^>]*data-id="[bc]"/, page)
    assert_match(/Now<span class="chip">1<\/span>/, page)
    assert_match(/1 step away<span class="chip">2<\/span>/, page)
    assert_equal 2, page.scan('class="graph-edge"').size
    assert_match(/<g class="graph-edges" aria-hidden="true">/, page)
  end

  test "the recommended card selected with none asked, its path lit, the bar saying why; at: another" do
    page = html(recommended: "a")
    assert_match(/aria-pressed="true"[^>]*data-id="a"/, page)
    assert_match(/data-graph-target="edge" data-from="a" data-to="b" data-lit="true"/, page)
    assert_includes page, "a · Start here ↗"
    assert_includes page, "Recommended · Makes b ready"
    page = html(recommended: "a", at: "b")
    assert_match(/aria-pressed="true"[^>]*data-id="b"/, page)
    assert_match(/data-from="a" data-to="c" data-lit="false"/, page)
    assert_match(/data-graph-target="blocker" data-action="graph#showBlocker" data-id="a"/, page)
    assert_match(/data-id="b"[^>]*data-up="a" data-down=""/, page)
  end

  test "an at that is no card falls back to the recommended; the bar's link opens the peek" do
    page = html(recommended: "a", at: "nope")
    assert_match(%r{<a href="/items/a" class="graph-bar-link" data-peek="a"}, page)
  end

  test "independent items a dense list of peek links; the unresolved apart; outside the filter said" do
    page = html
    assert_match(%r{<section class="graph-independent">.*Independent<span class="chip">1</span>}m, page)
    assert_match(%r{<a href="/items/i" class="graph-row" data-peek="i"}, page)
    assert_match(/Unresolved<span class="chip">1<\/span>/, page)
    assert_includes page, "Outside the filter"
  end

  test "the narrow list: the same cards stacked, each saying what blocks it" do
    stacked = html[%r{<div class="graph-stacked">.*?</div></section></div>}m]
    assert stacked
    assert_includes stacked, "Blocked by a"
    assert_equal 3, stacked.scan('class="graph-card"').size
  end

  test "no card: the Empty, with the caller's words and action" do
    page = Views::GraphMap.new(cards: [], empty: { title: "No open item", description: "Clear a filter." }).call { "Clear" }
    assert_includes page, %(data-slot="empty")
    assert_includes page, "No open item"
    assert_includes page, ">Clear<"
    refute_includes page, "graph-bar"
  end

  test "the peek: a modal dialog, its frame the record's, Expand and Close, the page's ?item= to open" do
    page = Views::Peek.new(href: "/items/__ID__", open: "a").call
    assert_match(/<dialog class="peek" aria-label="Item" data-controller="peek"/, page)
    assert_includes page, %(data-peek-href-value="/items/__ID__")
    assert_includes page, %(data-peek-open-value="a")
    assert_match(%r{<a href="/items/a" class="peek-expand" data-peek-target="expand" target="_top">Expand</a>}, page)
    assert_match(/<button type="button" class="peek-close" aria-label="Close"/, page)
    assert_match(/<turbo-frame id="peek" class="peek-body" target="_top"/, page)
    closed = Views::Peek.new(href: "/items/__ID__").call
    assert_includes closed, %(data-peek-open-value="")
  end
end
