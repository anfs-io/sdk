# frozen_string_literal: true

require_relative "test_helper"
require "fileutils"
require "json"
require "open3"

# The checked-in stubs are the schema's, and the schema is the installed anfs's
class DriftTest < Minitest::Test
  include SDKTest

  GENERATED = File.join(SDKTest::ROOT, "ruby", "lib", "anfs", "sdk", "generated")
  SCHEMA = File.join(SDKTest::ROOT, "schema", "anfs.openrpc.json")

  def test_the_stubs_are_what_the_schema_generates
    out = File.join(tmpdir, "generated")
    _, err, status = Open3.capture3(RbConfig.ruby, File.join(ROOT, "bin", "generate"), "ruby", "--out", out)
    assert status.success?, err

    assert_equal tree(out), tree(GENERATED), "the stubs differ from schema/anfs.openrpc.json: run bin/generate"
  end

  def test_the_schema_is_the_installed_anfss
    skip_unless_live
    out, err, status = Open3.capture3(RbConfig.ruby, File.join(ROOT, "bin", "export-schema"), "--stdout")
    assert status.success?, err

    assert out == File.read(SCHEMA),
           "schema/anfs.openrpc.json differs from the installed anfs's rpc.discover: run bin/export-schema, " \
           "then bin/generate"
  end

  # Quire is read through dsm (dsm.schema.show; anfs-vpwr0 Q1 d): no quire method in the schema or the stubs, and
  # export-schema leaves out one rpc.discover offers
  def test_no_method_goes_around_dsm_to_quire
    doc = JSON.parse(File.read(SCHEMA))
    assert_empty(doc["methods"].select { it["x-anfs-tool"] == "quire" || it["name"].start_with?("quire.") })
    refute(doc.fetch("x-anfs-tools", {}).key?("quire"))
    assert_empty(Dir.glob("**/quire*", base: GENERATED))

    bin = File.join(tmpdir, "bin")
    FileUtils.mkdir_p(bin)
    method = lambda do |name, tool|
      { "name" => name, "params" => [], "result" => { "name" => "result", "schema" => {} },
        "x-anfs-tool" => tool, "x-anfs-source" => "anfs/kernel" }
    end
    discover = { "openrpc" => "1.3.2", "info" => { "title" => "anfs", "version" => "0.52.0" },
                 "methods" => [method.call("quire.type.show", "quire"), method.call("dsm.schema.show", "dsm")],
                 "x-anfs-tools" => { "quire" => {}, "dsm" => {} } }
    answer = JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "result" => discover })
    File.write(File.join(bin, "anfs"), "#!/bin/sh\ncat >/dev/null\nprintf '%s\\n' '#{answer}'\n")
    File.chmod(0o755, File.join(bin, "anfs"))
    out, err, status = Open3.capture3({ "ANFS_BIN_DIR" => bin }, RbConfig.ruby,
                                      File.join(ROOT, "bin", "export-schema"), "--stdout")
    assert status.success?, err
    got = JSON.parse(out)
    assert_equal(["dsm.schema.show"], got["methods"].map { it["name"] })
    assert_equal(["dsm"], got["x-anfs-tools"].keys)
  end

  private

  def tree(dir)
    Dir.glob("**/*", base: dir).sort.select { File.file?(File.join(dir, it)) }
       .to_h { [it, File.read(File.join(dir, it))] }
  end
end
