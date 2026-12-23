# frozen_string_literal: true

require "test_helper"

# Static files from the app's public/ then the toolkit's: an app's file wins, the rest are the kit's
class AssetsTest < UiTest
  test "serves the app's public/ first, then the toolkit's, each file's URL with its digest" do
    roots = Anfs::Assets.default_roots

    assert_equal [File.join(Anfs::UIKit.root, "public"), Anfs::UIKit::PUBLIC], roots.fetch("")
    assert_match %r{\A/app\.css\?v=\h{10}\z}, Anfs::Assets.path("/app.css")
    app_css = Anfs::Assets.file("/app.css", roots)
    assert_equal File.join(Anfs::UIKit.root, "public", "app.css"), app_css
    assert_equal File.join(Anfs::UIKit::PUBLIC, "app.js"), Anfs::Assets.file("/app.js", roots)
  end

  test "lists the modules of both, the app's over the kit's" do
    imports = Anfs::Assets.imports

    assert imports.key?("/app.js")
    assert(imports.keys.any? { it.start_with?("/controllers/") })
  end
end
