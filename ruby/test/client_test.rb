# frozen_string_literal: true

require_relative "test_helper"

class ClientTest < Minitest::Test
  include SDKTest

  def test_exec_runs_anfs_rpc_under_the_grant_and_returns_the_result
    @client = fake_client(grant: "write")

    result = @client.call("wim.item.list", state: "draft")

    assert_equal({ "method" => "wim.item.list", "params" => { "state" => "draft" }, "grant" => "write" }, result)
    assert_equal "exec:#{FAKE} rpc --grant write", @client.url
  end

  def test_exec_keeps_one_process_and_counts_the_ids
    log = File.join(tmpdir, "log")
    @client = Anfs.client(version_check: false, exec: [FAKE, "rpc", "--grant", "read"])
    with_env("FAKE_RPC_LOG" => log) do
      @client.call("a.b")
      @client.call("c.d")
    end

    ids = File.readlines(log).map { JSON.parse(it)["id"] }

    assert_equal [1, 2], ids
  end

  def test_the_read_grant_is_the_default_and_a_grant_is_read_or_write
    assert_equal "read", fake_client.call("x.y")["grant"]
    assert_raises(ArgumentError) { fake_client(grant: "admin") }
  end

  %i[tcp unix].each do |kind|
    define_method(:"test_the_socket_over_#{kind}_keeps_one_connection") do
      @client = Anfs.client(version_check: false, url: fake_socket(kind, "--grant", "read"))

      assert_equal "read", @client.call("ppm.package.list")["grant"]
      assert_equal "ppm.package.show", @client.call("ppm.package.show", package: "x")["method"]
      assert_equal 1, @accepts
    end
  end

  def test_the_token_line_goes_once_per_connection
    log = File.join(tmpdir, "log")
    url = with_env("FAKE_RPC_LOG" => log) { fake_socket(:tcp, "--token", "abc") }
    @client = Anfs.client(version_check: false, url:, token: "abc")
    with_env("FAKE_RPC_LOG" => log) { 3.times { @client.call("x.y") } }

    lines = File.readlines(log).map { JSON.parse(it) }

    assert_equal [{ "token" => "abc" }, 1, 2, 3], [lines.first, *lines.drop(1).map { it["id"] }]
    assert_equal 1, @accepts
  end

  def test_several_requests_in_flight_on_one_connection_each_answered_as_it_is_ready
    @client = Anfs.client(version_check: false, url: concurrent_socket)
    done = Queue.new
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    threads = [1, 1].map { |s| Thread.new { done << [:slow, @client.call("fake.sleep", seconds: s)] } }
    sleep 0.1
    threads << Thread.new { done << [:quick, @client.call("x.y")] }

    first = done.pop
    threads.each(&:join)
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal [:quick, { "method" => "x.y", "conn" => 1 }], first
    assert_operator took, :<, 1.8, "two 1 s requests were not in flight at once"
    assert_equal 1, @accepts
  end

  def test_a_streaming_calls_lines_while_another_request_is_answered
    @client = Anfs.client(version_check: false, url: concurrent_socket)
    lines = []
    stream = Thread.new { @client.call("fake.stream") { lines << it.line } }
    sleep 0.05

    assert_equal "x.y", @client.call("x.y")["method"]
    assert_equal({ "exit" => 0 }, stream.value)
    assert_equal %w[one two], lines
  end

  def test_a_dropped_connection_fails_what_was_in_flight_and_the_next_request_connects_again
    @client = Anfs.client(version_check: false, url: concurrent_socket)
    slow = Thread.new do
      @client.call("fake.sleep", seconds: 1)
    rescue Anfs::SDK::Error => e
      e
    end
    sleep 0.1

    assert_raises(Anfs::SDK::ConnectionError) { @client.call("fake.drop") }
    assert_kind_of Anfs::SDK::ConnectionError, slow.value
    assert_equal 2, @client.call("x.y")["conn"]
  end

  def test_an_idle_connection_is_opened_again
    transport = Anfs::SDK::Transport::Socket.new(concurrent_socket, idle: 0.2)
    @client = Anfs::SDK::Client.new(version_check: false, transport:)

    assert_equal 1, @client.call("x.y")["conn"]
    assert_equal 1, @client.call("x.y")["conn"]
    sleep 0.3

    assert_equal 2, @client.call("x.y")["conn"]
  end

  def test_the_token_line_goes_first_from_a_token_or_its_file
    url = fake_socket(:tcp, "--token", "abc")
    File.write(File.join(tmpdir, "token.read"), "abc\n")

    assert_equal "x.y", Anfs.client(version_check: false, url:, token: "abc").call("x.y")["method"]
    token_file = File.join(tmpdir, "token.read")

    assert_equal "x.y", Anfs.client(version_check: false, url:, token_file:).call("x.y")["method"]
    error = assert_raises(Anfs::SDK::Unauthorized) { Anfs.client(version_check: false, url:, token: "nope").call("x.y") }
    assert_equal(-32_001, error.code)
    assert_raises(Anfs::SDK::Unauthorized) { Anfs.client(version_check: false, url:).call("x.y") }
  end

  def test_the_environment_names_the_api_as_pcm_gives_it_a_container
    url = fake_socket(:tcp, "--token", "abc")
    client = Anfs.client(version_check: false, env: { "ANFS_RPC_URL" => url, "ANFS_RPC_TOKEN" => "abc" })

    assert_equal url, client.url
    assert_equal "x.y", client.call("x.y")["method"]
    assert_equal "exec:/opt/anfs/bin/anfs rpc --grant read", Anfs.client(env: { "ANFS_BIN_DIR" => "/opt/anfs/bin" }).url
  end

  def test_a_url_is_tcp_unix_or_exec
    assert_raises(ArgumentError) { Anfs.client(url: "http://localhost:47100") }
    assert_equal "exec:/x/anfs rpc --grant write", Anfs.client(url: "exec:/x/anfs", grant: "write").url
  end

  def test_this_machines_socket_from_the_state_directory
    FileUtils.mkdir_p(File.join(tmpdir, "rpc"))
    File.write(File.join(tmpdir, "rpc", "port"), "47999\n")
    env = { "ANFS_STATE_HOME" => tmpdir, "XDG_RUNTIME_DIR" => "/run/user/7" }

    client = Anfs.client(socket: true, grant: "write", env:)

    expected = RUBY_PLATFORM.include?("darwin") ? "tcp://127.0.0.1:47999" : "unix:///run/user/7/anfs/rpc-write.sock"
    assert_equal expected, client.url
  end

  def test_errors_by_code
    @client = fake_client
    {
      -32_700 => Anfs::SDK::ParseError, -32_600 => Anfs::SDK::InvalidRequest, -32_601 => Anfs::SDK::MethodNotFound,
      -32_602 => Anfs::SDK::InvalidParams, -32_001 => Anfs::SDK::Unauthorized, -32_002 => Anfs::SDK::Refused,
      -32_003 => Anfs::SDK::Busy, -32_004 => Anfs::SDK::NoDetachedCall, 1 => Anfs::SDK::CallFailed,
      3 => Anfs::SDK::CallFailed, 64 => Anfs::SDK::UsedWrongly, 66 => Anfs::SDK::NotFound, 68 => Anfs::SDK::NoStore,
      69 => Anfs::SDK::Missing,
      77 => Anfs::SDK::NeedsTerminal, 124 => Anfs::SDK::TimedOut, -32_099 => Anfs::SDK::RemoteError
    }.each do |code, klass|
      error = assert_raises(klass) { @client.call("fake.fail", code:, message: "m#{code}") }
      assert_equal [code, "m#{code}"], [error.code, error.message]
      assert_kind_of Anfs::SDK::RemoteError, error
    end
  end

  def test_a_failed_run_keeps_its_exit_and_command_and_a_77_says_needs_terminal
    @client = fake_client
    data = { "exit" => 77, "needs" => "terminal", "command" => %w[pmm up -y alpha] }

    error = assert_raises(Anfs::SDK::NeedsTerminal) { @client.call("fake.fail", code: 77, message: "sudo", data:) }

    assert_equal [77, %w[pmm up -y alpha], true], [error.exit_code, error.command, error.needs_terminal?]
    assert_kind_of Anfs::SDK::CallFailed, error
  end

  def test_a_streaming_call_yields_this_requests_lines_then_returns_the_result
    @client = fake_client
    lines = []

    result = @client.call("fake.streaming") { lines << it }

    assert_equal({ "exit" => 0 }, result)
    assert_equal ["one", "  stack/ruby  installed  3.4", "two"], lines.map(&:line)
    assert_equal({ "item" => "stack/ruby", "status" => "installed", "detail" => "3.4" }, lines[1].data)
  end

  def test_a_streaming_call_asks_for_streaming
    @client = fake_client

    assert_equal({ "streaming" => true }, @client.call("x.y") { nil }["params"])
  end

  def test_output_lines_as_the_tool_prints_them
    {
      { "note" => "starting" } => "starting", { "warning" => "careful" } => "warning: careful",
      { "next" => "ppm show x" } => "next: ppm show x", { "summary" => "Installed 1", "exit" => 0 } => "Installed 1",
      { "item" => "stack/git", "status" => "kept", "detail" => nil } => "  stack/git  kept",
      { "result" => { "id" => "x" } } => '{"id":"x"}'
    }.each { |data, line| assert_equal line, Anfs::SDK::Output.new(out: nil, data:).line }
  end

  def test_a_timeout_ends_the_pipe_and_the_next_request_starts_another
    @client = fake_client(timeout: 0.3)

    assert_raises(Anfs::SDK::Timeout) { @client.call("fake.sleep", seconds: 2) }
    assert_equal "x.y", @client.call("x.y")["method"]
    assert_equal "slept", @client.with(timeout: 5).call("fake.sleep", seconds: 0.5)
  end

  def test_a_timeout_over_the_socket
    client = Anfs.client(version_check: false, url: fake_socket(:tcp), timeout: 0.3)

    assert_raises(Anfs::SDK::Timeout) { client.call("fake.sleep", seconds: 2) }
  end

  def test_an_end_without_a_response_says_what_the_process_said
    @client = fake_client

    error = assert_raises(Anfs::SDK::ConnectionError) { @client.call("fake.die") }

    assert_match(/ended without a response \(exit 3\): fake: died/, error.message)
    assert_equal "x.y", @client.call("x.y")["method"]
  end

  def test_a_response_that_is_not_json
    assert_raises(Anfs::SDK::ConnectionError) { fake_client.call("fake.garbage") }
  end

  def test_nothing_listening_and_no_such_program
    port = TCPServer.new("127.0.0.1", 0).then { |s| s.addr[1].tap { s.close } }

    error = assert_raises(Anfs::SDK::ConnectionError) { Anfs.client(version_check: false, url: "tcp://127.0.0.1:#{port}").call("x.y") }
    assert_match(%r{toolkit API at tcp://127.0.0.1:#{port}}, error.message)
    assert_raises(Anfs::SDK::ConnectionError) { Anfs.client(version_check: false, exec: "/nonexistent/anfs").call("x.y") }
  end

  private

  def with_env(vars)
    old = vars.to_h { [it, ENV.fetch(it, nil)] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end
end
