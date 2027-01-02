# frozen_string_literal: true

require_relative "store_helper"
require "open3"
require "prism"
require "rbconfig"
require "stringio"

# What a Rails developer reaches for in the console, on the models built from Quire: the Store
# model, strict_loading, preload's calls, update, reflections, the extension file and the dump
module StoreTest
  class StoreModelTest < Case
    def test_a_store_is_found_by_its_id_repository_id_or_label_and_holds_only_its_id
      assert_equal "otherstor1", @store.find("otherstor1").id
      assert_equal "otherstor1", @store.find("t/other/docs").id
      assert_equal "otherstor1", @store.find("other").id
      assert_equal [:@id], @store.find("other").instance_variables
      assert_equal %w[mainstore1 otherstor1], @store.all.map(&:id)
      assert_equal %w[other t/other/docs], [@store.find("other").label, @store.find("other").repository_id]
      error = assert_raises(Anfs::Model::StoreNotReachable) { @store.find("zz9zz9zz9z") }
      assert_match(/no store zz9zz9zz9z is reachable here/, error.message)
      refute @store.new("zz9zz9zz9z").reachable?
      assert_equal [], calls { @store.find("zz9zz9zz9z") rescue nil }, "asked once" # rubocop:disable Style/RescueModifier
    end

    def test_item_where_is_the_current_stores_items_where
      assert_equal @store.find("main"), @store.current
      assert_equal @store.current.items.where(state: "ready").pluck(:id), @item.where(state: "ready").pluck(:id)
      assert_equal %w[rws-bbbb1 rws-bbbb2], @store.find("other").items.order(:id).pluck(:id)
      @store.current = @store.find("other")
      assert_equal 2, @item.count, "Item reads the current store"
      assert_equal "otherstor1", @item.new("id" => "rws-cccc1").store.id, "a new record is of the current store"
    end

    def test_every_read_names_the_store_by_its_id
      @item.in("other").to_a
      @item.where(state: "ready").to_a
      stores = asked.select { it.first == "dsm.record.list" }.map { it.last["store"] }
      assert_equal %w[otherstor1 mainstore1], stores
    end

    def test_a_record_knows_its_store
      assert_equal @store.find("other"), @item.in("other").find("rws-bbbb1").store
    end

    def test_the_calls_are_counted_by_the_gateway
      assert_equal(2, @store.count_calls { @item.where(state: "ready").preload(:unit).to_a })
      assert_operator @store.calls, :>=, 2
    end
  end

  class StrictLoadingTest < Case
    def test_a_strict_relations_records_raise_on_a_lazy_association
      item = @item.strict_loading.find("anfs-aaaa1")
      assert item.strict_loading?
      error = assert_raises(Anfs::Model::StrictLoadingViolationError) { item.unit }
      assert_equal "`Anfs::Item` is marked for strict_loading. " \
                   "The Anfs::Unit association named `:unit` cannot be lazily loaded.", error.message
      assert_raises(Anfs::Model::StrictLoadingViolationError) do
        @item.strict_loading.where(id: "anfs-aaaa3").first.blocked_by.to_a
      end
    end

    def test_preloaded_associations_never_raise
      items = @item.strict_loading.where(id: %w[anfs-aaaa2 anfs-aaaa3]).preload(:unit, :blocked_by).to_a
      assert_equal(%w[dsm ui], items.map { it.unit.key })
      assert_equal([["anfs-aaaa1"], %w[anfs-aaaa1 anfs-aaaa2]], items.map { it.blocked_by.map(&:key) })
      assert items.first.blocked_by.first.strict_loading?, "what the preload read is strict too"
      assert_raises(Anfs::Model::StrictLoadingViolationError) { items.first.blocks.to_a }
    end

    def test_strict_loading_bang_on_one_record_and_a_new_query_is_no_lazy_load
      item = @item.find("anfs-aaaa3")
      refute item.strict_loading?
      item.strict_loading!
      assert_raises(Anfs::Model::StrictLoadingViolationError) { item.blocked_by.each(&:key) }
      assert_equal 2, item.blocked_by.count, "a count is a query, as in Rails"
      assert_equal ["anfs-aaaa1"], item.blocked_by.where(unit_id: "dsm").where(id: "anfs-aaaa1").pluck(:id)
      item.strict_loading!(false)
      assert_equal "ui", item.unit.key
      assert_raises(ArgumentError) { item.strict_loading!(mode: :some) }
    end

    def test_strict_loading_by_default
      @item.strict_loading_by_default = true
      assert_raises(Anfs::Model::StrictLoadingViolationError) { @item.find("anfs-aaaa1").unit }
      assert_raises(Anfs::Model::StrictLoadingViolationError) { @item.new("unit_id" => "dsm").unit }
    ensure
      @item.strict_loading_by_default = false
    end

    def test_n_plus_one_only_lets_the_record_load_but_not_what_its_has_many_read
      first = @item.find("anfs-aaaa1")
      first.strict_loading!(mode: :n_plus_one_only)
      assert_equal "dsm", first.unit.key, "the record itself loads lazily"
      blocks = first.blocks.to_a
      assert_equal %w[anfs-aaaa2 anfs-aaaa3], blocks.map(&:key).sort
      assert(blocks.all? { it.strict_loading? && it.strict_loading_all? }, "what its has_many read is strict")
      # the N+1: each of them loading its own unit
      assert_raises(Anfs::Model::StrictLoadingViolationError) { blocks.first.unit }
      refute first.blocks.order(:id).first.strict_loading?, "a new query is not the association's load"
    end

    def test_the_class_mode
      @item.strict_loading_mode :n_plus_one_only
      assert_equal :n_plus_one_only, @item.strict_loading_mode
      item = @item.strict_loading.find("anfs-aaaa1")
      assert item.strict_loading_n_plus_one_only?
      assert_equal "dsm", item.unit.key
      assert_raises(ArgumentError) { @item.strict_loading_mode = :most }
    ensure
      @item.strict_loading_mode :all
    end

    def test_action_on_violation_log
      log = StringIO.new
      @item.logger = ActiveSupport::Logger.new(log)
      @item.action_on_strict_loading_violation = :log
      events = []
      sub = ActiveSupport::Notifications.subscribe("strict_loading_violation.anfs_model") { |*, p| events << p }
      item = @item.strict_loading.find("anfs-aaaa1")
      assert_equal "dsm", item.unit.key, "logged, then loaded"
      assert_match(/`Anfs::Item` is marked for strict_loading. The Anfs::Unit association named `:unit`/, log.string)
      assert_equal([[@item, :unit]], events.map { [it[:owner], it[:reflection].name] })
    ensure
      ActiveSupport::Notifications.unsubscribe(sub) if sub
      @item.action_on_strict_loading_violation = :raise
    end

    def test_validation_never_violates
      item = @item.strict_loading.find("anfs-aaaa2")
      assert item.valid?, item.errors.full_messages.inspect
    end
  end

  class LoadingCallsTest < Case
    IDS = %w[anfs-aaaa1 anfs-aaaa2 anfs-aaaa3 anfs-aaaa4].freeze

    def test_preload_reads_n_rows_and_their_association_in_two_calls
      assert_equal(%w[dsm.record.list dsm.record.list], calls { @item.where(id: IDS).preload(:unit).to_a.each(&:unit) })
      assert_equal({ "store" => "mainstore1", "view" => "dsm.units", "where" => ["id=dsm,ui"] }, asked.last.last,
                   "one call for every id: the units' view")
      assert_equal 2, calls { @item.where(id: IDS).preload(:blocked_by).each { it.blocked_by.to_a } }.size
      assert_equal({ "store" => "mainstore1", "view" => "dsm", "where" => ["id=anfs-aaaa1,anfs-aaaa2"] },
                   asked.last.last)
      assert_equal 3, calls { @item.where(id: IDS).preload(:unit, :blocks).each { [it.unit, it.blocks.to_a] } }.size
      assert_equal({ "store" => "mainstore1", "view" => "dsm", "where" => ["blocked_by_ids=#{IDS.join(",")}"] },
                   asked.last.last)
    end

    def test_lazy_loading_is_a_call_per_row
      # 1 for the rows, 1 for each of the three that has a unit_id (the units' view, its key)
      assert_equal(%w[dsm.record.list dsm.record.list dsm.record.list dsm.record.list],
                   calls { @item.where(id: IDS).each(&:unit) })
      assert_equal 5, calls { @item.where(id: IDS).each { it.blocks.to_a } }.size
    end

    def test_the_item_page_budget_its_unit_blocked_by_blocks_and_external_blocked_by
      seen = calls do
        item = @item.where(id: "anfs-aaaa3").preload(:unit, :blocked_by, :blocks, :external_blocked_by).first
        [item.unit.key, item.blocked_by.map(&:key), item.blocks.to_a, item.external_blocked_by.map(&:find)]
      end
      # the row (external_blocked_by in it); the unit; blocked_by; blocks; otherstor1's
      assert_equal %w[dsm.record.list dsm.record.list dsm.record.list dsm.record.list dsm.store.show
                      dsm.record.list dsm.store.show], seen
    end

    def test_only_preload_no_includes_nor_eager_load
      refute_respond_to @item, :includes
      refute_respond_to @item, :eager_load
      refute_respond_to @item.all, :includes
      refute_respond_to @item.all, :eager_load
      assert_raises(ArgumentError) { @item.where(id: IDS).preload(:nothing).to_a }
    end
  end

  class RailsParityTest < Case
    def test_update_assigns_then_saves
      item = @item.find("anfs-aaaa1")
      assert item.update(state: "ready", unit: @unit.in("mainstore1").find("ui"))
      assert_equal ["state=ready", "unit_id=ui"], @engine.writes.last["assignment"]
      assert_equal "ui", @item.find("anfs-aaaa1").unit_id
      refute item.update(state: "nope")
      assert_equal 1, @engine.writes.size, "nothing written"
      assert_raises(Anfs::Model::RecordInvalid) { item.update!(state: "nope") }
      item.state = "done"
      assert item.update!(priority: 2)
      assert_equal([2, "done"], @item.find("anfs-aaaa1").then { [it.priority, it.state] })
      assert_raises(ActiveModel::UnknownAttributeError) { item.update(nothing: 1) }
    end

    def test_reflections
      assert_equal %i[unit epic parent blocked_by external_blocked_by items children blocks documents units features
                      reports adrs], @item.reflect_on_all_associations.map(&:name)
      assert_equal %i[unit epic parent], @item.reflect_on_all_associations(:belongs_to).map(&:name)
      blocks = @item.reflect_on_association(:blocks)
      assert_equal [:has_many, :blocks, "Anfs::Item", "blocked_by_ids"],
                   [blocks.macro, blocks.name, blocks.class_name, blocks.foreign_key]
      assert_equal :blocked_by, blocks.inverse_of.name
      assert_equal :has_many_by_ids, blocks.inverse_of.macro
      unit = @item.reflect_on_association("unit")
      assert_equal [:belongs_to, "unit_id", :items], [unit.macro, unit.foreign_key, unit.inverse_name]
      assert_same @unit, unit.klass
      assert_equal "Anfs::Unit", unit.class_name, "anfs/unit's class: a document of kind unit (cove)"
      assert @item.reflect_on_association(:external_blocked_by).external?
      assert_nil @item.reflect_on_association(:after_items)
    end

    def test_an_association_never_writes_the_other_end
      refute_respond_to @item.find("anfs-aaaa1"), :blocks=
      unit = @unit.in("mainstore1").find("dsm")
      # dsm document list --kind unit's items column (a count) is the row's; the name is the inverse's
      assert_equal "2", unit.derived["items"]
      assert_kind_of @item.relation_class, unit.items
      item = @item.find("anfs-aaaa4")
      item.blocked_by = [@item.find("anfs-aaaa1")]
      assert_equal ["anfs-aaaa1"], item.blocked_by_ids
      item.save!
      assert_equal [%w[anfs-aaaa4 blocked_by_ids=anfs-aaaa1]], @engine.writes.map { [it["id"], *it["assignment"]] },
                   "only the record's own field"
      assert_includes @item.find("anfs-aaaa1").blocks.map(&:key), "anfs-aaaa4", "the inverse is derived"
    end
  end

  class ExtensionTest < Case
    APP = File.join(FIXTURES, "models")

    def setup
      super
      @registry.load_extensions(APP)
    end

    def test_the_extension_file_reopens_the_built_class
      assert_same @item, @registry.models::Item
      @item.find("anfs-aaaa3").update!(needs: "person")
      assert_equal ["anfs-aaaa3"], @item.ready_for_me.pluck(:id)
      assert_equal ["anfs-aaaa3"], @store.current.items.ready_for_me.pluck(:id), "a scope on the store's items too"
      @item.find("anfs-aaaa1").update!(state: "done", closed_at: Time.now)
      assert_equal ["anfs-aaaa2"], @item.find("anfs-aaaa3").blocked_by.open.pluck(:id)
      assert @item.find("anfs-aaaa3").waiting?
      refute @item.find("anfs-aaaa4").waiting?
    end

    def test_its_validation_runs_with_the_schemas
      item = @item.find("anfs-aaaa1")
      item.title = "Ends with a stop."
      refute item.valid?
      assert_includes item.errors[:title], "ends without a full stop"
      item.title = "x" * 101
      refute item.valid?
      assert(item.errors[:title].any? { it.include?("too long") }, "the schema's still")
    end

    def test_the_dump_is_the_types_classes_not_the_extension
      refute_includes Anfs::Model::Quire::ModelsDump.call(@registry), "ready_for_me"
    end
  end

  class ModelsDumpTest < Case
    def test_the_dump_is_ruby_marked_generated_with_the_macros
      out = Anfs::Model::Quire::ModelsDump.call(@registry)
      assert Prism.parse(out).success?, "valid Ruby"
      assert_match(%r{^# GENERATED by anfs-model's bin/models-dump from the schemas anfs/record, anfs/item, }, out)
      assert_includes out, "class Anfs::Item < Anfs::Model::Quire::Base\n"
      assert_match(%r{^# anfs/item 1\.0\.0 \(\h{16}\): items, its key id}, out)
      assert_includes out, "  attribute :blocked_by_ids, :list\n"
      assert_includes out, %(  belongs_to :unit, class_name: "Anfs::Unit", foreign_key: :unit_id, inverse_of: :items\n)
      item = %(class_name: "Anfs::Item", foreign_key: :blocked_by_ids)
      assert_includes out, "  has_many_by_ids :blocked_by, #{item}, inverse_of: :blocks\n"
      assert_includes out, "  has_many :blocks, #{item}, inverse_of: :blocked_by\n"
      assert_includes out, "external: true"
      states = %(inclusion: {in: ["draft", "ready", "done", "dropped"]})
      assert_includes out, "  validates :state, #{states}, allow_nil: true # the store's, at run time\n"
      assert_includes out, "  def items = Anfs::Item.in(self)\n"
      assert_match(/# derived by the reads, read only: .*\bversion, .*\bblocked, /, out)
      assert_includes out, "class Anfs::Unit < Anfs::Model::Quire::Base\n"
      assert_includes out, "  def units = Anfs::Unit.in(self)\n"
      assert_includes out, "  # delegated_type :recordable", "the record's delegated type"
      assert_match(%r{^  # the parent's fields \(anfs/document\): type, kind, id, title}, out)
      refute_includes out, "class Anfs::Note", "a kind with no fields of its own has no class"
    end

    def test_bin_models_dump_writes_it_to_stdout_from_schemas_read_already
      bin = File.expand_path("../bin/models-dump", __dir__)
      env = { "RUBYLIB" => nil, "ANFS_RPC_URL" => "exec:/usr/bin/false" } # no call reaches an anfs
      sdk = "-I#{File.expand_path("../../ruby/lib", __dir__)}"
      names = %w[record item document unit report adr]
      files = names.flat_map { ["--schema", File.join(FIXTURES, "schemas", "#{it}.json")] }
      out, err, status = Open3.capture3(env, RbConfig.ruby, sdk, bin, *files, "--store", "mainstore1", stdin_data: "")
      assert status.success?, err
      assert_includes out, "class Anfs::Report < Anfs::Model::Quire::Base\n"
      assert_includes out, %(validates :state, inclusion: {in: ["draft", "ready", "done", "dropped"]})
    end
  end
end
