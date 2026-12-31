# frozen_string_literal: true

require_relative "test_helper"
require "digest"
require "json"
require "stringio"

# The tests of the models built from Quire (keel, anfs-klmu0) over Transport::Fake: a store
# engine in memory that answers the gateway's methods as anfsd would (dsm.record.list with wim's
# view and without, wim.item.update with if:, wim.type.show (the item type, the document
# type), dsm.store.show and list; the units' view, wim.units: wim list --kind unit's rows), on
# two small stores. Nothing reaches anfsd, a socket or a tool.
module StoreTest
  Fake = Anfs::SDK::Transport::Fake
  FIXTURES = File.expand_path("fixtures", __dir__)
  ITEM_TYPE = JSON.parse(File.read(File.join(FIXTURES, "item_type.json")))
  # Quire 3's document type, as wim type show document --json gives it (quire type show document)
  DOCUMENT_TYPE = JSON.parse(File.read(File.join(FIXTURES, "document_type.json")))
  # Quire 2's report type, as rsm report-type show --json gives it (quire type show report)
  REPORT_TYPE = JSON.parse(File.read(File.join(FIXTURES, "report_type.json")))

  STORES = {
    "mainstore1" => { "id" => "mainstore1", "store" => "main", "space" => "t/main",
                      "source" => { "id" => "t/main/docs" } },
    "otherstor1" => { "id" => "otherstor1", "store" => "other", "space" => "t/other",
                      "source" => { "id" => "t/other/docs" } }
  }.freeze

  def self.item(id, title, **fields)
    { "type" => "item", "id" => id, "title" => title, "kind" => "task", "state" => "draft" }
      .merge(fields.transform_keys(&:to_s)).merge("created_at" => "2026-12-01T14:00:00+08:00")
  end

  ITEMS = {
    "mainstore1" => [
      item("anfs-aaaa1", "First", unit_id: "dsm", priority: 1, name: "first", objective: "The first one"),
      item("anfs-aaaa2", "Second", unit_id: "dsm", blocked_by_ids: ["anfs-aaaa1"], tags: %w[x y]),
      item("anfs-aaaa3", "Third", unit_id: "ui", blocked_by_ids: %w[anfs-aaaa1 anfs-aaaa2], state: "ready",
                                  external_blocked_by: [{ "store_id" => "otherstor1", "record_id" => "rws-bbbb1" },
                                                        { "store_id" => "zz9zz9zz9z", "record_id" => "lgat-0abc" }]),
      item("anfs-aaaa4", "Fourth: with a colon", state: "done", needs: "person", priority: 2,
                                                 closed_at: "2026-12-20T09:30:00+08:00")
    ],
    "otherstor1" => [
      item("rws-bbbb1", "Theirs", external_blocked_by: [{ "store_id" => "mainstore1", "record_id" => "anfs-aaaa3" }]),
      item("rws-bbbb2", "Theirs too")
    ]
  }.freeze

  # A report's front matter as rsm writes it (flat keys: cowboy)
  def self.report(id, title, at, **fields)
    { "type" => "report", "id" => id, "title" => title, "created_at" => at,
      "generated" => { "by" => "rsm", "at" => at }, "report_definition" => "anfs/release-notes",
      "entry" => "release-notes", "space_id" => "t/main", "store_id" => "mainstore1", "audience" => "owner",
      "window_to_at" => at, "claims_count" => 2, "blocking_count" => 0, "minor_count" => 1,
      "findings" => [{ "check" => "untrailered", "severity" => "minor", "subject" => "kernel" }],
      "coverage" => 0.9, "docs_accuracy" => nil, "misses_count" => 0 }.merge(fields.transform_keys(&:to_s))
  end

  ROLLUP_CHILD = { "store_id" => "otherstor1", "record_id" => "rws-rrrr9" }.freeze

  REPORTS = {
    "mainstore1" => [
      report("anfs-rrrr1", "Release notes", "2026-12-23T21:27:00+08:00",
             item_ids: %w[anfs-aaaa1 anfs-aaaa4], done_item_ids: %w[anfs-aaaa4]),
      report("anfs-rrrr2", "Release notes", "2026-12-29T15:45:00+08:00",
             item_ids: %w[anfs-aaaa4], child_report_ids: [ROLLUP_CHILD])
    ],
    # a report written by hand (2026-12-15's): no store_id, no counts, no items
    "otherstor1" => [{ "type" => "report", "id" => "rws-rrrr9", "title" => "Summary",
                       "created_at" => "2026-12-15T13:06:05+08:00" }]
  }.freeze

  UNITS = {
    "mainstore1" => [{ "unit" => "dsm", "state" => "active", "items" => "2", "objective" => "The store" },
                     { "unit" => "ui", "state" => "active", "items" => "1", "objective" => "The ui" }],
    "otherstor1" => []
  }.freeze

  # wim list --json's row of an item: its columns in wim's order, what it derives beside them
  VIEW_COLUMNS = %w[id name kind state progress unit_id title path needs needs_line needs_at blocked_by_ids blocks
                    created_at closed_at priority tags repo_names merged unmerged branches commits done_tasks_count
                    tasks_count url store blocked depth unblocks_count version epic_id parent_id].freeze

  # The store engine in memory. shape: :dsmd (the view's rows as dsmd gives them) or :tool (as
  # dsm record list --view wim --json would: the same rows, keys in another order, the front
  # matter's scalars as the index's text): the down test's two answers
  class Engine
    attr_reader :items, :writes

    def initialize(shape: :dsmd)
      @shape = shape
      @items = ITEMS.transform_values { |list| list.to_h { [it["id"], JSON.parse(JSON.generate(it))] } }
      @writes = []
    end

    def call(method, params)
      case method
      when "wim.type.show" then params["type"] == "document" ? DOCUMENT_TYPE : ITEM_TYPE
      when "rsm.report_type.show" then REPORT_TYPE
      when "dsm.store.show" then store_show(params["store"])
      when "dsm.store.list" then STORES.values
      when "dsm.record.list" then record_list(params)
      when "wim.item.update" then update(params)
      when "wim.item.list" then view_rows(params["store"])
      else Fake.error("the engine has no #{method}", code: -32_601)
      end
    end

    def store_show(name)
      STORES.values.find { [it["id"], it["store"], it.dig("source", "id")].include?(name) } ||
        Fake.failed("dsm: no store #{name}", exit: 1)
    end

    def version(fields) = Digest::SHA1.hexdigest(JSON.generate(fields))

    def view_rows(store)
      items = @items.fetch(store)
      items.values.map do |f|
        blockers = Array(f["blocked_by_ids"])
        blocks = items.values.select { Array(it["blocked_by_ids"]).include?(f["id"]) }.map { it["id"] }
        row = { "id" => f["id"], "name" => f["name"], "kind" => f["kind"], "state" => f["state"], "progress" => nil,
                "unit_id" => f["unit_id"], "title" => f["title"], "path" => "/t/#{store}/items/#{f["id"]}.md",
                "needs" => f["needs"], "needs_line" => nil, "needs_at" => nil, "blocked_by_ids" => blockers,
                "blocks" => blocks, "created_at" => f["created_at"], "closed_at" => f["closed_at"],
                "priority" => f["priority"], "tags" => Array(f["tags"]), "repo_names" => [], "merged" => 0,
                "unmerged" => 0, "branches" => [], "commits" => [], "done_tasks_count" => nil, "tasks_count" => nil,
                "url" => "https://t/#{store}/items/#{f["id"]}", "store" => STORES.dig(store, "store"),
                "blocked" => blockers.any? { items[it] && !%w[done dropped].include?(items[it]["state"]) },
                "depth" => blockers.empty? ? 0 : 1, "unblocks_count" => blocks.size, "version" => version(f),
                "epic_id" => f["epic_id"], "parent_id" => f["parent_id"] }
        @shape == :tool ? tool_row(row) : row
      end
    end

    # The tool's: the same values, keys reversed, priority as the index's text
    def tool_row(row)
      row = row.to_a.reverse.to_h
      row["priority"] = row["priority"]&.to_s
      row
    end

    # rsm's view's rows (rsm report list --json): its name derived, numbers as numbers
    def report_rows(store)
      REPORTS.fetch(store).map do |f|
        day = (f.dig("generated", "at") || f["created_at"]).to_s[0, 10]
        { "id" => f["id"], "name" => "#{f["title"]}, #{day}", "entry" => f["entry"],
          "findings_count" => f["findings"]&.size, "coverage" => f["coverage"], "title" => f["title"],
          "report_definition" => f["report_definition"], "space_id" => f["space_id"], "store_id" => f["store_id"],
          "audience" => f["audience"], "window_from_at" => f["window_from_at"], "window_to_at" => f["window_to_at"],
          "blocking_count" => f["blocking_count"], "minor_count" => f["minor_count"],
          "claim_accuracy" => f["claim_accuracy"], "docs_accuracy" => f["docs_accuracy"],
          "misses_count" => f["misses_count"], "item_ids" => Array(f["item_ids"]),
          "done_item_ids" => Array(f["done_item_ids"]), "dropped_item_ids" => Array(f["dropped_item_ids"]),
          "added_item_ids" => Array(f["added_item_ids"]), "generated_at" => f.dig("generated", "at"),
          "path" => "/t/#{store}/reports/#{f["id"]}-release-notes.md", "url" => "https://t/#{store}/reports/#{f["id"]}",
          "version" => version(f) }
      end
    end

    def raw_report_rows(store)
      REPORTS.fetch(store).map do |f|
        fields = f.to_h { |k, v| [k, v.is_a?(Integer) || v.is_a?(Float) ? v.to_s : v] }
        { "id" => f["id"], "type" => "reports", "title" => f["title"], "fields" => fields, "blob" => version(f),
          "file" => "reports/#{f["id"]}-release-notes.md" }
      end
    end

    def raw_rows(store)
      @items.fetch(store).values.map do |f|
        fields = f.to_h do |k, v|
          [k, case v
              when Integer then v.to_s
              when Array then v.map { it.is_a?(Hash) ? "{#{it.map { |a, b| "#{a}: #{b}" }.join(", ")}}" : it }
              else v
              end]
        end
        { "id" => f["id"], "type" => "items", "title" => f["title"], "fields" => fields, "blob" => version(f),
          "file" => "items/#{f["id"]}.md" }
      end
    end

    def record_list(params)
      store = params["store"]
      return Fake.failed("dsm: no store", exit: 64) unless @items.key?(store)

      rows = case params["view"]
             when "wim.units" then UNITS.fetch(store, [])
             when "rsm" then report_rows(store)
             when nil then raw_records(store, params["type"])
             else view_rows(store)
             end
      Array(params["where"]).each do |w|
        key, values = w.split("=", 2)
        values = values.to_s.split(",")
        rows = rows.select do |r|
          v = params["view"] ? r[key] : r.dig("fields", key)
          v.is_a?(Array) ? v.any? { values.include?(it.to_s) } : values.include?(v.to_s)
        end
      end
      rows
    end

    def update(params)
      store = params.fetch("store")
      item = @items.fetch(store)[params.fetch("id")] or return Fake.failed("wim: no item", exit: 1)
      return Fake.failed("wim: #{params["id"]} changed since it was read", exit: 75) if params["if"] != version(item)

      Array(params["assignment"]).each do |a|
        key, value = a.split("=", 2)
        if key == "state" && !%w[draft ready done dropped].include?(value)
          return Fake.field_error("state #{value} is not one of the type's", field: "state", code: "invalid")
        end

        item[key] = coerce(key, value)
        item.delete(key) if item[key].nil?
      end
      @writes << params
      [{ "message" => "updated #{params["id"]}" }]
    end

    def coerce(key, value)
      return nil if value.empty?
      return value.split(",") if %w[blocked_by_ids tags repo_names].include?(key)
      return Integer(value, 10) if key == "priority"

      value
    end

    def raw_records(store, type)
      case type
      when "reports" then raw_report_rows(store)
      when "units" then raw_unit_rows(store)
      else raw_rows(store)
      end
    end

    # The units' records as the store engine keeps them: their front matter (Quire 3's: type:
    # document, kind: unit), in fields
    def raw_unit_rows(store)
      UNITS.fetch(store, []).map do |u|
        fields = { "type" => "document", "kind" => "unit", "id" => u["unit"], "objective" => u["objective"],
                   "state" => u["state"] }
        { "id" => u["unit"], "type" => "units", "fields" => fields, "file" => "units/#{u["unit"]}.md" }
      end
    end
  end

  # A test case with the models of mainstore1's item type over the engine
  class Case < Minitest::Test
    def shape = :dsmd

    def setup
      @engine = Engine.new(shape: shape)
      @fake = Fake.new { |method, params, _streaming| @engine.call(method, params) }
      @client = Anfs.client(transport: @fake)
      @registry = Anfs::Model::Registry.new(store: "main", client: @client)
      @item = @registry.model(:item)
      @unit = @registry.model(:unit)
      @store = @registry.store_class
    end

    def teardown
      Anfs::Model::Registry.current = nil
      super
    end

    # The calls the block made, by method
    def calls
      before = @fake.asked.size
      yield
      @fake.asked.drop(before).map(&:method)
    end

    def asked = @fake.asked.map { [it.method, it.params] }
  end
end
