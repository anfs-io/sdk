# frozen_string_literal: true

require "test_helper"

# The kinds register (Anfs::KINDS): an app's own kinds and its plugins', each key one owner's
class KindsRegisterTest < UiTest
  def kinds = (@kinds ||= Anfs::Kinds.new)

  def kind(key = "widgets")
    Anfs::Kind.new(key:, label: key.capitalize, tool: "wdg", args: %w[list], id: "widget",
                   columns: { "Widget" => "widget" }, statuses: { good: { "ok" => "Fine." } })
  end

  test "registers a kind under its key, with its owner, and takes it out again" do
    kinds.register(kind, owner: "wdg")

    assert_equal "Widgets", kinds.fetch("widgets").label
    assert_equal "wdg", kinds.owner("widgets")
    kinds.unregister("widgets")
    refute kinds.key?("widgets")
    assert_nil kinds.owner("widgets")
  end

  test "refuses a key another owner holds; its own owner registers it again (a plugin reloaded)" do
    kinds.register(kind, owner: "wdg")

    error = assert_raises(Anfs::Kinds::Taken) { kinds.register(kind, owner: "other") }
    assert_match "widgets", error.message
    kinds.register(kind("widgets"), owner: "wdg")
    assert_equal "wdg", kinds.owner("widgets")
  end

  test "a kind's page is under the app's top, and its list the tool's method" do
    assert_equal "/admin/widgets", kind.path
    assert_equal "wdg.list", kind.list_method
  end

  test "places a path in Admin, the app's top, as is when the top is the root" do
    assert_equal "/admin/items", Anfs.place(nil, "/items")
    Anfs::UIKit.configure(**Anfs::UIKit.config.to_h, top: "")
    assert_equal "/items", Anfs.place(nil, "/items")
  ensure
    Anfs::UIKit.configure(**Anfs::UIKit.config.to_h, top: "/admin")
  end
end
