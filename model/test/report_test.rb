# frozen_string_literal: true

require_relative "store_helper"

# The report (Quire 2, scholar anfs-9w5zq): a kind of its own, built from the store's report type
# (rsm.report_type.show) beside the item's, read through rsm's view (dsm.record.list {view: rsm}:
# rsm report list's rows); its item_ids an association whose inverse is item.reports; written by
# rsm alone, so read only
module StoreTest
  class ReportSchemaTest < Minitest::Test
    def schema = Anfs::Model::Quire::Schema.new(ITEM_TYPE, REPORT_TYPE)

    def test_each_type_is_a_kind_and_the_inverse_spans_them
      report = schema.kind(:report)
      assert_equal %w[item report], schema.kinds.keys
      assert_equal %w[reports id], [report.plural, report.key]
      assert_equal REPORT_TYPE["fields"], report.fields.keys
      assert_equal [[], []], [report.kinds, report.states], "a snapshot: no kinds, no workflow"
      assert_equal %w[type id title], report.required
      assert_equal "report", report.discriminator
      assert_equal([%w[item_ids items has_many_by_ids item], %w[done_item_ids done_items has_many_by_ids item],
                    %w[dropped_item_ids dropped_items has_many_by_ids item],
                    %w[added_item_ids added_items has_many_by_ids item],
                    %w[child_report_ids child_report_ids has_many_by_ids report]],
                   report.associations.map { [it.field, it.name, it.macro.to_s, it.class_name] })
      assert_equal %w[item_ids], schema.inverses_of(:item).select { it.owner == "report" }.map(&:field)
      assert_equal ["unit"], schema.other_kinds
      assert_equal [{ "type" => "number", "minimum" => 0, "maximum" => 1 }, { "type" => "null" }],
                   report.field("coverage").one_of, "its own $defs resolved"
    end

    def test_its_digest_is_the_types
      refute_equal Anfs::Model::Quire::Schema.new(ITEM_TYPE).digest, schema.digest
      assert_equal schema.digest, Anfs::Model::Quire::Schema.new(ITEM_TYPE, REPORT_TYPE).digest
    end
  end

  class ReportTest < Case
    def report = @registry.model(:report)

    def test_reports_are_read_through_rsms_view
      assert_equal %w[anfs-rrrr1 anfs-rrrr2], report.all.map(&:id)
      assert_equal({ "store" => "mainstore1", "view" => "rsm" }, asked.last.last)
      last = report.find("anfs-rrrr2")
      assert_equal "Release notes, 2026-12-29", last.name, "its name, derived by the view"
      assert_equal "anfs/release-notes", last.report_definition
      assert_equal 1, last.findings_count
      assert_in_delta 0.9, last.coverage
      assert_equal %w[anfs-rrrr1 anfs-rrrr2], @store.current.reports.map(&:id)
      assert_equal ["anfs-rrrr1"], report.where(item_ids: "anfs-aaaa1").map(&:id)
    end

    def test_a_field_the_view_lacks_is_its_front_matter_read_back_typed
      r = report.find("anfs-rrrr1")
      assert r.unread?("claims_count")
      assert_equal 2, r.claims_count, "the index's text read back as the schema's integer"
      assert_equal [{ "check" => "untrailered", "severity" => "minor", "subject" => "kernel" }], r.findings
      assert_equal({ "store" => "mainstore1", "type" => "reports", "where" => ["id=anfs-rrrr1"] }, asked.last.last)
    end

    def test_its_items_and_their_inverse
      r = report.find("anfs-rrrr1")
      assert_equal %w[anfs-aaaa1 anfs-aaaa4], r.items.map(&:id)
      assert_equal %w[anfs-aaaa4], r.done_items.map(&:id)
      assert_equal %w[anfs-rrrr1 anfs-rrrr2], @item.find("anfs-aaaa4").reports.map(&:id)
      assert_equal [], @item.find("anfs-aaaa2").reports.to_a
    end

    def test_a_rollups_child_reports_are_global_ids_into_their_stores
      ids = report.find("anfs-rrrr2").child_report_ids
      assert_equal ["gid://otherstor1/Report/rws-rrrr9"], ids.map(&:to_s)
    end

    def test_a_report_that_names_no_store_is_still_the_stores_it_is_read_from
      r = report.in("otherstor1").preload(:done_items).where(id: "rws-rrrr9").first
      assert_equal "otherstor1", r.store_id, "the store it was read from, never its store_id field"
      assert_nil r["store_id"]
      assert_equal ["Summary", []], [r.title, r.done_items.to_a]
      assert_equal "gid://otherstor1/Report/rws-rrrr9", r.to_gid.to_s
    end

    def test_a_report_is_read_only
      r = report.find("anfs-rrrr1")
      assert_raises(Anfs::Model::NotSupported) { r.update!(audience: "team") }
      assert_empty @engine.writes
    end
  end

  # A machine without rsm (its method not found): the models are the item's alone
  class NoReportTypeTest < Minitest::Test
    def test_the_report_kind_is_left_out
      engine = Engine.new
      fake = Anfs::SDK::Transport::Fake.new do |method, params, _|
        next Fake.error("no #{method}", code: -32_601) if method == "rsm.report_type.show"

        engine.call(method, params)
      end
      registry = Anfs::Model::Registry.new(store: "main", client: Anfs.client(transport: fake))
      assert_equal(%w[item], registry.classes.map { it.kind.name })
      refute registry.model(:item).reflections.key?("reports")
    ensure
      Anfs::Model::Registry.current = nil
    end
  end
end
