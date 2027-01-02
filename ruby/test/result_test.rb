# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# A declared result is a typed object (Anfs::SDK::Result), generated per method from the schema
class ResultTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake
  Dsm = Anfs::SDK::Tools::Dsm

  # results by method, whatever the params
  def client(results = {}) = Anfs.client(transport: Fake.new { |method, *| results.fetch(method) })

  def test_a_list_is_an_array_of_frozen_typed_rows
    rows = client("dsm.item.list" => [{ "id" => "anfs-x", "priority" => 2, "blocked" => false,
                                        "tags" => %w[a] }]).dsm.item.list

    assert_kind_of Array, rows
    row = rows.first

    assert_instance_of Dsm::Item::ListResult, row
    assert_equal ["anfs-x", 2, false, %w[a]], [row.id, row.priority, row.blocked, row.tags]
    assert_predicate row, :frozen?
    assert_predicate row.tags, :frozen?
  end

  def test_a_field_the_result_lacks_is_nil_an_array_empty_and_an_extra_one_is_tolerated
    row = client("dsm.item.list" => [{ "id" => "anfs-x", "a_field_from_a_newer_anfs" => 1 }]).dsm.item.list.first

    assert_nil row.title
    assert_equal [], row.blocked_by_ids
    refute_respond_to row, :a_field_from_a_newer_anfs
    refute_includes row.to_h.keys, :a_field_from_a_newer_anfs
  end

  def test_to_h_and_keyword_building
    row = Dsm::Item::ListResult.from("id" => "anfs-x", "state" => "draft")

    assert_equal "draft", row.to_h[:state]
    assert_equal Dsm::Item::ListResult.members, row.to_h.keys
    assert_equal row, Dsm::Item::ListResult.new(**row.to_h)
    assert_equal "done", row.with(state: "done").state
    assert_equal "anfs-x", Dsm::Item::ListResult.from(id: "anfs-x").id
  end

  def test_a_field_named_as_an_object_method_takes_a_trailing_underscore
    row = client("anfs.config.list" => [{ "name" => "ANFS_X", "class" => "path" }]).anfs.config.list.first

    assert_equal "path", row.class_
    assert_equal Anfs::SDK::Tools::Anfs::Config::ListResult, row.class
    assert_equal "path", row.to_h[:class_]
    assert_equal row, Anfs::SDK::Tools::Anfs::Config::ListResult.from(row.to_h)
    assert_equal "class", Anfs::SDK::Result.wire_key(:class_)
    assert_equal "after_", Anfs::SDK::Result.wire_key(:after_)
  end

  def test_nested_objects_and_lists_of_them_are_results_too
    show = client("dsm.item.show" => { "id" => "anfs-x",
                                       "backlinks" => [{ "id" => "anfs-y", "extra" => 1 }] }).dsm.item.show(ref: "x")

    assert_instance_of Dsm::Item::ShowResult::BacklinksItem, show.backlinks.first
    assert_equal "anfs-y", show.backlinks.first.id
    assert_equal [], show.documents
    assert_equal "anfs-y", show.to_h[:backlinks].first[:id]
  end

  def test_a_nested_object_with_declared_fields
    src = client("anfs.source.show" => { "source" => "anfs/kernel",
                                         "counts" => { "containers" => 3 } }).anfs.source.show(source: "anfs/kernel")

    assert_instance_of Anfs::SDK::Tools::Anfs::Source::ShowResult::Counts, src.counts
    assert_equal 3, src.counts.containers
  end

  def test_a_result_open_in_the_schema_is_the_json_as_it_is
    anfs = client("rpc.discover" => { "openrpc" => "1.3.2" }, "ppm.package.path" => "/x",
                  "ppm.dependency.list" => [{ "a" => 1 }])

    assert_equal({ "openrpc" => "1.3.2" }, anfs.rpc.discover)
    assert_equal "/x", anfs.ppm.package.path(package: "anfs/anfs")
    assert_equal [{ "a" => 1 }], anfs.ppm.dependency.list(package: "x")
  end

  def test_an_action_returns_its_messages_untyped
    anfs = client("ppm.package.install" => [{ "item" => "x", "status" => "installed" }])

    assert_equal [{ "item" => "x", "status" => "installed" }], anfs.ppm.package.install(package_spec: "x")
  end

  def test_a_streaming_call_returns_its_exit_not_a_result
    anfs = client("dsm.item.show" => Fake.streaming(["a line"]))

    assert_equal({ "exit" => 0 }, anfs.dsm.item.show(ref: "x") { nil })
  end

  def test_a_request_built_unsent_is_a_request
    assert_instance_of(Anfs::SDK::Request, Anfs::SDK.request { it.dsm.item.list })
  end

  def test_the_fake_returns_a_result_as_the_wire_would
    row = Dsm::Item::ListResult.from("id" => "anfs-x", "state" => "draft")
    anfs = client("dsm.item.list" => [row],
                  "dsm.item.show" => Dsm::Item::ShowResult.from("id" => "anfs-x",
                                                                "backlinks" => [{ "id" => "y" }]))

    assert_equal [row], anfs.dsm.item.list
    assert_equal "y", anfs.dsm.item.show(ref: "x").backlinks.first.id
  end

  def test_a_text_or_odd_result_is_not_forced_into_a_result
    anfs = client("dsm.item.list" => "no items\n", "dsm.item.show" => nil)

    assert_equal "no items\n", anfs.dsm.item.list
    assert_nil anfs.dsm.item.show(ref: "x")
  end

  def test_every_declared_result_is_typed_by_its_method
    doc = JSON.parse(File.read(File.join(SDKTest::ROOT, "schema", "anfs.openrpc.json")))
    typed = doc["methods"].count do |method|
      schema = method.dig("result", "schema")
      # a list's: anyOf its rows' array and a Page (anfs-gptfs Q18)
      schema = schema["anyOf"].first if schema["anyOf"]&.last == { "$ref" => "#/components/schemas/Page" }
      [schema, schema["items"]].compact.any? { it["type"] == "object" && it["properties"]&.any? }
    end

    assert_operator typed, :>, 50
    assert_equal typed, Anfs::SDK::RESULTS.size
    assert(Anfs::SDK::RESULTS.values.all? { Array(it).first.respond_to?(:from) })
  end

  def test_a_result_can_be_extended_with_fields_of_its_own
    mine = Anfs::SDK::Result.define(**Dsm::Item::ShowResult.specs, holder: nil)
    row = mine.from("id" => "anfs-x", "holder" => "me", "backlinks" => [{ "id" => "y" }])

    assert_equal %w[me y], [row.holder, row.backlinks.first.id]
    assert_equal Dsm::Item::ShowResult.members + [:holder], mine.members
  end

  def test_a_method_called_by_name_or_as_a_request_is_typed_the_same
    anfs = client("dsm.item.list" => [{ "id" => "anfs-x" }])

    assert_equal "anfs-x", anfs.call("dsm.item.list").first.id
    assert_equal "anfs-x", anfs.call(Anfs::SDK.request { it.dsm.item.list }).first.id
    assert_equal "anfs-x", anfs.dsm.item.list.first.id
  end
end
