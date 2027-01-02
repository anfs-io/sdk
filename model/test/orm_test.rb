# frozen_string_literal: true

require_relative "store_helper"

# The models built from a store's item type (keel, the quire-orm spike's ORM): the schema read,
# the built class's attributes, validations, queries, associations and writes, over the gateway
module StoreTest
  class SchemaTest < Minitest::Test
    def schema
      Anfs::Model::Quire::Schema.new(*SCHEMAS.values_at("anfs/record", "anfs/item", "anfs/document", "anfs/unit"))
    end

    def test_the_kind_its_fields_lists_and_associations_come_from_the_item_schema
      kind = schema.kind(:item)
      assert_equal %w[items id], [kind.plural, kind.key]
      assert_equal ITEM_TYPE["fields"], kind.fields.keys
      assert_equal %w[plan bug idea task epic], kind.kinds
      assert_equal %w[draft ready done dropped], kind.states
      assert_equal "item", kind.discriminator
      assert_equal([%w[unit_id unit belongs_to unit], %w[epic_id epic belongs_to item],
                    %w[parent_id parent belongs_to item], %w[blocked_by_ids blocked_by has_many_by_ids item],
                    %w[external_blocked_by external_blocked_by has_many_by_ids item]],
                   kind.associations.map { [it.field, it.name, it.macro.to_s, it.class_name] },
                   "unit_id names a document of kind unit (class_name: document, kind: unit): anfs/unit's class")
      assert_nil kind.field("unit_id").association.target_kind
      assert_nil kind.field("refs").association, "refs is polymorphic: no association yet"
    end

    def test_the_association_keys_are_rails_and_nothing_else
      type = JSON.parse(JSON.generate(ITEM_TYPE))
      type["schema"]["properties"]["unit_id"]["x-anfs-association"]["macro"] = "belongs_to"
      error = assert_raises(ArgumentError) { Anfs::Model::Quire::Schema.new(SCHEMAS["anfs/record"], type) }
      assert_match(/item.unit_id: x-anfs-association takes class_name, inverse_of, name, external, polymorphic, /,
                   error.message)
      assert_match(/not macro\z/, error.message)
    end

    def test_its_digest_is_its_schemas_keys
      one = Anfs::Model::Quire::Schema.new(ITEM_TYPE)
      assert_equal one.digest, Anfs::Model::Quire::Schema.new(JSON.parse(JSON.generate(ITEM_TYPE))).digest
      other = JSON.parse(JSON.generate(ITEM_TYPE)).merge("version" => "2.0.0")
      refute_equal one.digest, Anfs::Model::Quire::Schema.new(other).digest
      refute_equal one.digest, schema.digest, "the other schemas' too"
    end
  end

  class BuiltClassTest < Case
    def test_attributes_keep_the_keys_rails_names_and_their_types
      item = @item.find("anfs-aaaa2")
      assert_equal "Second", item.title
      assert_equal "dsm", item.unit_id
      assert_equal ["anfs-aaaa1"], item.blocked_by_ids
      assert_equal Time.iso8601("2026-12-01T14:00:00+08:00"), item.created_at
      assert_equal 8 * 3600, item.created_at.utc_offset, "a time keeps the offset it was written with"
      assert_equal %w[x y], item.tags
      assert_equal "first", @item.find("anfs-aaaa1").name
      assert_equal "item", item.type, "the type's const"
      assert_equal "Item", @item.model_name.human
      refute_respond_to item, :unit_ids
      assert_equal "dsm", item.unit.key, "the association takes the plain name"
    end

    def test_what_the_view_derives_is_read_only_beside_the_fields
      item = @item.find("anfs-aaaa2")
      assert item.blocked?
      assert_equal 1, item.depth
      assert_equal "https://t/mainstore1/items/anfs-aaaa2", item.url
      assert_equal @engine.version(@engine.items["mainstore1"]["anfs-aaaa2"]), item.version
      assert_equal ["anfs-aaaa3"], item.derived["blocks"], "the derived ids beside the blocks association"
      refute_respond_to item, :blocked=
      assert_equal "main", item.derived["store"], "the store's label, not the Store method"
    end

    def test_every_field_is_the_views_row_no_second_call
      item = nil
      assert_equal(["dsm.record.list"], calls { item = @item.find("anfs-aaaa1") })
      assert_equal [], calls {
        assert_equal "The first one", item.objective
        assert_nil item.refs
      }, "the front matter is in the row"
      refute item.changed?
    end

    def test_the_front_matters_undeclared_keys_are_extras
      item = @item.find("anfs-aaaa1")
      assert_equal({ "reviewer_note" => "kept as written", "x-okf-source" => "somewhere" }, item.extras)
      refute_includes item.derived.keys, "reviewer_note", "never what the tool derives"
      refute_respond_to item, :reviewer_note
      assert_empty @item.find("anfs-aaaa2").extras
    end

    def test_a_closed_type_its_undeclared_key_an_error_its_x_keys_extensions_kept
      assert @item.kind.closed, "Quire's item: additionalProperties false (spigot Q13)"
      item = @item.find("anfs-aaaa1")
      assert_equal({ "x-okf-source" => "somewhere" }, item.extensions)
      assert_equal({ "reviewer_note" => "kept as written" }, item.undeclared)
      assert_predicate item, :valid?, "a key read is the tool's validate's, never a stop on a write"
      assert_empty @item.find("anfs-aaaa2").undeclared
    end

    def test_the_store_engines_text_is_read_back_by_the_schemas_type
      reader = @item.reader
      assert_equal({ "priority" => 1, "external_blocked_by" => [{ "store_id" => "s1", "record_id" => "x-1" }],
                     "generated" => { "by" => "claude", "at" => "2026-12-29T18:57:55+08:00" }, "title" => "1" },
                   reader.decode("priority" => "1", "external_blocked_by" => ["{store_id: s1, record_id: x-1}"],
                                 "generated" => '{by: claude, at: "2026-12-29T18:57:55+08:00"}', "title" => "1"))
      assert_equal 1, @item.find("anfs-aaaa1").priority
    end

    def test_validations_from_the_schema_and_the_types_lists
      item = @item.new("id" => "anfs-new01", "kind" => "nope", "state" => "later", "title" => "x" * 101)
      refute item.valid?
      messages = item.errors.full_messages.join("; ")
      assert_match(/Kind is not included/, messages)
      assert_match(/State is not included/, messages)
      assert_match(/Title is too long/, messages)
    end

    def test_a_time_must_be_iso_8601_with_its_offset_and_a_name_one_word
      item = @item.find("anfs-aaaa1")
      item.created_at = "2026-12-01"
      refute item.valid?
      assert_includes item.errors[:created_at], "must be a time (ISO 8601, its offset)"
      item.created_at = "2026-12-01T14:00:00+08:00"
      item.name = "two words"
      refute item.valid?
      assert_includes item.errors[:name], "is invalid"
    end

    def test_the_type_check_reads_the_value_before_its_cast
      item = @item.find("anfs-aaaa1")
      item.needs = ["person"]
      assert item.valid?, "needs is person or a list holding it"
      item.needs = ["someone"]
      refute item.valid?
      item.needs = "person"
      item.priority = 9
      refute item.valid?
      assert(item.errors[:priority].any? { it.include?("less than or equal to 4") })
      item.priority = "1"
      refute item.valid?, "a number's text is not a number"
    end

    def test_the_associations_a_change_names_must_resolve_in_its_store
      item = @item.find("anfs-aaaa1")
      item.blocked_by_ids = ["anfs-zzzz9"]
      refute item.valid?
      assert_includes item.errors[:blocked_by_ids], "names anfs-zzzz9, which is not a item in this store"
      item.blocked_by_ids = ["anfs-aaaa4"]
      assert item.valid?, item.errors.full_messages.inspect
      item.unit_id = "nope"
      refute item.valid?
      assert_includes item.errors[:unit_id], "names nope, which is not a unit in this store"
      item.external_blocked_by = [{ "store_id" => "otherstor1" }]
      item.unit_id = "ui"
      refute item.valid?, "an external entry is a pair"
    end
  end

  class QueryTest < Case
    def test_find_and_find_by
      assert_equal "First", @item.find("anfs-aaaa1").title
      assert_raises(Anfs::Model::RecordNotFound) { @item.find("anfs-none1") }
      assert_nil @item.find_by(id: "anfs-none1")
      assert_equal "anfs-aaaa3", @item.find_by(state: "ready").key
    end

    def test_where_order_limit
      assert_equal 4, @item.count
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], @item.where(unit_id: "dsm").order(:id).pluck(:id)
      assert_equal %w[anfs-aaaa2], @item.where(tags: "y").pluck(:id)
      assert_equal %w[anfs-aaaa3 anfs-aaaa2], @item.where(blocked_by_ids: "anfs-aaaa1").order(id: :desc).pluck(:id)
      assert_equal %w[anfs-aaaa4], @item.where(unit_id: nil).pluck(:id)
      assert_equal %w[anfs-aaaa1 anfs-aaaa4], @item.where(blocked_by_ids: nil).order(:id).pluck(:id)
      assert_equal 2, @item.where(state: %w[ready done]).count
      assert_equal %w[anfs-aaaa1], @item.order(title: :asc).limit(1).pluck(:id)
      assert_equal %w[anfs-aaaa3], @item.order(title: :desc).limit(1).pluck(:id)
      assert_equal %w[anfs-aaaa1], @item.where(priority: 1).pluck(:id)
      assert_equal %w[anfs-aaaa2 anfs-aaaa3], @item.where(blocked: true).order(:id).pluck(:id), "what the view derives"
    end

    def test_where_over_times_by_instant_or_by_day
      assert_equal 4, @item.where(created_at: Date.new(2026, 11, 1)..Date.new(2026, 12, 31)).count
      assert_equal 4, @item.where(created_at: Date.new(2026, 12, 1)..Date.new(2026, 12, 1)).count
      assert_equal 4, @item.where(created_at: Time.utc(2026, 12, 1, 6)..Time.utc(2026, 12, 1, 6)).count,
                   "an instant is compared across offsets (14:00 +08:00 is 06:00 UTC)"
      assert_equal 0, @item.where(created_at: Time.utc(2026, 12, 1, 7)..Time.utc(2026, 12, 2)).count
      assert_equal ["anfs-aaaa4"], @item.where(closed_at: Date.new(2026, 12, 20)..Date.new(2026, 12, 20)).pluck(:id)
    end

    def test_where_takes_the_associations_names_and_records
      dsm = @unit.in("mainstore1").find("dsm")
      assert_equal 2, @item.where(unit: dsm).count
      assert_equal 2, @item.where(unit: "dsm").count
      assert_equal 2, @item.where(blocked_by: "anfs-aaaa1").count
      assert_raises(ArgumentError) { @item.where(after: "anfs-aaaa1") }
    end

    def test_where_on_any_field_is_the_views_one_call
      seen = calls { assert_equal ["anfs-aaaa1"], @item.where(objective: "The first one").pluck(:id) }
      assert_equal %w[dsm.record.list], seen
      assert_equal({ "store" => "mainstore1", "view" => "wim", "where" => ["objective=The first one"] },
                   asked.last.last)
      pair = { "store_id" => "otherstor1", "record_id" => "rws-bbbb1" }
      assert_equal ["anfs-aaaa3"],
                   @item.where(external_blocked_by: GlobalID.parse("gid://otherstor1/Item/rws-bbbb1")).pluck(:id)
      assert_equal ["anfs-aaaa3"], @item.where(external_blocked_by: pair).pluck(:id)
    end

    def test_belongs_to_and_its_inverse_on_the_unit
      item = @item.find("anfs-aaaa1")
      assert_equal "dsm", item.unit.key
      assert_kind_of Anfs::Model::Quire::Base, item.unit, "the Unit model is built from Quire's document, kind unit"
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], @unit.in("mainstore1").find("dsm").items.order(:id).pluck(:id)
      assert_nil @item.find("anfs-aaaa4").unit
      assert_equal %w[dsm ui], @store.current.units.map(&:key)
    end

    def test_has_many_by_ids_keeps_their_order_and_the_inverse_finds_the_others
      third = @item.find("anfs-aaaa3")
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], third.blocked_by.map(&:key)
      assert_equal %w[anfs-aaaa2 anfs-aaaa3], @item.find("anfs-aaaa1").blocks.order(:id).map(&:key)
      assert_equal ["anfs-aaaa1"], third.blocked_by.where(unit_id: "dsm").where(id: "anfs-aaaa1").pluck(:id)
    end

    def test_preload_reads_each_association_in_one_call
      items = @item.where(id: %w[anfs-aaaa2 anfs-aaaa3]).preload(:blocked_by, :unit, :blocks).to_a
      walked = nil
      assert_equal [], calls { walked = items.map { [it.unit&.key, it.blocked_by.map(&:key), it.blocks.map(&:key)] } },
                   "no call after the preload"
      assert_equal [["dsm", ["anfs-aaaa1"], ["anfs-aaaa3"]], ["ui", %w[anfs-aaaa1 anfs-aaaa2], []]], walked
    end
  end

  class WriteTest < Case
    def test_save_sends_only_the_changed_fields_with_the_version_then_reads_it_again
      item = @item.find("anfs-aaaa2")
      version = item.version
      item.state = "ready"
      item.blocked_by_ids += ["anfs-aaaa4"]
      seen = calls { assert item.save }
      assert_equal %w[dsm.record.list wim.item.update dsm.record.list], seen,
                   "the check of blocked_by, the write, the read"
      assert_equal({ "store" => "mainstore1", "id" => "anfs-aaaa2",
                     "assignment" => ["state=ready", "blocked_by_ids=anfs-aaaa1,anfs-aaaa4"], "yes" => true,
                     "if" => version }, @engine.writes.last)
      refute item.changed?
      refute_equal version, item.version, "its new version, read again"
      assert_equal "ready", @item.find("anfs-aaaa2").state
    end

    def test_nothing_changed_is_no_call
      item = @item.find("anfs-aaaa1")
      assert_equal([], calls { assert item.save })
    end

    def test_a_value_taken_out_and_a_time
      item = @item.find("anfs-aaaa4")
      item.update!(needs: nil, closed_at: Time.iso8601("2026-12-21T10:00:00+08:00"))
      assert_equal ["needs=", "closed_at=2026-12-21T10:00:00+08:00"], @engine.writes.last["assignment"]
      assert_nil item.needs
    end

    def test_an_invalid_record_is_not_written
      item = @item.find("anfs-aaaa1")
      assert_equal([], calls { refute item.update(kind: "nope") })
      assert_raises(Anfs::Model::RecordInvalid) { item.update!(kind: "nope") }
      assert_empty @engine.writes
    end

    def test_a_refusal_is_the_records_errors
      item = @item.find("anfs-aaaa1")
      # the tool refuses what the type would allow: its rule, not the model's
      @engine.define_singleton_method(:update) { |_| Fake.field_error("not now", field: "state", code: "invalid") }
      refute item.update(state: "ready")
      assert_equal ["not now"], item.errors[:state]
    end

    def test_a_refusal_of_a_field_with_no_code_or_no_attribute
      item = @item.find("anfs-aaaa1")
      @engine.define_singleton_method(:update) do |_|
        Fake.error("not now", code: 64, data: { "exit" => 64, "field" => "state" })
      end
      refute item.update(state: "ready")
      assert_equal ["not now"], item.errors[:state]
      @engine.define_singleton_method(:update) { |_| Fake.field_error("no such lane", field: "lane", code: "unknown") }
      refute item.update(state: "ready")
      assert_equal ["lane: no such lane"], item.errors.full_messages
    end

    def test_a_record_changed_since_it_was_read_is_stale
      item = @item.find("anfs-aaaa1")
      @engine.items["mainstore1"]["anfs-aaaa1"]["title"] = "Changed elsewhere"
      assert_raises(Anfs::Model::StaleObjectError) { item.update(state: "ready") }
    end

    def test_what_is_not_written_through_the_models_yet
      assert_raises(Anfs::Model::NotSupported) { @item.new(title: "New", kind: "task", state: "draft").save }
      item = @item.find("anfs-aaaa1")
      item.external_blocked_by = ["gid://otherstor1/Item/rws-bbbb2"]
      assert_raises(Anfs::Model::NotSupported) { item.save }
    end
  end
end
