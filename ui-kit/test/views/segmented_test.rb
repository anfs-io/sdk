# frozen_string_literal: true

require "test_helper"

# Views::Segmented (elk Q9: the items' views) and Views::Empty (an empty state with its next step),
# and ListTable's "nothing matches" on it
class SegmentedTest < UiTest
  test "a link per segment, the current one aria-current, a count as a chip, in a labelled nav" do
    html = Views::Segmented.new(segments: [["List", "/items"], ["Graph", "/items/graph", 12]],
                                current: "/items/graph", label: "Items").call
    assert_match(/<nav aria-label="Items" class="segmented /, html)
    assert_match(%r{<a href="/items" class="segmented-item [^"]*">List</a>}, html)
    graph = %r{<a href="/items/graph" aria-current="page" class="segmented-item [^"]*">Graph<span class="chip">12<}
    assert_match(graph, html)
    assert_equal 1, html.scan("aria-current").size
  end

  test "mono: the segments in the mono face (a window picker)" do
    html = Views::Segmented.new(segments: [["14d", "?since=14d"], ["30d", "?since=30d"]], current: "?since=14d",
                                mono: true).call
    assert_equal 2, html.scan("font-mono text-xs").size
  end

  test "an Empty says what is empty and what to do, with its action" do
    html = Views::Empty.new(title: "No open item", description: "dsm item create adds one.").call { "Clear" }
    assert_match(/data-slot="empty"/, html)
    assert_includes html, "No open item"
    assert_includes html, "dsm item create adds one."
    assert_includes html, ">Clear<"
    compact = Views::Empty.new(title: "None", compact: true, class: "x-none").call
    assert_match(/class="[^"]*empty-state items-start[^"]*x-none/, compact)
    refute_includes compact, "p-8"
  end

  class Filters < Anfs::Facets
    facet "status", "Status"
  end

  class Table < Views::ListTable
    COLUMNS = [Column.new(key: "id", label: "ID", sort: false)].freeze

    def initialize(**) = super(name: "things", noun: "things", path: "/things", columns: COLUMNS, **)

    private

    def row(thing) = tr { td { thing.id } }
  end

  Row = Data.define(:id, :status)

  test "ListTable's nothing matches is an Empty: Clear the filters its action when a filter is set" do
    rows = [Row.new(id: "a", status: "ok")]
    filtered = Table.new(filters: Filters.parse("q=zzz", rows)).call
    assert_includes filtered, %(data-slot="empty")
    assert_includes filtered, "things-none"
    assert_includes filtered, "No thing matches."
    assert_includes filtered, "A filter hides the rest."
    assert_match(%r{<a href="/things"[^>]*>Clear the filters</a>}, filtered)
    none = Table.new(filters: Filters.parse("", [])).call
    assert_includes none, "No thing matches."
    refute_includes none, "Clear the filters"
  end
end
