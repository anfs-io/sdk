# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# Anfs::SDK::Cache (moved down from the ui-kit's ReadCache) and a client's reads through it
class CacheTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake

  # A clock whose time a test moves, its threads run at once
  class TestClock
    attr_accessor :now

    def initialize = @now = 0.0
    def advance(seconds) = @now += seconds
    def thread = yield
  end

  def setup
    @clock = TestClock.new
    @cache = Anfs::SDK::Cache.new(clock: @clock)
  end

  def test_a_value_is_kept_ttl_then_served_stale_while_read_again
    calls = 0
    read = -> { @cache.cached(:k) { calls += 1 } }

    assert_equal 1, read.call
    assert_equal 1, read.call
    @clock.advance(Anfs::SDK::Cache::TTL)

    assert_equal 1, read.call, "the stale value, served while it is read again"
    assert_equal 2, read.call
  end

  def test_past_stale_ttl_it_is_read_again_first
    calls = 0
    @cache.cached(:k) { calls += 1 }
    @clock.advance(Anfs::SDK::Cache::STALE_TTL)

    assert_equal 2, @cache.cached(:k) { calls += 1 }
  end

  def test_an_error_is_raised_and_nothing_kept
    assert_raises(RuntimeError) { @cache.cached(:k) { raise "no" } }
    assert_equal 0, @cache.size
  end

  def test_a_read_again_that_fails_forgets_unless_stale_if_keeps_it
    @cache.cached(:a) { 1 }
    @cache.cached(:b) { 1 }
    @clock.advance(Anfs::SDK::Cache::TTL)
    keep_unreachable = ->(value) { value.is_a?(Anfs::SDK::ConnectionError) }

    @cache.cached(:a, stale_if: keep_unreachable) { raise Anfs::SDK::CallFailed, "gone" }
    @cache.cached(:b, stale_if: keep_unreachable) { raise Anfs::SDK::ConnectionError, "down" }

    assert_equal 2, @cache.cached(:a) { 2 }, "the tool's error forgot it"
    assert_equal 1, @cache.cached(:b) { 2 }, "unreachable: the old value stays"
  end

  def test_clear_forgets
    @cache.cached(:k) { 1 }
    @cache.clear

    assert_equal 2, @cache.cached(:k) { 2 }
  end

  def test_a_clients_reads_through_cached_are_kept_its_writes_clear_them
    fake = Fake.new { |method| method == "wsm.space.show" ? { "space" => "anfs" } : [] }
    anfs = Anfs.client(transport: fake, cache: @cache)

    2.times { assert_equal "anfs", anfs.cached.wsm.space.show(space: "anfs").space }
    assert_equal 1, fake.asked.size, "one read, kept"
    anfs.wsm.space.show(space: "anfs")
    assert_equal 2, fake.asked.size, "the client itself reads afresh"

    anfs.cached.wim.item.update(id: "anfs-x", assignment: ["state=done"])
    anfs.cached.wsm.space.show(space: "anfs")

    assert_equal %w[wsm.space.show wsm.space.show wim.item.update wsm.space.show], fake.asked.map(&:method)
  end

  # 5vye2sapoc: the models' reads (anfs-model's Gateway, call_raw through client.cached) were
  # read afresh every time, a store's documents 5 s on every page of them
  def test_a_raw_read_through_cached_is_kept_apart_from_the_typed_one_its_writes_clear_it
    fake = Fake.new { |method| method == "wsm.space.show" ? { "space" => "anfs" } : [] }
    anfs = Anfs.client(transport: fake, cache: @cache)

    2.times { assert_equal({ "space" => "anfs" }, anfs.cached.call_raw("wsm.space.show", { "space" => "anfs" })) }
    assert_equal 1, fake.asked.size, "one raw read, kept"
    assert_equal "anfs", anfs.cached.wsm.space.show(space: "anfs").space
    assert_equal 2, fake.asked.size, "the typed read is its own"
    anfs.call_raw("wsm.space.show", { "space" => "anfs" })
    assert_equal 3, fake.asked.size, "the client itself reads afresh"

    anfs.cached.call_raw("wim.item.update", { "id" => "anfs-x", "assignment" => ["state=done"] })
    anfs.cached.call_raw("wim.item.update", { "id" => "anfs-x", "assignment" => ["state=done"] })
    anfs.cached.call_raw("wsm.space.show", { "space" => "anfs" })

    assert_equal %w[wsm.space.show wsm.space.show wsm.space.show wim.item.update wim.item.update wsm.space.show],
                 fake.asked.map(&:method), "a write is never kept, and clears"
  end

  def test_a_failed_write_clears_too
    fake = Fake.new { |method| method == "wsm.space.show" ? { "space" => "anfs" } : Fake.failed("no", exit: 1) }
    anfs = Anfs.client(transport: fake, cache: @cache)
    anfs.cached.wsm.space.show(space: "anfs")

    assert_raises(Anfs::SDK::CallFailed) { anfs.wim.item.update(id: "anfs-x", assignment: ["state=done"]) }
    assert_equal 0, @cache.size
  end

  def test_cached_needs_a_cache
    assert_raises(ArgumentError) { Anfs.client(transport: Fake.new).cached }
  end

  def test_a_field_error_and_stale
    anfs = Anfs.client(transport: Fake.new do |method|
      next Fake.failed("anfs-x changed since it was read", exit: 75) if method == "wim.item.create"

      Fake.field_error("a state is one of: draft ready done dropped", field: "state", code: "invalid")
    end)

    error = assert_raises(Anfs::SDK::UsedWrongly) { anfs.wim.item.update(id: "anfs-x", assignment: ["state=x"]) }
    assert_equal ["a state is one of: draft ready done dropped", "state", "invalid"],
                 [error.message, error.field, error.field_code]
    assert_predicate error, :field?
    assert_raises(Anfs::SDK::Stale) { anfs.wim.item.create(title: "x") }
  end

  def test_a_message_that_is_not_a_field_error_is_as_it_is
    error = Anfs::SDK::RemoteError.for("code" => 1, "message" => "{not json}")

    assert_equal "{not json}", error.message
    refute_predicate error, :field?
  end
end
