# frozen_string_literal: true

require_relative "test_helper"
require "json"

# The Store object's rules (sagebrush, anfs-89xei, Q5 d): built from a store's declarations as dsm
# gives them (dsm store list --json's row, recorded in fixtures/store_row.json: its rules, a kind's
# place and match, the grammars) and its item type (fixtures/item_type.json), with no registry and
# no call; a client applies them, never copies them
class StoreRulesTest < Minitest::Test
  FIXTURES = File.expand_path("fixtures", __dir__)
  ROW = JSON.parse(File.read(File.join(FIXTURES, "store_row.json"))).freeze
  ITEM_TYPE = JSON.parse(File.read(File.join(FIXTURES, "item_type.json"))).freeze
  Store = Anfs::Model::Store

  def setup
    Store.unload!
    @store = Store.load(ROW, item_type: ITEM_TYPE)
  end

  def test_its_facts_are_dsms
    assert_equal "mainstore1", @store.id
    assert_equal "main", @store.label
    assert_equal "anfs", @store.prefix
    assert_equal "t/main", @store.space
    assert_equal "t/main", @store.title
    assert_equal "3.1", @store.format
    assert_equal "/t/main/docs", @store.source
    assert_equal "t/main/docs", @store.repository_id
  end

  def test_a_path_is_the_record_its_kinds_place_matches
    record = @store.record_for("items/anfs-x1y2-a-title.md")
    assert_equal ["items", "anfs-x1y2", "items/anfs-x1y2-a-title.md"], [record.kind, record.id, record.path]
    assert_equal "anfs-x1y2", @store.record_for("/t/main/docs/items/anfs-x1y2-a-title.md").id, "absolute, in its clone"
    assert_equal %w[units alpha], @store.record_for("units/alpha.md").to_h.values_at(:kind, :id)
    assert_equal "reports", @store.record_for("reports/anfs-r2d2-release.md").kind
    assert_nil @store.record_for("items/anfs-x1y2-a-title.research.md"), "an attachment"
    assert_nil @store.record_for("notes/a-note.md"), "a document"
    assert_nil @store.record_for("items/not-an-id-at-all.md")
    assert_nil @store.record_for("/elsewhere/items/anfs-x1y2-a-title.md"), "outside its clone"
    assert_nil @store.record_for("x/items/anfs-x1y2-a-title.md")
  end

  def test_an_id_is_its_kinds_place_filled_in
    assert_equal "items/anfs-x1y2-a-title.md", @store.path_for("anfs-x1y2", slug: "a-title")
    assert_equal "units/alpha.md", @store.path_for("alpha", kind: "unit")
    assert_equal "reports/anfs-r2d2-x.md", @store.path_for("anfs-r2d2", slug: "x", kind: "reports")
    assert_raises(ArgumentError) { @store.path_for("anfs-x1y2") }
    assert_raises(ArgumentError) { @store.path_for("anfs-x1y2", slug: "a", kind: "nothing") }
    id = "anfs-x1y2"
    assert_equal id, @store.record_for(@store.path_for(id, slug: "a-title")).id, "and back"
  end

  def test_a_ref_and_a_name_by_the_stores_grammars
    assert @store.ref?("anfs-x1y2")
    assert @store.ref?("rws-0nwz"), "another store's id is a ref too"
    refute @store.ref?("anfs-x1")
    refute @store.ref?("Anfs-x1y2")
    refute @store.ref?("anfs-x1y2\n")
    refute @store.ref?("sagebrush")
    assert @store.name?("sagebrush")
    assert @store.name?("quiet-otter")
    refute @store.name?("anfs-x1y2")
  end

  def test_its_kinds_fields_roles_and_states_are_declared
    items = @store.kind("item")
    assert_equal items, @store.kind("items")
    assert_equal items, @store.id_kind
    assert_equal "items/{id}-{slug}.md", items.place
    assert_equal "prefix", items.id_rule
    assert_equal %w[name], items.names
    assert_equal "closed_at", items.field_for(:closed)
    assert_equal "unit", items.role_of("unit_id")
    assert_equal "name", @store.kind("units").id_rule
    assert_equal %w[draft ready done dropped], @store.states.map(&:name)
    assert_equal [1, "open"], @store.state("ready").to_h.values_at(:order, :category)
    assert_nil @store.state("ready").tone, "none declared"
    assert_equal %w[open active done dropped], @store.categories
    assert_equal "state", @store.fields.find { it.name == "state" }.role
    assert_nil @store.fields.find { it.name == "title" }.role
  end

  def test_kept_while_its_version_holds_built_again_when_it_moves
    assert_same @store, Store.load(ROW, item_type: ITEM_TYPE)
    moved = JSON.parse(JSON.generate(ROW))
    moved["rules"]["version"] = "0123456789ab"
    items = moved["rules"]["kinds"].find { it["kind"] == "items" }
    items.merge!("place" => items["place"].sub("items/", "work/"), "match" => items["match"].sub("^items/", "^work/"))
    reloaded = Store.load(moved, item_type: ITEM_TYPE)
    refute_same @store, reloaded
    assert_equal "work/anfs-x1y2-a.md", reloaded.path_for("anfs-x1y2", slug: "a")
    assert_nil reloaded.record_for("items/anfs-x1y2-a.md")
    assert_equal "0123456789ab:#{ITEM_TYPE["version"]}", reloaded.version
    refute_same reloaded, Store.load(moved, item_type: ITEM_TYPE.merge("version" => 99)), "the type's version too"
  end

  def test_an_sdk_result_is_read_as_its_hash
    result = Anfs::SDK::Result.define(id: nil, store: nil, source: nil, rules: nil).from(ROW)
    assert_equal "anfs-x1y2", Store.load(result).record_for("items/anfs-x1y2-t.md").id
  end

  def test_for_finds_which_store_a_path_is_in_and_no_more
    other = ROW.merge("id" => "otherstor1", "store" => "other", "source" => "/t/main/docs/sub")
    assert_equal "mainstore1", Store.for("/t/main/docs/items/anfs-x1y2-a.md", among: [ROW, other]).id
    assert_equal "otherstor1", Store.for("/t/main/docs/sub/items/anfs-x1y2-a.md", among: [ROW, other]).id, "the deepest"
    assert_nil Store.for("/t/main/docsx/items/anfs-x1y2-a.md", among: [ROW, other])
    assert_nil Store.for("/t/other", among: [ROW])
  end

  def test_no_rules_is_said
    error = assert_raises(Anfs::Model::NotSupported) { Store.load(ROW.except("rules")).ref?("anfs-x1y2") }
    assert_match(/dsm gives no rules/, error.message)
  end
end
