# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# What anfs 0.52's toolkit API added (anfs-lhj86): the call's limit (rpc_timeout), a refusal as the
# tool's own error, a line's stream, a read made a write by its x-anfs-write-if param
class RpcShapesTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake

  def test_a_client_given_a_timeout_asks_it_of_a_method_that_takes_rpc_timeout
    fake = Fake.new { |method, _params, _streaming| method == "rpc.discover" ? {} : [] }
    Anfs.client(transport: fake, timeout: 600).pcm.container.list
    Anfs.client(transport: fake).pcm.container.list
    Anfs.client(transport: fake).with(timeout: 30).pcm.container.list
    Anfs.client(transport: fake, timeout: 600).call("rpc.discover")

    assert_equal [{ "rpc_timeout" => 600 }, {}, { "rpc_timeout" => 30 }, {}], fake.asked.map(&:params)
  end

  def test_a_methods_own_timeout_param_is_its_own
    fake = Fake.new(["agm.session.wait", { "session" => "s", "timeout" => "5" }] => {})
    Anfs.client(transport: fake).agm.session.wait(session: "s", timeout: "5")

    assert_equal [{ "session" => "s", "timeout" => "5" }], fake.asked.map(&:params)
    assert_equal 600, Anfs::SDK::LIMITS.fetch("pcm.container.up")
  end

  def test_a_refusal_is_the_tools_own_field_error_and_its_next_hint
    error = Anfs::SDK::RemoteError.for(
      "code" => 75, "message" => "no tenant 'x'",
      "data" => { "exit" => 75, "command" => %w[ctm tenant show x], "stderr" => "checking\nno tenant 'x'",
                  "field" => "tenant", "code" => "unknown", "next" => "ctm tenant list" }
    )

    assert_kind_of Anfs::SDK::Stale, error
    assert_equal "no tenant 'x'", error.message
    assert_equal %w[tenant unknown], [error.field, error.field_code]
    assert_equal "ctm tenant list", error.next_command
    assert_equal "checking\nno tenant 'x'", error.stderr
    assert_predicate error, :field?
  end

  def test_a_streaming_lines_stream
    line = Anfs::SDK::Output.from("id" => 1, "stream" => "stderr", "out" => "warming up")

    assert_predicate line, :stderr?
    assert_equal "warming up", line.line
    refute_predicate Anfs::SDK::Output.from("out" => "x"), :stderr?
  end

  def test_a_read_with_its_write_if_param_given_is_a_write
    assert_equal "follow", Anfs::SDK::WRITE_IF.fetch("pcm.container.logs")
    assert_equal "read", Anfs::SDK.grant_of("pcm.container.logs", { container: "postgres" })
    assert_equal "write", Anfs::SDK.grant_of("pcm.container.logs", { container: "postgres", follow: true })
    assert_equal "write", Anfs::SDK.grant_of("pcm.container.up", {})
  end

  def test_a_cached_client_reads_a_write_if_read_afresh
    fake = Fake.new { "a line" }
    anfs = Anfs.client(transport: fake, cache: Anfs::SDK::Cache.new)
    2.times { anfs.cached.call("pcm.container.logs", { "container" => "p", "follow" => true }) }

    assert_equal 2, fake.asked.size
  end
end
