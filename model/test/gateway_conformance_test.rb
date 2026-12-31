# frozen_string_literal: true

require_relative "store_helper"

# The seam the models are built over and its one implementation, Gateway (keel Q2; the contract's
# 7, its word pending the person: a rename is this file's name and the class's): each of its reads
# and writes is one call of the toolkit API, named exactly, over Transport::Fake; then the
# models' queries and writes as the calls they make
module StoreTest
  class GatewayTest < Minitest::Test
    ROWS = [{ "id" => "anfs-aaaa1", "state" => "ready", "blocked" => false, "depth" => 0 }].freeze

    def gateway(results = {}, &)
      @fake = Fake.new(results, &)
      Anfs::Model::Gateway.new(Anfs.client(transport: @fake))
    end

    def asked = @fake.asked.map { [it.method, it.params] }

    def test_rows_are_the_store_engines_list_with_the_kinds_view
      g = gateway { ROWS }
      assert_equal ROWS, g.rows("item", store: "mainstore1", where: ["state=ready", "id=anfs-aaaa1,anfs-aaaa2"])
      assert_equal [["dsm.record.list", { "store" => "mainstore1", "view" => "wim",
                                          "where" => ["state=ready", "id=anfs-aaaa1,anfs-aaaa2"] }]], asked
      g.rows("item", store: "mainstore1")
      assert_equal({ "store" => "mainstore1", "view" => "wim" }, asked.last.last, "no where: none sent")
    end

    def test_rows_are_the_json_as_it_is_never_typed_and_a_page_is_its_rows
      g = gateway { |_, params, _| params["limit"] ? { "rows" => ROWS, "total" => 1 } : ROWS }
      row = g.rows("item", store: "s").first
      assert_instance_of Hash, row
      assert_equal false, row["blocked"], "a column the record's declared result lacks is kept"
      assert_equal ROWS, g.send(:rows_of, { "rows" => ROWS, "total" => 1 })
    end

    def test_records_are_the_store_engines_front_matter_by_type
      g = gateway { [{ "id" => "anfs-aaaa1", "fields" => { "priority" => "1" } }] }
      g.records("item", store: "s", where: ["id=anfs-aaaa1"])
      assert_equal [["dsm.record.list", { "store" => "s", "type" => "items", "where" => ["id=anfs-aaaa1"] }]], asked
    end

    def test_the_item_type_and_the_stores
      answers = { "wim.type.show" => ITEM_TYPE, "dsm.store.show" => STORES["mainstore1"],
                  "dsm.store.list" => { "rows" => STORES.values } }
      g = gateway { |method, _, _| answers.fetch(method) }
      assert_equal "item", g.item_type(store: "mainstore1")["name"]
      assert_equal "mainstore1", g.store("main")["id"]
      assert_equal(%w[mainstore1 otherstor1], g.stores.map { it["id"] })
      assert_equal [["wim.type.show", { "store" => "mainstore1" }], ["dsm.store.show", { "store" => "main" }],
                    ["dsm.store.list", {}]], asked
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
      assert_raises(Anfs::SDK::ConnectionError) { g.rows("item", store: "s") }
    end

    def test_update_is_the_tools_with_the_version_read
      g = gateway { [{ "message" => "updated" }] }
      g.update("item", store: "s", id: "anfs-aaaa1", assignment: ["state=ready", "tags=a,b"], version: "v1")
      assert_equal [["wim.item.update", { "store" => "s", "id" => "anfs-aaaa1",
                                          "assignment" => ["state=ready", "tags=a,b"],
                                          "yes" => true, "if" => "v1" }]], asked
      g.update("item", store: "s", id: "anfs-aaaa1", assignment: ["state=ready"])
      refute asked.last.last.key?("if"), "no version read: no if"
      g = gateway { Fake.failed("changed since it was read", exit: 75) }
      assert_raises(Anfs::SDK::Stale) { g.update("item", store: "s", id: "x", assignment: [], version: "v0") }
    end

    def test_a_kind_with_no_view_declared_is_refused
      error = assert_raises(ArgumentError) { gateway { [] }.rows("feature", store: "s") }
      assert_match(/no view declared for feature/, error.message)
    end

    def test_every_call_is_counted_and_call_is_the_clients_typed
      g = gateway { |method, _, _| method == "wim.item.list" ? [{ "unit" => "dsm", "kind" => "unit" }] : ROWS }
      g.rows("item", store: "s")
      units = g.call("wim.item.list", { "store" => "s", "kind" => "unit" })
      assert_equal "dsm", units.first.unit, "typed as the SDK types it"
      assert_equal 2, g.calls
    end

    # anfs-a58qo, cove: the units (Quire's document of kind unit) through the store engine's view of
    # them (anfsd keeps it by version, dsmd answers it), its key unit asked and read as their id
    def test_the_units_are_the_view_wim_units_their_key_their_id
      g = gateway { [{ "unit" => "dsm", "state" => "active", "items" => "2" }] }
      rows = g.rows("unit", store: "s", where: ["id=dsm,ui", "state=active"])
      assert_equal [["dsm.record.list", { "store" => "s", "view" => "wim.units",
                                          "where" => ["unit=dsm,ui", "state=active"] }]], asked
      assert_equal [{ "id" => "dsm", "state" => "active", "items" => "2" }], rows
      g.rows("unit", store: "s")
      assert_equal ["dsm.record.list", { "store" => "s", "view" => "wim.units" }], asked.last, "every unit: no where"
      g.records("unit", store: "s", where: ["id=dsm"])
      assert_equal ["dsm.record.list", { "store" => "s", "type" => "units", "where" => ["id=dsm"] }], asked.last,
                   "their front matter by id"
    end

    def test_the_types_the_item_type_first_then_the_document_and_report_types
      answers = { "wim.type.show" => ->(p) { p["type"] == "document" ? DOCUMENT_TYPE : ITEM_TYPE },
                  "rsm.report_type.show" => ->(_) { REPORT_TYPE } }
      g = gateway { |method, params, _| answers.fetch(method).call(params) }
      assert_equal "item", g.item_type(store: "s")["name"]
      assert_equal(%w[document report], g.types(store: "s").map { it["name"] })
      assert_equal [["wim.type.show", { "store" => "s" }], ["wim.type.show", { "type" => "document", "store" => "s" }],
                    ["rsm.report_type.show", { "store" => "s" }]], asked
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

    def test_load_is_four_calls_the_store_its_item_document_and_report_types
      assert_equal [["dsm.store.show", { "store" => "main" }], ["wim.type.show", { "store" => "mainstore1" }],
                    ["wim.type.show", { "type" => "document", "store" => "mainstore1" }],
                    ["rsm.report_type.show", { "store" => "mainstore1" }]], asked.first(4)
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
