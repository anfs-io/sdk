# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"

# The generated models: one per noun with list and show, their names, keys and verbs, the
# overrides (the space tree), and the files as the schema generates them
module ModelTest
  class GeneratedTest < Minitest::Test
    include ModelTest

    def test_the_core_nouns_are_models_by_their_names
      assert_same Anfs::Model::Wsm::Space, Anfs::Space
      assert_same Anfs::Model::Wim::Item, Anfs::Item
      assert_same Anfs::Model::Stm::Stack, Anfs::Stack
      assert_equal :repository, Anfs::Repo.spec.key, "the override: wsm repo show's argument names no field"
      assert_equal :blob, Anfs::Record.spec.version, "dsm record's version is its blob"
    end

    def test_a_noun_two_tools_have_or_anfs_has_stays_namespaced
      refute Anfs.const_defined?(:Event, false), "anfs event and wsm event"
      refute Anfs.const_defined?(:Skill, false), "psm skill and wsm skill"
      assert Anfs::Model::Dsm.const_defined?(:Store, false)
      assert Anfs::Model::Anfs.const_defined?(:Kind, false)
    end

    def test_settings_and_two_part_keys_are_no_models
      refute Anfs::Model::Wsm.const_defined?(:Config, false)
      refute Anfs::Model::Dsm.const_defined?(:RecordQuestion, false)
      refute Anfs::Model::Anfs.const_defined?(:Catalog, false)
    end

    def test_every_model_has_its_key_as_an_attribute_and_its_methods_in_the_schema
      methods = JSON.parse(File.read(File.join(ROOT, "schema", "anfs.openrpc.json")))["methods"]
      schema = methods.to_h { [it["name"], it] }
      Anfs::Model.models.each do |model|
        next if model.name.start_with?("ModelTest::")

        assert_includes model.attribute_names, model.spec.key.to_s, model.name
        %i[list show create update remove].filter_map { model.spec.public_send(it) }.each do |call|
          assert schema.key?(call.fetch(:method)), "#{model.name}: #{call[:method]}"
        end
      end
    end

    def test_item_scope_and_its_verbs
      assert_equal %w[store space], Anfs::Item.spec.scope
      assert_equal "assignment", Anfs::Item.spec.update[:assignment]
      assert_nil Anfs::Item.spec.create[:key], "wim create gives the id"
      assert Anfs::Item.method_defined?(:promote)
      refute Anfs::Item.method_defined?(:destroy_), "no remove verb"
    end

    def test_space_where_organization_is_the_lists_prefix_and_children_the_paths
      fake do |method, params|
        assert_equal "wsm.space.list", method
        rows = %w[anfs anfs/marketing anfs/marketing/blog anfs/technical]
        prefix = params["spec"]
        rows.select { it == prefix.delete_suffix("/") || it.start_with?(prefix) }.map { { "space" => it } }
      end

      assert_equal %w[anfs anfs/marketing anfs/marketing/blog anfs/technical],
                   Anfs::Space.where(organization: "anfs").map(&:space)
      root = Anfs::Space.from_row({ "space" => "anfs" })

      assert_equal %w[anfs/marketing anfs/technical], root.children.map(&:space)
      assert_equal %w[anfs/marketing/blog], Anfs::Space.from_row({ "space" => "anfs/marketing" }).children.map(&:space)
      assert_equal [["wsm.space.list", { "spec" => "anfs/" }]], asked.first(1)
    end

    def test_items_come_typed_from_the_sdk
      fake { [{ "id" => "anfs-x", "state" => "draft", "blocked_by_ids" => ["anfs-y"], "priority" => 1 }] }
      item = Anfs::Item.where(space: "anfs").first(1).first

      assert_equal ["anfs-x", "draft", ["anfs-y"], 1], [item.id, item.state, item.blocked_by_ids, item.priority]
      assert_equal({ "space" => "anfs" }, item.scope)
    end

    def test_the_generated_files_are_what_the_schema_generates
      Dir.mktmpdir do |dir|
        _, err, status = Open3.capture3(File.join(ROOT, "bin", "generate"), "model", "--out", dir)
        assert status.success?, err
        ours = File.join(ROOT, "model", "lib", "anfs", "model", "generated")

        assert_equal Dir.children(ours).sort, Dir.children(dir).sort
        Dir.children(dir).each do |file|
          assert_equal File.read(File.join(dir, file)), File.read(File.join(ours, file)), "#{file}: run bin/generate"
        end
      end
    end

    def test_its_version_is_the_sdks
      assert_equal Anfs::SDK::VERSION, Anfs::Model::VERSION
    end
  end
end
