# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# A list's page (anfs-gptfs Q18): limit, after or offset given, a list method's result is a Page of
# its rows, typed as the list's, which reads the next pages by the same call after its cursor
class PageTest < Minitest::Test
  ROWS = (1..5).map { { "id" => "acme-p00#{it}", "title" => "Page #{it}", "state" => "ready" } }.freeze

  # wim.item.list paged as core's table.sh pages it: after a cursor (the id) or an offset, limit rows
  def fake
    Anfs::SDK::Transport::Fake.new do |_method, params, _streaming|
      start = params["after"] ? ROWS.index { it["id"] == params["after"] } + 1 : params.fetch("offset", 0).to_i
      limit = params["limit"]&.to_i
      next ROWS unless limit || params.key?("after") || params.key?("offset")

      rows = ROWS[start, limit || ROWS.size] || []
      page = { "rows" => rows, "total" => ROWS.size }
      page["offset"] = start unless params.key?("after")
      page["next_cursor"] = rows.last["id"] if limit && start + limit < ROWS.size
      page
    end
  end

  def test_an_unpaged_list_is_its_rows
    rows = Anfs.client(transport: fake).wim.item.list(store: "acme")

    assert_instance_of Array, rows
    assert_equal "acme-p001", rows.first.id
  end

  def test_a_page_by_offset_typed_rows_total_offset_next_cursor
    page = Anfs.client(transport: fake).wim.item.list(store: "acme", limit: 2, offset: 2)

    assert_instance_of Anfs::SDK::Page, page
    assert_instance_of Anfs::SDK::Tools::Wim::Item::ListResult, page.rows.first
    assert_equal %w[acme-p003 acme-p004], page.map(&:id)
    assert_equal [5, 2, "acme-p004"], [page.total, page.offset, page.next_cursor]
    assert_predicate page, :more?
    assert_predicate page.rows, :frozen?
  end

  def test_each_page_follows_the_cursor_with_the_same_call
    transport = fake
    pages = Anfs.client(transport:).wim.item.list(store: "acme", state: "ready", limit: 2).each_page.to_a

    assert_equal([%w[acme-p001 acme-p002], %w[acme-p003 acme-p004], %w[acme-p005]], pages.map { it.map(&:id) })
    assert_nil pages.last.next_cursor
    assert_nil pages.last.next_page
    # the next pages: the same params, after the cursor, no offset
    assert_equal [{ "store" => "acme", "state" => "ready", "limit" => 2, "after" => "acme-p002" },
                  { "store" => "acme", "state" => "ready", "limit" => 2, "after" => "acme-p004" }],
                 transport.asked.drop(1).map(&:params)
  end

  def test_from_a_page_and_not
    page = Anfs::SDK::Page.from({ "rows" => [{ "a" => 1 }], "total" => 1 })

    assert_equal({ rows: [{ "a" => 1 }], total: 1, offset: nil, next_cursor: nil }, page.to_h)
    assert_raises(ArgumentError) { Anfs::SDK::Page.new(rows: [], next_cursor: "x").next_page }
    assert_equal [1], Anfs::SDK::Page.from([1])
  end
end
