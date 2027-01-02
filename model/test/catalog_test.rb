# frozen_string_literal: true

require_relative "store_helper"
require "pp"

# One class per schema, shared by every store (beret, 1z8u88k7lm; Decided 24-26; Q6, Q11 a, Q13):
# <Source>::<Schema> (Anfs::Item, Anfs::Report), delegated types over the index's tables (Record by
# type to Item and Document, Document by kind to the schemas with fields of their own; the shared
# id; the parent's fields delegated), a store's values (states, moves, validates) read at run time
# from the record's store, the classes kept by [address, hash] and a store's values by its list's
# key; a schema's ruby/<kind>.rb loaded with its class
module StoreTest
  class CatalogTest < Case
    def other = @other ||= Anfs::Model::Registry.new(store: "other", client: @client)

    def test_a_class_per_schema_named_source_and_schema_shared_by_two_stores
      assert_same Anfs::Item, @item
      assert_equal "Anfs::Item", @item.name
      assert_same Anfs::Unit, @unit
      assert_same Anfs::Report, @registry.model("anfs/report")
      assert_same @item, other.model(:item), "the same schema version: the same class"
      assert_same @registry.model(:report), other.model(:report)
      assert_same @item, @registry.models::Item, "the registry's module names it too (an app's extension files)"
    end

    def test_each_store_its_own_states_moves_and_validates_at_run_time
      other
      mine = @item.in("main").find("anfs-aaaa1")
      theirs = @item.in("other").find("rws-bbbb2")
      assert_equal %w[draft ready done dropped], mine.workflow.state_names
      assert_equal %w[draft doing done dropped], theirs.workflow.state_names
      mine.state = "doing"
      refute mine.valid?, "doing is not main's"
      assert_includes mine.errors[:state], "is not included in the list"
      theirs.state = "doing"
      assert theirs.valid?, theirs.errors.full_messages.inspect
      theirs.state = "ready"
      refute theirs.valid?, "ready is not other's"
      theirs.state = "done"
      refute theirs.valid?, "other's moves: draft to doing or dropped"
      assert_match(/cannot move from draft to done in this store \(to doing, dropped\)/, theirs.errors[:state].first)
    end

    def test_a_stores_validates_holds_in_that_store_alone
      other
      theirs = @item.in("other").find("rws-bbbb2")
      theirs.assign_attributes(state: "doing", priority: 3)
      refute theirs.valid?, "other's: priority one of 1, 2 while active"
      assert_includes theirs.errors[:priority], "is not included in the list"
      mine = @item.in("main").find("anfs-aaaa2")
      mine.assign_attributes(state: "ready", priority: 3)
      assert mine.valid?, mine.errors.full_messages.inspect
    end

    def test_a_record_is_its_item_or_document_the_same_id
      record = Anfs::Record.in("main").find("anfs-aaaa1")
      assert_instance_of Anfs::Record, record
      assert_equal "item", record.recordable_name
      assert record.item?
      refute record.document?
      item = record.item
      assert_instance_of Anfs::Item, item
      assert_equal [record.id, record.title], [item.id, item.title]
      assert_equal "anfs-aaaa1", item.record.id, "the parent from the same row"
      note = Anfs::Record.in("main").find("anfs-nnnn1")
      assert_instance_of Anfs::Document, note.recordable
      assert_equal %w[anfs-aaaa1 anfs-aaaa2 anfs-aaaa3 anfs-aaaa4 anfs-nnnn1 anfs-dddd1 anfs-rrrr1 anfs-rrrr2 dsm ui],
                   Anfs::Record.in("main").ids, "the items, the documents, the reports and the units, each once"
    end

    # Rails' inspect and pretty_print: its own fields, named, in its class's order; the class's
    # inspect its fields' names
    def test_inspect_names_each_of_its_own_fields_as_rails_does
      record = Anfs::Record.in("main").find("anfs-aaaa1")
      record.title = "a title of more than fifty characters, cut where Rails cuts it"
      names = Anfs::Record.field_names
      assert_equal "Anfs::Record(#{names.join(", ")})", Anfs::Record.inspect
      shown = record.inspect
      assert_match(/\A#<Anfs::Record #{names.first}: /, shown)
      assert_equal names, shown.scan(/(?:<Anfs::Record |, )(\w+): /).flatten, "each field once, in order"
      assert_includes shown, %(id: "anfs-aaaa1")
      assert_includes shown, %(title: "a title of more than fifty characters, cut where R...")
      record.attribute_names.each { |name| assert_includes shown, "#{name}: nil" if record[name].nil? }
      refute_includes shown, "blocked_by_ids", "the Item's fields are its recordable's"
      assert_includes record.recordable.inspect, "blocked_by_ids: "

      lines = PP.pp(record, +"", 79).lines
      assert_equal "#<Anfs::Record\n", lines.first
      assert_equal " #{names.first}: #{Anfs::Model::Quire::Base.value_for_inspect(record[names.first])},\n", lines[1]
      assert_equal names.size + 1, lines.size, "one field a line when it does not fit"
      assert lines.last.end_with?(">\n")
      assert_equal "#{record.inspect}\n", PP.pp(record, +"", 10_000), "on one line when it fits"
    end

    def test_inspect_shows_a_time_as_iso_8601_and_a_gid_as_its_uri
      value = Anfs::Model::Quire::Base.method(:value_for_inspect)
      assert_equal %("2027-01-02T10:00:00+08:00"), value.call(Time.iso8601("2027-01-02T10:00:00+08:00"))
      assert_equal %(["gid://main/Item/x", nil, 3]), value.call([GlobalID.parse("gid://main/Item/x"), nil, 3])
      assert_equal "nil", value.call(nil)
    end

    def test_a_delegate_has_its_parents_fields_and_its_document
      report = @registry.model(:report).find("anfs-rrrr1")
      assert_equal "Release notes", report.title, "the record's field, delegated"
      assert_equal 0, report.blocking_count, "its own"
      assert_includes Anfs::Report.delegated_fields, "title"
      assert_includes Anfs::Report.own_fields, "window_to_at"
      refute_includes Anfs::Report.own_fields, "title"
      document = report.document
      assert_instance_of Anfs::Document, document
      assert_equal report.id, document.id
      assert document.report?
      assert_instance_of Anfs::Report, document.documentable
      assert_equal "anfs-rrrr1", document.report.id
    end

    def test_a_kind_with_no_fields_of_its_own_has_no_class
      refute Anfs.const_defined?(:Note, false)
      assert_raises(ArgumentError) { @registry.model(:note) }
      note = Anfs::Document.in("main").find("anfs-nnnn1")
      assert_equal "note", note.kind
      assert_nil note.documentable, "its document is enough"
      refute note.report?
      adr = Anfs::Document.in("main").find("anfs-dddd1")
      assert_instance_of Anfs::Adr, adr.documentable, "an adr has fields of its own"
    end

    def test_a_schemas_own_extension_is_loaded_with_its_class
      report = @registry.model(:report).find("anfs-rrrr1")
      assert_equal 1, report.findings_total, "anfs/report's ruby/report.rb: blocking 0, minor 1"
      other
      refute_includes Anfs::Item.instance_methods, :findings_total, "its class alone"
    end

    def test_the_classes_kept_by_schema_and_hash_the_values_by_store
      keys = @registry.catalog.keys
      assert_includes keys, ["anfs/item", HASHES["anfs/item"]]
      assert_equal keys.uniq, keys
      main_key = @registry.catalog.store_key("mainstore1")
      assert_match(/\A\h{16}\z/, main_key)
      seen = calls { other }
      assert_equal %w[dsm.store.show dsm.schema.list dsm.schema.show dsm.schema.show], seen,
                   "another store of the same schemas: its list and its two types' values, no schema shown again"
      refute_equal main_key, @registry.catalog.store_key("otherstor1"), "what it declares differs"
      assert_equal keys, @registry.catalog.keys, "no class built again"
      assert_equal([], calls { Anfs::Model::Registry.new(store: "other", client: @client) }.grep(/schema\.show/),
                   "the store's values kept under its key")
    end

    def test_a_schema_changed_is_built_again_the_others_kept
      before = @registry.model(:report)
      item = @registry.model(:item)
      @engine.changed!("anfs/report")
      again = Anfs::Model::Registry.new(store: "main", client: @client)
      refute_same before, again.model(:report), "a new hash: a new class"
      assert_same item, again.model(:item)
      assert_same again.model(:report), Anfs::Report, "its constant the new class"
      assert_same again.model(:report), Anfs::Item.reflect_on_association(:reports).klass, "the inverse the new class's"
      assert_equal 2, @registry.catalog.keys.count { it.first == "anfs/report" }, "each version kept"
    end
  end
end
