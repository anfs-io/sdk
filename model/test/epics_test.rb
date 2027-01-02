# frozen_string_literal: true

require_relative "store_helper"

# Epics and a store's model (yardstick, anfs-6blnc, step 1; crag Q1, Q2, Q15; beret Q13) in the
# models built from a store's schemas: kind epic, epic_id (an item of kind epic, on the kinds
# x-anfs-kinds names) and parent_id (one of the record's own kind, never a cycle), their
# associations (item.epic, epic.items, epic.parent, epic.children); the store's validates
# (store.yml's schemas: anfs/item: validates: presence, inclusion, format, length; if/unless by the
# state's category) as ActiveModel's validations read at run time from the record's store, Rails'
# errors on the field. The store's values are dsm schema show anfs/item --store's, its validates
# those of fixtures/item_type_epics.json.
module StoreTest
  ITEM_TYPE_EPICS = JSON.parse(File.read(File.join(FIXTURES, "item_type_epics.json")))

  # The engine over a store of epics: summit (an epic), ridge (its child epic), a task in ridge,
  # a done task in none, a task in summit
  class EpicEngine < Engine
    def initialize
      super
      @items = { "mainstore1" => [
        StoreTest.item("anfs-eeee1", "Launch", kind: "epic", name: "summit"),
        StoreTest.item("anfs-eeee2", "Beta", kind: "epic", name: "ridge", parent_id: "anfs-eeee1"),
        StoreTest.item("anfs-tttt1", "In beta", epic_id: "anfs-eeee2", state: "ready"),
        StoreTest.item("anfs-tttt2", "Done one", state: "done", priority: 4),
        StoreTest.item("anfs-tttt3", "In launch", epic_id: "anfs-eeee1"),
        StoreTest.item("anfs-tttt4", "A subtask of in beta", parent_id: "anfs-tttt1"),
        StoreTest.item("anfs-eeee3", "Nothing yet", kind: "epic", name: "butte")
      ].to_h { [it["id"], it] }, "otherstor1" => {} }
    end

    # A record's value as the store holds it (a write by another hand)
    def set(id, field, value) = @items["mainstore1"].fetch(id)[field] = value

    # The store's values over anfs/item: its validates the fixture's
    def call(method, params)
      if method == "dsm.schema.show" && params["address"] == "anfs/item" && params["store"] == "mainstore1"
        return super.merge("validates" => ITEM_TYPE_EPICS["validates"])
      end

      super
    end
  end

  class EpicsTest < Case
    def setup
      @engine = EpicEngine.new
      @fake = Fake.new { |method, params, _streaming| @engine.call(method, params) }
      @client = Anfs.client(transport: @fake)
      @registry = Anfs::Model::Registry.new(store: "main", client: @client)
      @item = @registry.model(:item)
    end

    def test_the_schema_reads_epic_its_associations_and_the_stores_validates
      kind = @registry.schema.kind(:item)
      assert_includes kind.kinds, "epic"
      epic = kind.field("epic_id")
      assert_equal %w[plan bug idea task], epic.kinds
      a = epic.association
      assert_equal ["item", "epic", "items", false], [a.class_name, a.target_kind, a.inverse_of, a.same_kind?]
      parent = kind.field("parent_id").association
      assert_equal ["parent", "children", true], [parent.name, parent.inverse_of, parent.same_kind?]
      assert_nil kind.field("parent_id").kinds, "every kind"
      assert_equal "open", kind.category("ready")
      assert_equal({ "presence" => true, "if" => "open" }, @registry.values["item"].validates["epic_id"],
                   "the store's, read at run time")
      macros = %w[epic parent items children].map { @item.reflect_on_association(it).macro }
      assert_equal %i[belongs_to belongs_to has_many has_many], macros
    end

    def test_an_epics_items_and_children_an_items_epic
      summit = @item.find("anfs-eeee1")
      assert_equal %w[anfs-tttt3], summit.items.map(&:key)
      assert_equal %w[anfs-eeee2], summit.children.map(&:key)
      ridge = @item.find("anfs-eeee2")
      assert_equal "anfs-eeee1", ridge.parent.key
      assert_equal %w[anfs-tttt1], ridge.items.map(&:key)
      assert_equal "anfs-eeee2", @item.find("anfs-tttt1").epic.key
      assert_equal %w[anfs-tttt1], @item.where(epic_id: "anfs-eeee2").map(&:key)
    end

    def test_presence_if_open_its_error_on_the_field_as_rails
      task = @item.find("anfs-tttt1")
      assert task.valid?, task.errors.full_messages.inspect
      task.epic_id = nil
      refute task.valid?
      assert_equal ["can't be blank"], task.errors[:epic_id]
      assert_equal [{ error: :blank }], task.errors.details[:epic_id]
      task.state = "done"
      assert task.valid?, "not while its state is of the done category"
      assert @item.find("anfs-eeee1").valid?, "an epic has no epic_id: not required of it"
    end

    def test_epic_id_names_an_epic_on_the_kinds_that_have_it
      task = @item.find("anfs-tttt1")
      task.epic_id = "anfs-tttt3"
      refute task.valid?
      assert_includes task.errors[:epic_id], "names anfs-tttt3, of kind task, not epic"
      task.epic_id = "anfs-zzzz9"
      refute task.valid?
      assert_includes task.errors[:epic_id], "names anfs-zzzz9, which is not a item in this store"
      epic = @item.find("anfs-eeee2")
      epic.epic_id = "anfs-eeee1"
      refute epic.valid?
      assert_includes epic.errors[:epic_id], "is no field of kind epic (the kinds that have it: plan, bug, idea, task)"
    end

    def test_parent_id_its_own_kind_and_never_a_cycle
      summit = @item.find("anfs-eeee1")
      summit.parent_id = "anfs-eeee2"
      refute summit.valid?
      assert_includes summit.errors[:parent_id], "names anfs-eeee2, whose parent_id leads back to anfs-eeee1: a cycle"
      task = @item.find("anfs-tttt3")
      task.parent_id = "anfs-eeee1"
      refute task.valid?
      assert_includes task.errors[:parent_id], "names anfs-eeee1, of kind epic, not task"
      task.parent_id = "anfs-tttt1"
      assert task.valid?, task.errors.full_messages.inspect
    end

    # crag Q2: a subtask inherits its parent's epic (x-anfs-inherit: parent_id), never written
    def test_a_subtask_inherits_its_parents_epic_and_is_present_by_it
      assert_equal "parent_id", @registry.schema.kind(:item).field("epic_id").inherit
      sub = @item.find("anfs-tttt4")
      assert_nil sub.epic_id
      assert_equal "anfs-eeee2", sub.inherited_value(:epic_id)
      assert sub.inherited_value?(:epic_id)
      assert sub.valid?, sub.errors.full_messages.inspect
      refute sub.changed?, "nothing written"
      sub.parent_id = "anfs-tttt2"
      refute sub.valid?, "its parent has none"
      assert_equal ["can't be blank"], sub.errors[:epic_id]
      own = @item.find("anfs-tttt1")
      refute own.inherited_value?(:epic_id)
      assert_equal "anfs-eeee2", own.inherited_value(:epic_id)
      assert_nil @item.find("anfs-eeee1").inherited_value(:epic_id), "an epic has no epic_id to inherit"
    end

    # crag Q5, Q10: the rollup capability (the type's capabilities.rollup), never keyed by kind
    def test_an_epics_rollup_over_its_items_child_epics_and_subtasks
      kind = @registry.schema.kind(:item)
      assert_equal %w[epic], kind.capable_kinds("rollup")
      assert_equal %w[epic_id parent_id], kind.capability_fields("rollup", "under")
      summit = @item.find("anfs-eeee1")
      assert_equal [0, 3], [summit.rollup.done, summit.rollup.total]
      assert_equal "0/3", summit.rollup.to_s
      assert_equal "0/2", @item.find("anfs-eeee2").rollup.to_s
      empty = @item.find("anfs-eeee3")
      assert_equal "0/0", empty.rollup.to_s
      refute empty.rollup.done?, "nothing under it: not done"
      assert_equal "draft", empty.derived_state
      assert_nil @item.find("anfs-tttt1").rollup
      @engine.set("anfs-tttt1", "state", "done")
      @engine.set("anfs-tttt4", "state", "dropped")
      ridge = @item.find("anfs-eeee2")
      assert ridge.rollup.done?
      assert_equal %w[done draft], [ridge.derived_state, ridge.state]
      summit = @item.find("anfs-eeee1")
      assert_equal ["2/3", "draft"], [summit.rollup.to_s, summit.derived_state]
    end

    def test_an_epics_done_is_never_set
      summit = @item.find("anfs-eeee1")
      summit.state = "done"
      refute summit.valid?
      assert_includes summit.errors[:state].first, "is derived for kind epic, never set"
      summit.state = "dropped"
      assert summit.valid?, summit.errors.full_messages.inspect
      task = @item.find("anfs-tttt3")
      task.state = "done"
      assert task.valid?, task.errors.full_messages.inspect
    end

    def test_inclusion_format_length_and_unless
      task = @item.find("anfs-tttt3")
      task.priority = 3
      task.title = "lowercase and a title longer than forty characters"
      task.tags = %w[x z]
      refute task.valid?
      assert_equal ["is not included in the list"], task.errors[:priority]
      assert_includes task.errors[:title], "is invalid"
      assert_includes task.errors[:title], "is too long (maximum is 40 characters)"
      assert_equal ["is not included in the list"], task.errors[:tags]
      done = @item.find("anfs-tttt2")
      assert done.valid?, "priority 4 on a done item: unless done"
    end
  end
end
