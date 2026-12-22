# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "anfs/sdk"
require "minitest/autorun"
require "socket"
require "tmpdir"

module SDKTest
  FAKE = File.expand_path("support/fake-anfs-rpc", __dir__)
  ROOT = File.expand_path("../..", __dir__)
  ANFS = Anfs::SDK::Socket.anfs

  # The tests against the installed anfs: none when there is none, or ANFS_SDK_LIVE=0 (CI)
  def skip_unless_live
    skip "ANFS_SDK_LIVE=0" if ENV["ANFS_SDK_LIVE"] == "0"
    skip "no anfs at #{ANFS}" unless File.executable?(ANFS)
  end

  # A client over a pipe to the fake, without the version check (version_test.rb has it)
  def fake_client(**) = Anfs.client(exec: FAKE, version_check: false, **)

  # A socket as core's: each connection one fake `anfs rpc`, the connection its stdin and
  # stdout. Returns the URL; stopped after the test.
  def fake_socket(kind = :tcp, *)
    server = kind == :tcp ? TCPServer.new("127.0.0.1", 0) : UNIXServer.new(File.join(tmpdir, "rpc.sock"))
    url = kind == :tcp ? "tcp://127.0.0.1:#{server.addr[1]}" : "unix://#{server.path}"
    @servers = [*@servers, server]
    @accepts = 0
    Thread.new do
      loop do
        conn = server.accept
        @accepts += 1
        Process.detach(Process.spawn(FAKE, "rpc", *, in: conn, out: conn, err: File::NULL))
        conn.close
      end
    rescue IOError, Errno::EBADF
      nil
    end
    url
  end

  # A server as anfsd's: one connection answers many requests at once, each in its own thread,
  # in the order they finish. fake.sleep {seconds} sleeps first; fake.stream sends two call.output
  # lines a moment apart, then {"exit":0}; fake.drop closes the connection without a response;
  # any other method answers {"method", "conn"} (conn: the connection's number). Returns the URL;
  # @accepts counts the connections, @lines what was read.
  def concurrent_socket
    server = TCPServer.new("127.0.0.1", 0)
    @servers = [*@servers, server]
    @accepts = 0
    @lines = Queue.new
    Thread.new do
      loop do
        conn = server.accept
        n = (@accepts += 1)
        Thread.new { serve_concurrently(conn, n) }
      end
    rescue IOError, Errno::EBADF
      nil
    end
    "tcp://127.0.0.1:#{server.addr[1]}"
  end

  def serve_concurrently(conn, number)
    lock = Mutex.new
    say = ->(obj) { lock.synchronize { conn.write("#{JSON.generate(obj)}\n") } }
    conn.each_line do |line|
      @lines << line
      request = JSON.parse(line)
      next unless request.key?("id")

      Thread.new do
        id = request["id"]
        case request["method"]
        when "fake.sleep"
          sleep request.dig("params", "seconds").to_f
          say.call(jsonrpc: "2.0", id:, result: "slept")
        when "fake.stream"
          say.call(jsonrpc: "2.0", method: "call.output", params: { id:, out: "one" })
          sleep 0.2
          say.call(jsonrpc: "2.0", method: "call.output", params: { id:, out: "two" })
          say.call(jsonrpc: "2.0", id:, result: { "exit" => 0 })
        when "fake.drop" then conn.close
        else say.call(jsonrpc: "2.0", id:, result: { "method" => request["method"], "conn" => number })
        end
      rescue IOError
        nil
      end
    end
  rescue IOError
    nil
  end

  def tmpdir = (@tmpdir ||= Dir.mktmpdir("anfs-sdk"))

  def teardown
    @servers&.each(&:close)
    @client&.close
    FileUtils.rm_rf(@tmpdir) if @tmpdir
    super
  end
end
