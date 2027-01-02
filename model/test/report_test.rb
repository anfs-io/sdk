# frozen_string_literal: true

require_relative "store_helper"

# The report (anfs/report, scholar anfs-9w5zq; treasure, anfs-ax51s; beret Decided 25): a schema
# built on anfs/document, its class Anfs::Report (a delegate of the document: its own fields, the
# document's delegated), read through rsm's view (dsm.record.list {view: rsm}: rsm report list's
# rows); its item_ids an association whose inverse is item.reports (the document's inverse,
# named after the schema); written by rsm alone, so read only
module StoreTest
  class ReportSchemaTest < Minitest::Test
    def schema
      Anfs::Model::Quire::Schema.new(*SCHEMAS.values_at("anfs/record", "anfs/item", "anfs/document", "anfs/unit",
                                                        "anfs/report"))
    end

    def report_fields
      SCHEMAS["anfs/report"]["schema"]["properties"].select do |_, p|
        (p["x-anfs-kinds"] || ["report"]).include?("report")
      end.keys
    end

    def test_a_schema_built_on_the_document_and_the_inverse_named_for_it
      report = schema.kind(:report)
      assert_equal %w[item record document unit report], schema.kinds.keys, "the item type first: a workflow reads it"
      assert_equal %w[reports id], [report.plural, report.key]
      assert_equal report_fields, report.fields.keys
      assert_equal [%w[report], []], [report.kinds, report.states], "a snapshot: no lifecycle"
      assert_equal %w[type kind], report.required
      assert_equal "anfs/report", report.address
      assert_includes report.own, "window_to_at"
      refute_includes report.own, "title", "the record's: delegated"
      assert_equal "document", report.discriminator
      assert_equal([%w[added_item_ids added_items has_many_by_ids item],
                    %w[child_report_ids child_report_ids has_many_by_ids report],
                    %w[done_item_ids done_items has_many_by_ids item],
                    %w[dropped_item_ids dropped_items has_many_by_ids item],
                    %w[item_ids items has_many_by_ids item reports]],
                   report.associations.map { [it.field, it.name, it.macro.to_s, it.class_name, it.inverse_of].compact }
                         .sort)
      assert_equal %w[item_ids], schema.inverses_of(:item).select { it.owner == "report" }.map(&:field)
      assert_equal [{ "type" => "number", "minimum" => 0, "maximum" => 1 }, { "type" => "null" }],
                   report.field("coverage").one_of, "its own $defs resolved"
      assert report.capable?(:generated, :report)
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

    def test_its_front_matter_is_the_rows_read_back_typed
      r = nil
      assert_equal(["dsm.record.list"], calls { r = report.find("anfs-rrrr1") })
      seen = calls do
        assert_equal 2, r.claims_count, "the index's text read back as the schema's integer"
        assert_equal [{ "check" => "untrailered", "severity" => "minor", "subject" => "kernel" }], r.findings,
                     "a map in a list, its YAML text read back"
      end
      assert_empty seen, "no second call"
      assert_equal({ "store" => "mainstore1", "view" => "rsm", "where" => ["id=anfs-rrrr1"] }, asked.last.last)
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
      assert_equal ["gid://otherstor1/Anfs::Report/rws-rrrr9"], ids.map(&:to_s)
    end

    def test_a_report_that_names_no_store_is_still_the_stores_it_is_read_from
      r = report.in("otherstor1").preload(:done_items).where(id: "rws-rrrr9").first
      assert_equal "otherstor1", r.store_id, "the store it was read from, never its store_id field"
      assert_nil r["store_id"]
      assert_equal ["Summary", []], [r.title, r.done_items.to_a]
      assert_equal "gid://otherstor1/Anfs::Report/rws-rrrr9", r.to_gid.to_s
    end

    def test_a_report_is_read_only
      r = report.find("anfs-rrrr1")
      error = assert_raises(Anfs::Model::NotSupported) { r.update!(audience: "team") }
      assert_equal "a report is written by rsm alone (read only)", error.message
      assert_empty @engine.writes
    end
  end

  # A store's document type has the kind report (Quire 3), so the models have Report and item.reports
  # wherever wim answers the document type; a machine without rsm has no rows for it (rsm's view)
end
