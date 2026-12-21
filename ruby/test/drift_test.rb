# frozen_string_literal: true

require_relative "test_helper"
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

  private

  def tree(dir)
    Dir.glob("**/*", base: dir).sort.select { File.file?(File.join(dir, it)) }
       .to_h { [it, File.read(File.join(dir, it))] }
  end
end
