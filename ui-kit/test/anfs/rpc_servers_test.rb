# frozen_string_literal: true

require "test_helper"
require "socket"

# Anfs::RPC against either server of the toolkit API's protocol (anfs-k61py): core's `anfs rpc`, a
# process per connection that answers its requests in turn (launchd's io.anfs.rpc, or the pipe on
# the host), and anfsd's resident server, which answers several at once on one connection, each as
# it is ready. The same client, the same answers: the app does not know which it has.
class RPCServersTest < UiTest
  def teardown
    @server&.close
    super
  end

  # A TCP server of the protocol: the token line once per connection, then a JSON-RPC request per
  # line. concurrent: false answers each before reading the next (anfs rpc); true answers each in
  # its own thread (anfsd). fake.sleep waits its seconds first.
  def serve(concurrent:)
    @server = TCPServer.new("127.0.0.1", 0)
    Thread.new do
      loop do
        conn = @server.accept
        Thread.new { answer(conn, concurrent) }
      end
    rescue IOError, Errno::EBADF
      nil
    end
    "tcp://127.0.0.1:#{@server.addr[1]}"
  end

  def answer(conn, concurrent)
    lock = Mutex.new
    conn.each_line do |line|
      request = JSON.parse(line)
      next unless request.key?("id")

      reply = lambda do
        sleep request.dig("params", "seconds").to_f if request["method"] == "fake.sleep"
        result = if request["method"] == "fleet.node.list"
                   [{ "node" => "n1",
                      "os" => "macos" }]
                 else
                   { "method" => request["method"] }
                 end
        lock.synchronize { conn.write("#{JSON.generate(jsonrpc: "2.0", id: request["id"], result:)}\n") }
      end
      concurrent ? Thread.new(&reply) : reply.call
    end
  rescue IOError
    nil
  end

  def rpc(url) = Anfs::RPC.new(client: Anfs::SDK::Client.new(url:, token: "t", version_check: false, timeout: 5))

  [false, true].each do |concurrent|
    name = concurrent ? "anfsd's resident server" : "anfs rpc, a process per connection"

    test "reads a list and a show from #{name}" do
      rpc = rpc(serve(concurrent:))

      assert_equal [{ "node" => "n1", "os" => "macos" }], rpc.list("fleet.node.list").rows.map(&:to_h)
      assert_equal({ "method" => "fleet.show" }, rpc.read("fleet.show").rows)
      assert rpc.socket?
    end
  end

  test "has several reads in flight on anfsd's: together they take the longest one's time" do
    rpc = rpc(serve(concurrent: true))
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Anfs::Concurrent.map([0.3, 0.3, 0.3]) { rpc.read("fake.sleep", { "seconds" => it }) }

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.8
  end

  test "has them answered in turn by anfs rpc: the same answers, only slower" do
    rpc = rpc(serve(concurrent: false))
    answers = Anfs::Concurrent.map([0.1, 0.1]) { rpc.read("fake.sleep", { "seconds" => it }).rows }

    assert_equal [{ "method" => "fake.sleep" }] * 2, answers
  end
end
