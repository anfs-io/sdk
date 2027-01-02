# frozen_string_literal: true

require_relative "../test_helper"

# A page's reads at once (anfs-z1jkv): each on a thread, at most LIMIT at a time, the values in order
class ConcurrentTest < UiTest
  test "runs the blocks at the same time and gives their values in order" do
    latch = Latch.new(3)
    met = Anfs::Concurrent.all(-> { [:a, latch.meet] }, -> { [:b, latch.meet] }, -> { [:c, latch.meet] })

    assert_equal [[:a, true], [:b, true], [:c, true]], met
  end

  test "runs no more than its limit at a time" do
    running = 0
    most = 0
    lock = Mutex.new
    values = Anfs::Concurrent.map(1..6, limit: 2) do |n|
      lock.synchronize { most = [most, running += 1].max }
      sleep 0.02
      lock.synchronize { running -= 1 }
      n * 10
    end

    assert_equal [10, 20, 30, 40, 50, 60], values
    assert_equal 2, most
  end

  test "a block that raises ends no other: it is raised once every block has ended" do
    ran = Queue.new
    error = assert_raises(RuntimeError) do
      Anfs::Concurrent.all(-> { raise "dsm: gone" }, -> { sleep(0.05).then { ran << :slow } }, -> { ran << :fast })
    end

    assert_equal "dsm: gone", error.message
    assert_equal %i[fast slow], [ran.pop, ran.pop]
  end

  test "one block, or none, runs in the caller's thread" do
    assert_equal [Thread.current], Anfs::Concurrent.all(-> { Thread.current })
    assert_empty Anfs::Concurrent.all
  end
end

# The one cache of what the ui read (a plugin's reads, the ui's own: Anfs::RPC#cached)
class ReadCacheTest < UiTest
  def setup = @clock = ManualClock.new
  def teardown = @clock.stop

  test "reads a key once while others ask for it meanwhile, each given its value" do
    cache = Anfs::ReadCache.new(clock: @clock)
    reads = Queue.new
    gate = Queue.new
    block = lambda do
      reads << :read
      gate.pop
    end
    askers = Array.new(3) { Thread.new { cache.cached(:k, 15, &block) } }
    sleep 0.05
    gate << :value

    assert_equal %i[value value value], askers.map(&:value)
    assert_equal 1, reads.size
  end

  test "what a failed first read raised is raised to those that waited on it, and nothing is kept" do
    cache = Anfs::ReadCache.new(clock: @clock)
    gate = Queue.new
    first = Thread.new { cache.cached(:k, 15) { gate.pop.then { raise "wsm: down" } } }
    first.report_on_exception = false
    sleep 0.05
    waiter = Thread.new { cache.cached(:k, 15) { :other } }
    waiter.report_on_exception = false
    sleep 0.05
    gate << :go

    assert_raises(RuntimeError) { first.value }
    assert_raises(RuntimeError) { waiter.value }
    assert_equal :fresh, cache.cached(:k, 15) { :fresh }
  end

  test "a read begun before clear is not kept" do
    cache = Anfs::ReadCache.new(clock: @clock)
    reading = Thread.new { cache.cached(:k, 15) { sleep(0.05).then { :old } } }
    sleep 0.01
    cache.clear
    reading.join

    assert_equal :new, cache.cached(:k, 15) { :new }
  end

  test "keeps a read's result only when it succeeded" do
    answers = [FakeTools.failure("wsm: busy"), { "space" => "anfs" }]
    rpc = FakeTools.new { answers.shift }

    refute rpc.cached { it.wsm.space.show(space: "anfs") }.ok?
    assert rpc.cached { it.wsm.space.show(space: "anfs") }.ok?
    assert rpc.cached { it.wsm.space.show(space: "anfs") }.ok?
    assert_equal 2, rpc.calls.size
    rpc.changed!
    rpc.cached { it.wsm.space.show(space: "anfs") }
    assert_equal 3, rpc.calls.size
  end

  # One cache for every read through the client (the SDK's, anfs-sbfx0): a plugin's and the ui's
  # own, and the models'; a write through the client forgets them
  test "the client's reads share its cache, and a write through it forgets them" do
    rpc = FakeTools.new { |method| method == "wsm.space.show" ? { "space" => "anfs" } : [] }

    rpc.cached { it.wsm.space.show(space: "anfs") }
    rpc.models.wsm.space.show(space: "anfs")
    assert_equal 1, rpc.calls.size
    rpc.call_streaming(rpc.request { it.dsm.item.update(id: "anfs-x", assignment: ["state=done"]) }) { nil }
    rpc.cached { it.wsm.space.show(space: "anfs") }

    assert_equal %w[wsm.space.show wsm.space.show], rpc.calls.map(&:first)
  end

  # dsm's items lists keep their own by the store's version: a version move read the list again by
  # forgetting the client's every read (changed!), so the next page asked every tool again (harvest,
  # anfs-qypns: a space's page 10 s cold)
  test "a plugin's read_now asks the tool each time, keeps nothing and forgets nothing" do
    rpc = FakeTools.new { |method| method == "wsm.space.show" ? { "space" => "anfs" } : [] }
    plugin = Anfs::Plugin.new("items", label: "Items", dir: __dir__, rpc:)

    plugin.read { it.wsm.space.show(space: "anfs") }
    2.times { assert plugin.read_now { it.dsm.item.list(store: "anfs/docs") }.ok? }
    plugin.read { it.wsm.space.show(space: "anfs") }

    assert_equal %w[wsm.space.show dsm.item.list dsm.item.list], rpc.calls.map(&:first)
  end

  # After `fleet leave` in a terminal the fleet's ui showed the fleet for STALE_TTL: the read again
  # failed (in no fleet) and was never stored, so the old value stayed served
  test "a read again that the tool answers with its error forgets the value served meanwhile" do
    answers = [{ "owner" => "demo" }, FakeTools.failure("fleet: in no fleet"), FakeTools.failure("fleet: in no fleet")]
    rpc = FakeTools.new { answers.shift }
    cache = Anfs::ReadCache.new(clock: @clock)
    show = Anfs::RPC.request("fleet.show")

    assert cache.read(rpc, show).ok?
    @clock.advance(Anfs::ReadCache::READ_TTL)

    assert_equal({ "owner" => "demo" }, cache.read(rpc, show).rows, "served while read again")
    @clock.settle
    result = cache.read(rpc, show)

    assert_equal "fleet: in no fleet", result.error
    assert_equal 3, rpc.calls.size
  end

  test "a read again that does not reach the API keeps the old value served" do
    answers = [{ "owner" => "demo" }, FakeTools.failure("connection refused", exit: nil)]
    rpc = FakeTools.new { answers.shift }
    cache = Anfs::ReadCache.new(clock: @clock)
    show = Anfs::RPC.request("fleet.show")

    cache.read(rpc, show)
    @clock.advance(Anfs::ReadCache::READ_TTL)
    cache.read(rpc, show)
    @clock.settle

    assert_equal({ "owner" => "demo" }, cache.read(rpc, show).rows)
    assert_equal 2, rpc.calls.size
  end
end
