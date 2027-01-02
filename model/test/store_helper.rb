# frozen_string_literal: true

require_relative "test_helper"
require "digest"
require "json"
require "stringio"

# The tests of the models built from a store's schemas (keel, anfs-klmu0; beret, 1z8u88k7lm) over
# Transport::Fake: a store engine in memory that answers the gateway's methods as anfsd would
# (dsm.schema.list {store}: each schema's hash and what the store declares; dsm.schema.show
# {address[, store]}: the schema, the type as the store applies it; dsm.view.list; dsm.record.list
# with dsm's view, rsm's and dsm.units: every field of a record beside what the tool derives;
# dsm.document.list --front-matter; dsm.item.update with if:; dsm.store.show and list), on two small
# stores whose item workflows differ (the same classes, each store's states). Nothing reaches
# anfsd, a socket or a tool.
module StoreTest
  Fake = Anfs::SDK::Transport::Fake
  FIXTURES = File.expand_path("fixtures", __dir__)

  # The kernel's schemas as dsm schema show <address> --json gives them (recorded from dsm)
  SCHEMAS = %w[record item document unit report adr].to_h do |name|
    ["anfs/#{name}", JSON.parse(File.read(File.join(FIXTURES, "schemas", "#{name}.json"))).freeze]
  end.freeze
  # The item type and the document type: the schemas' own
  ITEM_TYPE = SCHEMAS.fetch("anfs/item")
  DOCUMENT_TYPE = SCHEMAS.fetch("anfs/document")

  # Each schema's content hash (dsm schema list's: its files'), one per schema, the same in every store
  HASHES = SCHEMAS.transform_values { Digest::SHA256.hexdigest(JSON.generate(it))[0, 16] }.freeze

  # A schema's directory (its ruby/<kind>.rb extensions): the report's, a test's
  SCHEMA_DIRS = { "anfs/report" => File.join(FIXTURES, "schema_dirs", "report") }.freeze

  # What each store's store.yml declares over its schemas (dsm schema list --store's declared):
  # mainstore1 the item's states as the schema has them, otherstor1 its own (doing, no ready),
  # its moves and a validates rule
  DECLARED = {
    "mainstore1" => { "anfs/item" => {}, "anfs/unit" => {}, "anfs/report" => {}, "anfs/adr" => {} },
    "otherstor1" => {
      "anfs/item" => { "states" => [{ "name" => "draft", "category" => "open" },
                                    { "name" => "doing", "category" => "active" },
                                    { "name" => "done", "category" => "done" },
                                    { "name" => "dropped", "category" => "dropped" }],
                       "moves" => { "draft" => %w[doing dropped], "doing" => %w[done draft] },
                       "validates" => { "priority" => { "inclusion" => [1, 2], "if" => "active" } } },
      "anfs/unit" => {}, "anfs/report" => {}
    }
  }.freeze

  # A store's kinds the register keeps (dsm store show's rules.kinds)
  REGISTER = [{ "kind" => "reports", "quire" => { "type" => "document", "kind" => "report" } },
              { "kind" => "items", "quire" => { "type" => "item", "kind" => nil } },
              { "kind" => "units", "quire" => { "type" => "document", "kind" => "unit" } }].freeze

  # The tools' views this machine has (dsm view list --json)
  VIEWS = [{ "tool" => "dsm", "package" => "anfs/dsm" }, { "tool" => "dsm.units", "package" => "anfs/dsm" },
           { "tool" => "rsm", "package" => "anfs/rsm" }].freeze

  STORES = {
    "mainstore1" => { "id" => "mainstore1", "store" => "main", "space" => "t/main",
                      "source" => { "id" => "t/main/docs" }, "rules" => { "kinds" => REGISTER } },
    "otherstor1" => { "id" => "otherstor1", "store" => "other", "space" => "t/other",
                      "source" => { "id" => "t/other/docs" }, "rules" => { "kinds" => REGISTER } }
  }.freeze

  def self.item(id, title, **fields)
    { "type" => "item", "id" => id, "title" => title, "kind" => "task", "state" => "draft" }
      .merge(fields.transform_keys(&:to_s)).merge("created_at" => "2026-12-01T14:00:00+08:00")
  end

  ITEMS = {
    "mainstore1" => [
      item("anfs-aaaa1", "First", unit_id: "dsm", priority: 1, name: "first", objective: "The first one",
                                  reviewer_note: "kept as written", "x-okf-source": "somewhere"),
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

  # A report's front matter as rsm writes it (Quire 3's document of kind report; flat keys: cowboy)
  def self.report(id, title, at, **fields)
    { "type" => "document", "kind" => "report", "id" => id, "title" => title, "created_at" => at,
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
    "otherstor1" => [{ "type" => "document", "kind" => "report", "id" => "rws-rrrr9", "title" => "Summary",
                       "created_at" => "2026-12-15T13:06:05+08:00" }]
  }.freeze

  # The store's plain documents (a note: anfs/document's kind, no class of its own; an adr: its own)
  DOCS = {
    "mainstore1" => [{ "type" => "document", "kind" => "note", "id" => "anfs-nnnn1", "title" => "A note",
                       "created_at" => "2026-12-02T10:00:00+08:00", "item_ids" => ["anfs-aaaa1"] },
                     { "type" => "document", "kind" => "adr", "id" => "anfs-dddd1", "title" => "Use dsm",
                       "created_at" => "2026-12-03T10:00:00+08:00", "name" => "use-dsm", "status" => "accepted" }],
    "otherstor1" => []
  }.freeze

  UNITS = {
    "mainstore1" => [{ "id" => "dsm", "state" => "active", "items" => "2", "objective" => "The store" },
                     { "id" => "ui", "state" => "active", "items" => "1", "objective" => "The ui" }],
    "otherstor1" => []
  }.freeze

  # The store engine in memory. shape: :dsmd (the view's rows as dsmd gives them) or :tool (as
  # dsm record list --view dsm --json would: the same rows, keys in another order, the front
  # matter's scalars as the index's text): the down test's two answers
  class Engine
    attr_reader :items, :writes

    def initialize(shape: :dsmd)
      @shape = shape
      @items = ITEMS.transform_values { |list| list.to_h { [it["id"], JSON.parse(JSON.generate(it))] } }
      @writes = []
      @hashes = HASHES.dup
    end

    # A schema's files changed (its hash moves)
    def changed!(address) = @hashes[address] = Digest::SHA256.hexdigest("#{@hashes[address]}+")[0, 16]

    def call(method, params)
      case method
      when "dsm.schema.list" then schema_list(params["store"])
      when "dsm.schema.show" then schema_show(params["address"], params["store"])
      when "dsm.view.list" then VIEWS
      when "dsm.document.list" then doc_list(params)
      when "dsm.store.show" then store_show(params["store"])
      when "dsm.store.list" then STORES.values
      when "dsm.record.list" then record_list(params)
      when "dsm.item.update" then update(params)
      when "dsm.item.list" then view_rows(params["store"])
      else Fake.error("the engine has no #{method}", code: -32_601)
      end
    end

    # dsm schema list --store --json: the store's schemas, dependency order
    def schema_list(store)
      declared = DECLARED.fetch(store) { return Fake.failed("dsm: no store #{store}", exit: 64) }
      addresses = ["anfs/record", "anfs/item", "anfs/document", *declared.keys.reject { it == "anfs/item" }]
      addresses.map do |a|
        { "schema" => a, "version" => SCHEMAS.dig(a, "version"), "kinds" => SCHEMAS.dig(a, "kinds"), "status" => "ok",
          "how" => a.start_with?("anfs/") && %w[anfs/record anfs/item anfs/document].include?(a) ? "core" : "declared",
          "source" => "anfs/kernel", "dir" => SCHEMA_DIRS[a], "hash" => @hashes.fetch(a),
          "declared" => declared.fetch(a, {}) }
      end
    end

    # dsm schema show <address> [--store] --json: the schema's own; with a store, a type as it
    # applies it (its states, moves, validates the store's)
    def schema_show(address, store)
      show = SCHEMAS.fetch(address) { return Fake.failed("dsm: no schema #{address}", exit: 1) }
      return show unless store

      over = DECLARED.fetch(store, {}).fetch(address, {})
      show.merge(over.slice("states", "moves", "validates", "tags", "default_state"))
    end

    # dsm doc list --front-matter --json: the store's documents, each its front matter whole
    def doc_list(params)
      store = params["store"]
      docs = DOCS.fetch(store, []) + REPORTS.fetch(store, [])
      kinds = params["kind"]&.split(",")
      docs = docs.select { kinds.include?(it["kind"]) } if kinds
      docs.map do |f|
        { "file" => "/t/#{store}/docs/#{f["id"]}.md", "kind" => f["kind"], "title" => f["title"],
          "url" => "https://t/#{store}/docs/#{f["id"]}", "updated" => f["created_at"], "fields" => f }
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
        row = front_matter(f).merge(row)
        @shape == :tool ? tool_row(row) : row
      end
    end

    # The tool's: the same values, keys reversed, priority as the index's text
    def tool_row(row)
      row = row.to_a.reverse.to_h
      row["priority"] = row["priority"]&.to_s
      row
    end

    # The front matter as the index gives it, beside the view's columns: a number as its text, a
    # map in a list as its YAML text
    def front_matter(fields)
      fields.transform_values do |v|
        case v
        when Integer, Float then v.to_s
        when Array then v.map { it.is_a?(Hash) ? "{#{it.map { |a, b| "#{a}: #{b}" }.join(", ")}}" : it }
        else v
        end
      end
    end

    # rsm's view's rows (rsm report list --json): its name derived, its columns' numbers as
    # numbers, the rest of the front matter as the index's text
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
          "version" => version(f) }.then { front_matter(f).merge(it) }
      end
    end

    def record_list(params)
      store = params["store"]
      return Fake.failed("dsm: no store", exit: 64) unless @items.key?(store)

      rows = case params["view"]
             when "dsm.units" then UNITS.fetch(store, [])
             when "rsm" then report_rows(store)
             else view_rows(store)
             end
      Array(params["where"]).each do |w|
        key, values = w.split("=", 2)
        values = values.to_s.split(",")
        rows = rows.select do |r|
          v = r[key]
          v.is_a?(Array) ? v.any? { values.include?(it.to_s) } : values.include?(v.to_s)
        end
      end
      rows
    end

    def update(params)
      store = params.fetch("store")
      item = @items.fetch(store)[params.fetch("id")] or return Fake.failed("dsm: no item", exit: 1)
      return Fake.failed("dsm: #{params["id"]} changed since it was read", exit: 75) if params["if"] != version(item)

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
