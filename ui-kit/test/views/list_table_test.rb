# frozen_string_literal: true

require "test_helper"

# Views::ListTable's columns (anfs-9oniv): with a main column, the layout is auto and the main
# column takes the free width (app.tailwind.css's list-fit, by data-main), the others their
# content's; with none, the fixed layout of the declared widths
class ListTableTest < UiTest
  class Filters < Anfs::Facets
    facet "status", "Status"
    sorts [Anfs::Sort::Column.new(key: "id", label: "ID", value: :id.to_proc),
           Anfs::Sort::Column.new(key: "title", label: "Title", value: :title.to_proc),
           Anfs::Sort::Column.new(key: "status", label: "Status", value: :status.to_proc)]
  end

  class Table < Views::ListTable
    def initialize(columns:, **) = super(name: "things", noun: "things", path: "/things", columns:, **)

    private

    def row(thing)
      tr do
        td { thing.id }
        td { thing.title }
        td { thing.status }
      end
    end
  end

  Row = Data.define(:id, :title, :status)
  ROWS = [Row.new(id: "a1", title: "A title much longer than any column", status: "ok")].freeze
  MAIN = [Views::ListTable::Column.new(key: "id", label: "ID"),
          Views::ListTable::Column.new(key: "title", label: "Title", main: true),
          Views::ListTable::Column.new(key: "status", label: "Status")].freeze
  FIXED = [Views::ListTable::Column.new(key: "id", label: "ID", width: "w-44"),
           Views::ListTable::Column.new(key: "title", label: "Title"),
           Views::ListTable::Column.new(key: "status", label: "Status", width: "w-24")].freeze

  def html(columns) = Table.new(filters: Filters.parse("", ROWS), columns:).call
  def table_tag(page) = page[/<table [^>]*>/]

  test "with a main column, lays the table out auto, the main column's place in data-main" do
    tag = table_tag(html(MAIN))

    assert_match(/class="[^"]*\bthings-table list-fit table-auto max-sm:block\b/, tag)
    assert_includes tag, 'data-main="2"'
    refute_includes tag, "table-fixed"
  end

  test "puts the table in a box that is a container, so a column hides by the list's width" do
    assert_match(/<div class="things-list @container /, html(MAIN))
  end

  test "with none, keeps the fixed layout of the declared widths, and no data-main" do
    page = html(FIXED)

    assert_match(/class="[^"]*\bthings-table table-fixed max-sm:block\b/, table_tag(page))
    refute_includes table_tag(page), "data-main"
    refute_includes table_tag(page), "list-fit"
    assert_match(/<th [^>]*class="[^"]*\bw-44\b/, page)
  end

  test "the toolkit's Tailwind sizes a main column's table: content widths, the main column the rest" do
    css = File.read(File.expand_path("../../assets/app.tailwind.css", __dir__))

    assert_includes css, ".list-fit > :is(thead, tbody) > tr > :is(th, td) { white-space: nowrap; }"
    assert_includes css, ".list-fit > thead > tr > th { width: 1px; }"
    (1..8).each do |n|
      assert_includes css, %(.list-fit[data-main="#{n}"] > tbody > tr > td:nth-child(#{n}))
    end
    assert_match(/width: 100%; max-width: 0;/, css)
  end
end
