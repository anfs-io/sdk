# frozen_string_literal: true

require "test_helper"

# Anfs::ReadCache's policy: what a ui read is served for as long as it runs, read again behind the
# page, so a page after a quiet spell shows at once (dill anfs-l3ntf); the client's reads use it too
class ReadCacheServedTest < UiTest
  test "a read an hour old is served at once, and read again behind it" do
    clock = ManualClock.new
    cache = Anfs::ReadCache.new(clock:)
    assert_equal 1, cache.cached(:rows, 15) { 1 }
    clock.advance(3600)
    assert_equal 1, cache.cached(:rows, 15) { 2 }
    clock.advance(1)
    assert_equal 2, cache.cached(:rows, 15) { 3 }
  end

  test "the client's reads go through the same policy" do
    cache = FakeTools.new.instance_variable_get(:@client).cache
    assert_instance_of Anfs::ReadCache, cache
    assert_equal Anfs::ReadCache::STALE_TTL, cache.stale_ttl
  end
end
