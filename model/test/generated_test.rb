# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"
require_relative "fixtures/ctm_schema"

# The generated models: one per noun with list and show, their names, keys and verbs, the
# overrides (the space tree), and the files as the schema generates them
module ModelTest
  class GeneratedTest < Minitest::Test
    include ModelTest

    def test_the_core_nouns_are_models_by_their_names
      assert_same Anfs::Model::Wsm::Space, Anfs::Space
      assert_same Anfs::Model::Stm::Stack, Anfs::Stack
      assert_equal :repository, Anfs::Repo.spec.key, "the override: wsm repo show's argument names no field"
      assert_equal :blob, Anfs::Model::Dsm::Record.spec.version, "dsm record's version is its blob"
    end

    # A kernel schema's name is its class's (Anfs::Item: anfs/item's, beret Decided 25): the tool's
    # model of the same noun stays Anfs::Model::<Tool>::<Noun>
    def test_a_schemas_name_is_never_a_generated_alias
      %i[Item Record Document Unit Report Context Adr Release].each do |name|
        held = Anfs.const_defined?(name, false) ? Anfs.const_get(name, false) : nil
        refute held && held < Anfs::Model::Base, "Anfs::#{name} is a schema's class, never a tool's model"
      end
      assert Anfs::Model::Dsm.const_defined?(:Item, false)
      assert Anfs::Model::Dsm.const_defined?(:Record, false)
    end

    def test_a_noun_two_tools_have_or_anfs_has_stays_namespaced
      refute Anfs.const_defined?(:Event, false), "anfs event and wsm event"
      refute Anfs.const_defined?(:Skill, false), "psm skill and wsm skill"
      assert Anfs::Model::Dsm.const_defined?(:Store, false)
      assert Anfs::Model::Anfs.const_defined?(:Kind, false)
    end

    def test_settings_and_two_part_keys_naming_no_field_are_no_models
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
      assert_equal %w[store space], Anfs::Model::Dsm::Item.spec.scope
      assert_equal "assignment", Anfs::Model::Dsm::Item.spec.update[:assignment]
      assert_nil Anfs::Model::Dsm::Item.spec.create[:key], "dsm item create gives the id"
      refute Anfs::Model::Dsm::Item.method_defined?(:promote),
             "promote is update kind=plan, a row's create --from (cove)"
      refute Anfs::Model::Dsm::Item.method_defined?(:destroy_), "no remove verb"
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
      item = Anfs::Model::Dsm::Item.where(space: "anfs").first(1).first

      assert_equal ["anfs-x", "draft", ["anfs-y"], 1], [item.id, item.state, item.blocked_by_ids, item.priority]
      assert_equal({ "space" => "anfs" }, item.scope)
    end

    # Its key is its id (c763fa51): show takes a ref, the answers fill id, and save sends it
    def test_an_item_found_by_its_ref_saves_by_its_id
      fake do |method, params|
        { "dsm.item.show" => { "id" => params["ref"], "state" => "draft", "version" => "v1" },
          "dsm.item.update" => [] }.fetch(method)
      end
      item = Anfs::Model::Dsm::Item.find("cnfs-dak1", space: "cnfs")

      assert_equal %w[cnfs-dak1 cnfs-dak1], [item.key, item.to_param]
      item.state = "ready"

      assert item.save
      assert_equal ["dsm.item.update", { "space" => "cnfs", "yes" => true, "id" => "cnfs-dak1",
                                         "assignment" => ["state=ready"], "if" => "v1" }], asked[1]
    end

    # Every model's key is a field the record its show answers fills (when it declares one): a
    # key no answer fills sends no key
    def test_every_models_key_is_a_field_its_show_fills
      schema = JSON.parse(File.read(File.join(ROOT, "schema", "anfs.openrpc.json")))
      methods = schema["methods"].to_h { [it["name"], it] }
      Anfs::Model.models.each do |model|
        next if model.name.start_with?("ModelTest::") || !model.spec.show

        shown = methods.dig(model.spec.show.fetch(:method), "result", "schema") || {}
        next unless shown["type"] == "object" && shown["properties"]

        assert_includes shown["properties"].keys, model.spec.key.to_s,
                        "#{model.name}: #{model.spec.show[:method]} fills no #{model.spec.key}"
      end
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

    # Another source's tool (ctm): its files generated from its schema, loaded under ModelTest
    def ctm_models
      @ctm_models ||= Dir.mktmpdir do |dir|
        schema = File.join(dir, "ctm.openrpc.json")
        File.write(schema, JSON.generate(CtmSchema.doc))
        _, err, status = Open3.capture3(File.join(ROOT, "bin", "generate"), "model", "--schema", schema, "--out",
                                        File.join(dir, "out"))
        assert status.success?, err
        source = File.read(File.join(dir, "out", "ctm.rb"))
        assert_includes File.read(File.join(dir, "out", "models.rb")), "Instance = ::Anfs::Model::Ctm::Instance"
        refute_includes File.read(File.join(dir, "out", "models.rb")), "Lease =", "a noun with no show has no alias"
        GeneratedTest.module_eval(source.sub("module Anfs\n  module Model\n", "module CtmGenerated\n  module Model\n"))
        GeneratedTest::CtmGenerated::Model::Ctm
      end
    end

    def test_a_two_argument_show_is_a_model_its_first_argument_a_parent_it_keeps
      instance = ctm_models::Instance
      assert_equal :name, instance.spec.key
      assert_equal({ method: "ctm.instance.show", key: "name", params: %w[tenant name], parents: %w[tenant] },
                   instance.spec.show)
      assert_equal %w[tenant], instance.spec.parents
      assert_includes instance.spec.scope, "tenant"
      fake { |method, params| method == "ctm.instance.show" ? params.merge("status" => "up") : [] }

      found = instance.find("web", tenant: "acme")
      assert_equal [["ctm.instance.show", { "tenant" => "acme", "name" => "web" }]], asked
      assert_equal %w[acme web up], [found.tenant, found.name, found.status]
      assert_equal({ "tenant" => "acme" }, found.scope)
    end

    def test_a_row_read_across_parents_keeps_its_own_as_its_scope
      instance = ctm_models::Instance
      rows = [{ "tenant" => "acme", "name" => "web" }, { "tenant" => "bolt", "name" => "db" }]
      fake { |method, params| method.end_with?("list") ? rows : params.merge("status" => "up") }
      db = instance.all.to_a.last
      assert_equal({ "tenant" => "bolt" }, db.scope)
      db.reload
      assert_equal ["ctm.instance.show", { "tenant" => "bolt", "name" => "db" }], asked.last
      db.destroy
      assert_equal ["ctm.instance.remove", { "tenant" => "bolt", "yes" => true, "name" => "db" }], asked.last
    end

    def test_creates_own_params_are_attributes_and_sent
      instance = ctm_models::Instance
      assert_includes instance.attribute_names, "size"
      refute_includes instance.attribute_names, "dry_run"
      fake { |method, params| method == "ctm.instance.create" ? [{ "name" => "web" }] : params }

      made = instance.create(tenant: "acme", name: "web", size: "small", token: "a-secret-token")
      assert_predicate made, :persisted?
      assert_equal ["ctm.instance.create",
                    { "tenant" => "acme", "name" => "web", "size" => "small", "token" => "a-secret-token",
                      "yes" => true }],
                   asked.first
      assert_equal %w[token], instance.secrets
      draft = instance.new(name: "x", token: "a-secret-token")
      refute_includes draft.inspect, "a-secret-token"
      refute_includes draft.to_json, "a-secret-token"
    end

    def test_a_noun_with_no_show_is_found_by_its_list
      lease = ctm_models::Lease
      assert_nil lease.spec.show
      assert_equal :lease, lease.spec.key
      assert_equal %w[tenant], lease.spec.scope
      rows = [{ "lease" => "l1", "until" => "soon" }, { "lease" => "l12" }]
      fake { |_, params| rows.select { it["lease"] == params["lease"] } }

      found = lease.find("l1", tenant: "acme")
      assert_equal [["ctm.lease.list", { "tenant" => "acme", "lease" => "l1" }]], asked
      assert_equal %w[l1 soon], [found.lease, found.until]
      refute_predicate found, :detailed?
      assert_raises(Anfs::Model::RecordNotFound) { lease.find("nope", tenant: "acme") }
      found.destroy
      assert_equal ["ctm.lease.remove", { "tenant" => "acme", "yes" => true, "lease" => "l1" }], asked.last
    end

    def test_a_show_that_says_not_found_or_no_store
      instance = ctm_models::Instance
      fake { Fake.failed("acme/web: no such instance", exit: 66) }
      assert_raises(Anfs::Model::RecordNotFound) { instance.find("web", tenant: "acme") }
      assert_equal 1, asked.size, "66 is not found: no list asked"
      fake { Fake.failed("no tenant store here", exit: 68) }
      assert_raises(Anfs::Model::StoreNotReachable) { instance.find("web", tenant: "acme") }
    end

    def test_its_version_is_the_sdks
      assert_equal Anfs::SDK::VERSION, Anfs::Model::VERSION
    end
  end
end
