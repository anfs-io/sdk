# frozen_string_literal: true

require "test_helper"

# The core tools' kinds (Anfs::CoreKinds): the app registers those it shows
class CoreKindsTest < UiTest
  test "has Sources, Stacks and Packages, core's lists" do
    assert_equal %w[sources stacks packages], Anfs::CoreKinds::ALL.keys
    assert_equal %w[anfs.source.list stm.stack.list ppm.package.list], Anfs::CoreKinds::ALL.values.map(&:list_method)
  end

  test "registers the ones named, the app's own" do
    Anfs::CoreKinds.register("packages")

    assert_equal "/admin/packages", Anfs::KINDS.fetch("packages").path
    assert_nil Anfs::KINDS.owner("packages")
  ensure
    Anfs::KINDS.unregister("packages")
  end

  test "offers Push to a source with unpushed commits only" do
    sources = Anfs::CoreKinds::ALL.fetch("sources")
    row = Struct.new(:source, :status)

    assert_equal ["push", "anfs/kernel"], sources.action.call(row.new("anfs/kernel", "dirty, unpushed"))
    assert_nil sources.action.call(row.new("anfs/kernel", "no upstream"))
  end
end
