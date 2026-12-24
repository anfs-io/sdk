# frozen_string_literal: true

require "test_helper"

# Anfs::Lister: the store kept current through the toolkit API alone (no bus)
class ListerTest < UiTest
  def kind = Anfs::CoreKinds::ALL.fetch("packages")

  def setup
    @store = Anfs::Store.new
    @hub = Anfs::Hub.new
    @rpc = FakeTools.new({ "ppm.package.list" => [{ "package" => "anfs/pcm", "status" => "installed" }] })
    @lister = Anfs::Lister.new(store: @store, hub: @hub, rpc: @rpc, kinds: [kind])
  end

  test "lists a kind into the store, and tells the hub when it changed" do
    heard = @hub.follow
    @lister.refresh(kind)

    assert_equal ["anfs/pcm"], @store.rows("packages").map(&:package)
    assert_equal "packages", heard.pop(timeout: 1)
    @lister.refresh(kind)
    assert_empty heard # the same rows: nothing to tell
  end

  test "lists it again on a nudge for its tool, and never for another's" do
    clock = ManualClock.new
    lister = Anfs::Lister.new(store: @store, hub: @hub, rpc: @rpc, kinds: [kind], clock:)
    lister.nudge("pcm")
    lister.nudge("ppm")

    assert_equal 1, lister.instance_variable_get(:@wake).fetch("packages").size
  end
end
