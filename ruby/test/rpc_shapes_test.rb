# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# What anfs 0.52's toolkit API added (anfs-lhj86): the call's limit (rpc_timeout), a refusal as the
# tool's own error, a line's stream, a read made a write by its x-anfs-write-if param
class RpcShapesTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake

  def test_a_client_given_an_rpc_timeout_asks_it_of_a_method_that_takes_it
    fake = Fake.new { |method, _params, _streaming| method == "rpc.discover" ? {} : [] }
    Anfs.client(transport: fake, rpc_timeout: 600).pcm.container.list
    Anfs.client(transport: fake, timeout: 5).pcm.container.list
    Anfs.client(transport: fake).with(rpc_timeout: 30).pcm.container.list
    Anfs.client(transport: fake).call("pcm.container.list", { "rpc_timeout" => 7 })
    Anfs.client(transport: fake, rpc_timeout: 600).call("rpc.discover")

    assert_equal [{ "rpc_timeout" => 600 }, {}, { "rpc_timeout" => 30 }, { "rpc_timeout" => 7 }, {}],
                 fake.asked.map(&:params)
  end

  def test_the_client_waits_past_an_asked_limit
    waits = []
    transport = Fake.new { [] }
    transport.define_singleton_method(:request) do |request, timeout: nil, &b|
      waits << timeout
      super(request, timeout:, &b)
    end
    anfs = Anfs.client(transport:, timeout: 90)
    anfs.pcm.container.list
    anfs.with(rpc_timeout: 600).pcm.container.list
    anfs.with(rpc_timeout: 10).pcm.container.list
    anfs.with(rpc_timeout: 600).pcm.container.list { nil }

    assert_equal [90, 605, 90, nil], waits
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

  def test_a_secrets_params_are_a_table_and_masked_by_it
    assert_equal %w[auth], Anfs::SDK::SENSITIVE.fetch("anfs.subscription.create")
    assert Anfs::SDK.sensitive?("anfs.subscription.create", :auth)
    refute Anfs::SDK.sensitive?("anfs.subscription.create", "label")
    refute Anfs::SDK.sensitive?("pcm.container.logs", "container")
    params = { auth: "s3cr3t-value", label: "Safari", endpoint: nil }

    assert_equal({ auth: "<sensitive>", label: "Safari", endpoint: nil },
                 Anfs::SDK.mask("anfs.subscription.create", params))
    assert_equal({ "container" => "p" }, Anfs::SDK.mask("pcm.container.logs", { "container" => "p" }))
    request = Anfs::SDK.request("anfs.subscription.create", params)
    assert_equal %w[anfs.subscription.create auth=<sensitive> label=Safari], request.words
    refute_includes request.inspect, "s3cr3t"
    assert_equal "s3cr3t-value", request.params["auth"], "what is sent is the value"
  end

  def test_a_cached_client_reads_a_write_if_read_afresh
    fake = Fake.new { "a line" }
    anfs = Anfs.client(transport: fake, cache: Anfs::SDK::Cache.new)
    2.times { anfs.cached.call("pcm.container.logs", { "container" => "p", "follow" => true }) }

    assert_equal 2, fake.asked.size
  end
end
