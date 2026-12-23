# frozen_string_literal: true

require_relative "test_helper"

# The generated stubs (generated/, from the schema) send their method and params by name
class ToolsTest < Minitest::Test
  include SDKTest

  def setup
    @client = fake_client
  end

  def test_a_tools_method_sends_its_name_and_the_params_given
    sent = @client.dsm.list(state: %w[draft ready], up: true)

    expected = { "method" => "dsm.list", "params" => { "state" => %w[draft ready], "up" => true }, "grant" => "read" }

    assert_equal expected, sent
  end

  def test_a_group_is_an_object_and_its_commands_its_methods
    assert_equal "pmm.image.list", @client.pmm.image.list["method"]
    assert_same @client.pmm.image, @client.pmm.image
  end

  def test_a_required_param_is_a_required_keyword
    assert_raises(ArgumentError) { @client.ppm.install }
    assert_equal({ "package_spec" => "stack/ruby", "yes" => true },
                 @client.ppm.install(package_spec: "stack/ruby", yes: true)["params"])
  end

  def test_an_unknown_param_is_refused_before_anything_is_sent
    assert_raises(ArgumentError) { @client.dsm.list(no_such: 1) }
  end

  def test_a_param_ruby_spells_otherwise_goes_by_its_wire_name
    assert_equal({ "spec_or_file" => "x.yml" }, @client.anfs.event.validate(spec_or_file: "x.yml")["params"])
    assert_equal({ "source" => "acme/tools", "origin" => "o" },
                 @client.anfs.source.add(source: "acme/tools", origin: "o")["params"])
    assert_equal({ "next" => "1.2" }, @client.pcm.outdated(next: "1.2")["params"])
  end

  def test_a_repeatable_param_is_sent_as_an_array_a_one_value_one_as_given
    assert_equal({ "volume" => ["a:/b"], "publish" => %w[80:80 443:443] },
                 @client.pmm.up(volume: "a:/b", publish: %w[80:80 443:443])["params"])
    assert_equal({ "name" => "web" }, @client.pmm.run(name: "web")["params"])
  end

  def test_a_tools_method_is_a_streaming_call_with_a_block
    sent = @client.ppm.install(package_spec: "x") { nil }

    assert_equal({ "package_spec" => "x", "streaming" => true }, sent["params"])
  end

  def test_the_apis_own_methods
    assert_equal "anfs.version", @client.request { it.anfs.version }.method
    assert_equal "rpc.discover", @client.rpc.discover["method"], "its result is open: the JSON as it is"
    refute_respond_to @client.anfs, :run, "anfs.run is gone: a tool's method instead"
  end

  def test_every_method_is_stable_or_experimental_and_its_docs_say_which
    doc = JSON.parse(File.read(File.join(SDKTest::ROOT, "schema", "anfs.openrpc.json")))

    assert_equal [], doc["methods"].map { it["x-anfs-stability"] } - %w[stable experimental]
    source = File.read(File.join(SDKTest::ROOT, "ruby", "lib", "anfs", "sdk", "generated", "tools", "dsm.rb"))
    stable = doc["methods"].select { it["x-anfs-stability"] == "stable" && it["x-anfs-tool"] == "dsm" }
    assert_equal doc["methods"].count { it["x-anfs-tool"] == "dsm" } - stable.size,
                 source.scan("Experimental: it may change or go in any release.").size
  end

  def test_the_schema_names_each_methods_tool_package_and_source
    doc = JSON.parse(File.read(File.join(SDKTest::ROOT, "schema", "anfs.openrpc.json")))

    # core's own tools, the distro's anfs and ppm, are in no package: no source
    assert_equal([nil, "anfs/kernel"], doc["methods"].map { it["x-anfs-source"] }.uniq.sort_by(&:to_s))
    # a package's anfs-<name> is its own tool, "anfs <name>" (anfs/anfsd's anfs inbox)
    assert_equal "anfs inbox", doc["methods"].find { it["name"] == "anfs.inbox.list" }["x-anfs-tool"]
    assert_equal "anfs/dsm", doc["methods"].find { it["name"] == "dsm.list" }["x-anfs-package"]
    assert_equal doc["methods"].map { it["x-anfs-tool"] }.uniq.sort, doc["x-anfs-tools"].keys.sort
    assert(doc["x-anfs-tools"].values.all? { !it["summary"].to_s.empty? }, "every tool has its summary")
  end

  def test_grants_and_the_schema_version
    assert_equal "read", Anfs::SDK::GRANTS.fetch("dsm.list")
    assert_equal "write", Anfs::SDK::GRANTS.fetch("ppm.install")
    assert_equal Anfs::SDK::VERSION, Anfs::SDK::SCHEMA_VERSION, "the SDK is released in lockstep with the schema's anfs"
  end
end
