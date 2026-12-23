# frozen_string_literal: true

require "test_helper"
require "open3"

# The scripts' own tests (test/js, under node, which the dev image has): the sort controller's
# comparisons and the rest of public/'s pure functions
class ScriptsTest < UiTest
  test "pass under node --test" do
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(it, "node") }.find { File.executable?(it) }
    skip "node is not on PATH" unless node

    output, status = Open3.capture2e(node, "--test", "test/js/", chdir: File.expand_path("..", __dir__))
    assert status.success?, output
  end
end
