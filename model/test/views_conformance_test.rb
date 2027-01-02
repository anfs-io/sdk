# frozen_string_literal: true

require_relative "test_helper"

# dsm's view read by the models equals dsm item list --json on every item (keel Plan step 5): against
# a toolkit, a sandbox clone's (never a real store: the job's sandbox, its origin removed). Skipped
# unless pointed at one: ANFS_MODEL_VIEWS_STORE=<store> (its id, wsm repository id or label), the
# client as Anfs.client finds it (ANFS_RPC_URL and ANFS_RPC_TOKEN, else the installed anfs's pipe),
# and ANFS_SDK_LIVE not 0. Read only.
class ViewsConformanceTest < Minitest::Test
  def setup
    @store = ENV.fetch("ANFS_MODEL_VIEWS_STORE", "")
    skip "not pointed at a toolkit: ANFS_MODEL_VIEWS_STORE=<a sandbox store>" if @store.empty?
    skip "ANFS_SDK_LIVE=0" if ENV["ANFS_SDK_LIVE"] == "0"

    @client = Anfs.client
    @registry = Anfs::Model::Registry.new(store: @store, client: @client)
    @item = @registry.model(:item)
  end

  def teardown
    Anfs::Model::Registry.current = nil
    super
  end

  def list_rows
    rows = @client.call_raw("dsm.item.list", { "store" => @registry.current_store_id })
    (rows.is_a?(Hash) ? rows["rows"] : rows).to_h { [it["id"], it] }
  end

  def test_the_views_rows_equal_the_item_lists_on_every_item
    view = @registry.gateway.rows("item", store: @registry.current_store_id).to_h { [it["id"], it] }
    list = list_rows
    assert_equal list.keys.sort, view.keys.sort, "the same items"
    list.each { |id, row| assert_equal row, view.fetch(id), id }
  end

  def test_the_models_records_hold_the_item_lists_values
    list = list_rows
    records = @item.all.to_a
    assert_equal list.size, records.size
    reader = @item.reader
    records.each do |record|
      row = reader.decode(list.fetch(record.key))
      record.class.field_names.each do |field|
        next unless row.key?(field)

        assert_equal row[field], record.raw(field), "#{record.key} #{field}"
      end
      assert_equal row.slice(*record.class.derived_names), record.derived, record.key
      assert_equal row.except(*record.class.field_names, *record.class.derived_names), record.extras, record.key
    end
  end
end
