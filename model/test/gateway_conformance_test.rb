# frozen_string_literal: true

require_relative "store_helper"

# The seam the models are built over and its one implementation, Gateway (keel Q2; the contract's
# 7; beret: the schemas dsm gives): each of its reads and writes is one call of the toolkit API,
# named exactly, over Transport::Fake; then the models' queries and writes as the calls they make
module StoreTest
  class GatewayTest < Minitest::Test
    ROWS = [{ "id" => "anfs-aaaa1", "state" => "ready", "blocked" => false, "depth" => 0 }].freeze

    def gateway(results = {}, &)
      @fake = Fake.new(results, &)
      Anfs::Model::Gateway.new(Anfs.client(transport: @fake))
    end

    def asked = @fake.asked.map { [it.method, it.params] }

    VIEW = Anfs::Model::Gateway::Read.new(view: "wim")

    def test_rows_are_the_store_engines_list_through_a_read
      g = gateway { ROWS }
      assert_equal ROWS, g.rows(VIEW, store: "mainstore1", where: ["state=ready", "id=anfs-aaaa1,anfs-aaaa2"])
      assert_equal [["dsm.record.list", { "store" => "mainstore1", "view" => "wim",
                                          "where" => ["state=ready", "id=anfs-aaaa1,anfs-aaaa2"] }]], asked
      g.rows(VIEW, store: "mainstore1")
      assert_equal({ "store" => "mainstore1", "view" => "wim" }, asked.last.last, "no where: none sent")
    end

    def test_rows_are_the_json_as_it_is_never_typed_and_a_page_is_its_rows
      g = gateway { |_, params, _| params["limit"] ? { "rows" => ROWS, "total" => 1 } : ROWS }
      row = g.rows(VIEW, store: "s").first
      assert_instance_of Hash, row
      assert_equal false, row["blocked"], "a column the record's declared result lacks is kept"
      assert_equal ROWS, g.send(:rows_of, { "rows" => ROWS, "total" => 1 })
    end

    def test_a_registers_records_are_their_fields_with_the_records_keys
      g = gateway do
        [{ "id" => "anfs-aaaa1", "path" => "items/a.md", "url" => "u", "blob" => "b1",
           "fields" => { "id" => "anfs-aaaa1", "title" => "T" } }]
      end
      rows = g.rows(Anfs::Model::Gateway::Read.new(register: "items"), store: "s", where: ["id=anfs-aaaa1"])
      assert_equal [["dsm.record.list", { "store" => "s", "type" => "items", "where" => ["id=anfs-aaaa1"] }]], asked
      assert_equal({ "id" => "anfs-aaaa1", "title" => "T", "path" => "items/a.md", "url" => "u", "store" => nil,
                     "version" => "b1", "commit" => nil }, rows.first)
    end

    def test_the_documents_are_the_document_list_with_their_front_matter_its_kinds_alone
      g = gateway do
        [{ "file" => "docs/n.md", "url" => "u", "updated" => "2026-12-01",
           "fields" => { "id" => "anfs-nnnn1", "kind" => "note" } }]
      end
      rows = g.rows(Anfs::Model::Gateway::Read.new(docs: true, kinds: %w[note adr]), store: "s", where: ["id=x"])
      assert_equal [["dsm.document.list", { "store" => "s", "front_matter" => true, "kind" => "note,adr" }]], asked,
                   "the document list takes no where: matched here"
      assert_equal "docs/n.md", rows.first["path"]
      assert_equal "note", rows.first["kind"]
    end

    def test_the_schemas_a_schema_a_stores_values_the_views_and_the_stores
      answers = { "dsm.schema.list" => [{ "schema" => "anfs/item", "hash" => "0123456789abcdef" }],
                  "dsm.schema.show" => ITEM_TYPE, "dsm.view.list" => VIEWS,
                  "dsm.store.show" => STORES["mainstore1"], "dsm.store.list" => { "rows" => STORES.values } }
      g = gateway { |method, _, _| answers.fetch(method) }
      assert_equal "anfs/item", g.schemas(store: "mainstore1").first["schema"]
      assert_equal "item", g.schema("anfs/item")["type"]
      assert_equal "item", g.values("anfs/item", store: "mainstore1")["type"]
      assert_equal %w[wim wim.units rsm], g.views
      assert_equal "mainstore1", g.store("main")["id"]
      assert_equal(%w[mainstore1 otherstor1], g.stores.map { it["id"] })
      assert_equal [["dsm.schema.list", { "store" => "mainstore1" }], ["dsm.schema.show", { "address" => "anfs/item" }],
                    ["dsm.schema.show", { "address" => "anfs/item", "store" => "mainstore1" }], ["dsm.view.list", {}],
                    ["dsm.store.show", { "store" => "main" }], ["dsm.store.list", {}]], asked
      g.store(nil)
      assert_equal ["dsm.store.show", {}], asked.last, "none named: the current directory's, as the tools take none"
    end

    def test_a_store_not_reachable_is_store_not_reachable_any_other_error_raises
      [1, 64, 69].each do |code|
        g = gateway { Fake.failed("dsm: no store zz", exit: code) }
        error = assert_raises(Anfs::Model::StoreNotReachable) { g.store("zz") }
        assert_match(/no store zz is reachable here \(dsm: no store zz\)/, error.message)
      end
      g = gateway { Fake.error("refused", code: -32_002) }
      assert_raises(Anfs::SDK::Refused) { g.store("zz") }
      g = gateway { Fake.unreachable("no anfsd") }
      assert_raises(Anfs::SDK::ConnectionError) { g.rows(VIEW, store: "s") }
    end

    def test_update_is_the_tools_with_the_version_read
      g = gateway { [{ "message" => "updated" }] }
      g.update("anfs/item", store: "s", id: "anfs-aaaa1", assignment: ["state=ready", "tags=a,b"], version: "v1")
      assert_equal [["wim.item.update", { "store" => "s", "id" => "anfs-aaaa1",
                                          "assignment" => ["state=ready", "tags=a,b"],
                                          "yes" => true, "if" => "v1" }]], asked
      g.update("anfs/item", store: "s", id: "anfs-aaaa1", assignment: ["state=ready"])
      refute asked.last.last.key?("if"), "no version read: no if"
      g = gateway { Fake.failed("changed since it was read", exit: 75) }
      assert_raises(Anfs::SDK::Stale) { g.update("anfs/item", store: "s", id: "x", assignment: [], version: "v0") }
    end

    def test_a_schema_no_tool_writes_is_read_only
      error = assert_raises(Anfs::Model::NotSupported) { gateway { [] }.update("anfs/adr", store: "s", id: "x", assignment: []) }
      assert_match(%r{anfs/adr is not written through the models}, error.message)
    end

    def test_every_call_is_counted_and_call_is_the_clients_typed
      g = gateway { |method, _, _| method == "wim.item.list" ? [{ "id" => "dsm", "kind" => "unit" }] : ROWS }
      g.rows(VIEW, store: "s")
      units = g.call("wim.item.list", { "store" => "s", "kind" => "unit" })
      assert_equal "dsm", units.first.id, "typed as the SDK types it"
      assert_equal 2, g.calls
    end

    # anfs-a58qo, cove: the units through the store engine's view of them (anfsd keeps it by
    # version, dsmd answers it), keyed by id (trinket Q2); a row that names no kind is the read's
    def test_the_units_are_the_view_wim_units_by_id
      g = gateway { [{ "id" => "dsm", "state" => "active", "items" => "2" }] }
      read = Anfs::Model::Gateway::Read.new(view: "wim.units", type: "document", kind: "unit")
      rows = g.rows(read, store: "s", where: ["id=dsm,ui", "state=active"])
      assert_equal [["dsm.record.list", { "store" => "s", "view" => "wim.units",
                                          "where" => ["id=dsm,ui", "state=active"] }]], asked
      assert_equal [{ "type" => "document", "kind" => "unit", "id" => "dsm", "state" => "active", "items" => "2" }],
                   rows
      g.rows(read, store: "s")
      assert_equal ["dsm.record.list", { "store" => "s", "view" => "wim.units" }], asked.last, "every unit: no where"
    end

    def test_it_reaches_only_its_client
      refute_includes Anfs::Model::Gateway.instance_methods(false), :socket
      source = File.read(File.expand_path("../lib/anfs/model/gateway.rb", __dir__))
      %w[UNIXSocket TCPSocket File.read Dir.glob sqlite IO.popen].each { refute_includes source, it }
    end
  end

  # The models' queries and writes as the gateway's calls (over the engine)
  class GatewayQueryTest < Case
    def test_what_the_store_engine_filters_is_sent_the_rest_matched_here
      @item.where(state: "ready", unit: "ui", priority: [1, 2], needs: nil, blocked: true,
                  created_at: Date.new(2026, 1, 1)..).to_a
      assert_equal ["dsm.record.list", { "store" => "mainstore1", "view" => "wim",
                                         "where" => ["state=ready", "unit_id=ui", "priority=1,2"] }], asked.last
    end

    def test_a_find_is_where_id
      @item.find("anfs-aaaa1")
      assert_equal ["dsm.record.list", { "store" => "mainstore1", "view" => "wim", "where" => ["id=anfs-aaaa1"] }],
                   asked.last
    end

    def test_no_key_named_is_no_call
      assert_equal([], calls { assert_empty @item.where(id: []).to_a })
    end

    def test_a_value_with_a_comma_is_matched_here
      assert_equal ["anfs-aaaa1"], @item.where(title: ["First", "a, b"]).pluck(:id)
      assert_equal({ "store" => "mainstore1", "view" => "wim" }, asked.last.last)
    end

    def test_load_is_the_store_its_schemas_each_shown_once_and_its_types_values
      seen = asked.map(&:first)
      assert_equal ["dsm.store.show", "dsm.schema.list"], seen.first(2)
      shows = asked.select { it.first == "dsm.schema.show" }
      assert_equal(%w[anfs/record anfs/item anfs/document anfs/unit anfs/report anfs/adr],
                   shows.reject { it.last.key?("store") }.map { it.last["address"] })
      assert_equal([%w[anfs/item mainstore1], %w[anfs/document mainstore1]],
                   shows.select { it.last.key?("store") }.map { it.last.values_at("address", "store") }.sort.reverse)
      assert_includes seen, "dsm.view.list"
    end

    def test_a_write_is_the_tools_and_the_row_read_again
      item = @item.find("anfs-aaaa1")
      seen = calls { item.update!(state: "ready") }
      assert_equal %w[wim.item.update dsm.record.list], seen
      assert_equal "ready", item.state
      assert_equal @engine.version(@engine.items["mainstore1"]["anfs-aaaa1"]), item.version
    end
  end
end
