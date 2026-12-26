# frozen_string_literal: true

require_relative "test_helper"

# The models against the installed anfs, under the read grant: reads only (ANFS_SDK_LIVE=0, or no
# anfs, skips it)
module ModelTest
  class LiveTest < Minitest::Test
    include ModelTest

    ANFS = Anfs::SDK::Socket.anfs

    def setup
      skip "ANFS_SDK_LIVE=0" if ENV["ANFS_SDK_LIVE"] == "0"
      skip "no anfs at #{ANFS}" unless File.executable?(ANFS)
      Anfs::Model.client = Anfs.client(exec: true, grant: "read")
    end

    def test_an_organisations_spaces_and_a_spaces_children
      spaces = Anfs::Space.where(organization: "anfs").map(&:space)
      root = Anfs::Space.find("anfs")

      assert_includes spaces, "anfs"
      assert(spaces.all? { it == "anfs" || it.start_with?("anfs/") })
      assert_predicate root, :detailed?
      assert(root.children.all? { it.space.match?(%r{\Aanfs/[^/]+\z}) })
    end

    def test_a_space_that_is_not_there
      assert_raises(Anfs::Model::RecordNotFound) { Anfs::Space.find("no-such-space-#{Process.pid}") }
    end
  end
end
