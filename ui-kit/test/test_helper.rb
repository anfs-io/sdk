# frozen_string_literal: true

# The toolkit's own tests (Minitest): bin/test runs them in an app's dev image (anfs-ui:dev), the
# SDK beside it (../ruby). An app's tests require "anfs/ui_kit/testing" the same way.
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../ruby/lib", __dir__))
require "tmpdir"
require "anfs/ui_kit"
# the sessions' secret in a directory of the run's own, never the machine's state (SessionSecret)
Anfs::UIKit.configure(name: "kit-test", brand: "kit", service: "kit", top: "/admin",
                      root: File.expand_path("fixtures/app", __dir__),
                      secret_file: File.join(Dir.mktmpdir("kit-test-"), "session.secret"))
require "anfs/ui_kit/testing"
