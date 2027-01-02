# frozen_string_literal: true

require_relative "store_helper"

# dsmd down (keel, lifeboat its 8): anfsd runs the tool in place of dsmd, and the models cannot
# tell. The same calls answered as dsmd answers them and as the tool does (dsm record list --view
# dsm item list --json: the same rows, its keys in another order, the front matter's scalars as the index's
# text), each a table of recorded answers in a Transport::Fake: the models' records are equal
module StoreTest
  class DownTest < Minitest::Test
    # What the pages read: the list, an item with its associations, a unit's items, another store's
    def read(item, unit)
      list = item.where(state: %w[draft ready]).order(:id).preload(:unit, :blocked_by).to_a
      one = item.where(id: "anfs-aaaa3").preload(:unit, :blocked_by, :blocks, :external_blocked_by).first
      {
        list: list.map { [it.to_h, it.derived, it.unit&.key, it.blocked_by.map(&:key)] },
        one: [one.to_h, one.derived, one.unit.key, one.blocked_by.map(&:key), one.blocks.map(&:key),
              one.external_blocked_by.map { it.find&.key }, one.objective],
        priorities: item.where(priority: [1, 2]).order(:id).pluck(:id, :priority),
        unit: unit.in("mainstore1").find("dsm").items.order(:id).pluck(:id),
        other: item.in("other").order(:id).map(&:to_h)
      }
    end

    # The calls the reads make, and each one's answer from the engine of that shape
    def recorded(shape)
      engine = Engine.new(shape: shape)
      table = {}
      fake = Fake.new do |method, params, _|
        table[[method, params]] = engine.call(method, params)
      end
      registry = Anfs::Model::Registry.new(store: "main", client: Anfs.client(transport: fake))
      read(registry.model(:item), registry.model(:unit))
      table
    end

    def models_over(table)
      fake = Fake.new(table)
      registry = Anfs::Model::Registry.new(store: "main", client: Anfs.client(transport: fake))
      [read(registry.model(:item), registry.model(:unit)), fake.asked.map { [it.method, it.params] }]
    end

    def teardown
      Anfs::Model::Registry.current = nil
      super
    end

    def test_the_tools_answers_in_place_of_dsmds_give_equal_models
      dsmd = recorded(:dsmd)
      tool = recorded(:tool)
      assert_equal dsmd.keys, tool.keys, "the same calls either way"
      refute_equal dsmd.values, tool.values, "answers that differ on the wire"
      up, up_calls = models_over(dsmd)
      down, down_calls = models_over(tool)
      assert_equal up, down
      assert_equal up_calls, down_calls
      assert_equal [1, 2], up[:priorities].map(&:last), "the index's text read back by the schema's type"
    end

    def test_a_write_is_the_tools_either_way
      %i[dsmd tool].each do |shape|
        engine = Engine.new(shape: shape)
        fake = Fake.new { |method, params, _| engine.call(method, params) }
        registry = Anfs::Model::Registry.new(store: "main", client: Anfs.client(transport: fake))
        item = registry.model(:item).find("anfs-aaaa1")
        assert item.update(priority: 3), shape
        assert_equal ["priority=3"], engine.writes.last["assignment"]
        assert_equal 3, item.priority
      end
    end
  end
end
