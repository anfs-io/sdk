# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "anfs/sdk"
require "minitest/autorun"
require "socket"
require "tmpdir"

module SDKTest
  FAKE = File.expand_path("support/fake-anfs-rpc", __dir__)
  ROOT = File.expand_path("../..", __dir__)
  ANFS = Anfs::SDK::Listener.anfs

  # The tests against the installed anfs: none when there is none, or ANFS_SDK_LIVE=0 (CI)
  def skip_unless_live
    skip "ANFS_SDK_LIVE=0" if ENV["ANFS_SDK_LIVE"] == "0"
    skip "no anfs at #{ANFS}" unless File.executable?(ANFS)
  end

  # A client over a pipe to the fake, without the version check (version_test.rb has it)
  def fake_client(**) = Anfs.client(exec: FAKE, version_check: false, **)

  # A listener as core's: each connection one fake `anfs rpc`, the connection its stdin and
  # stdout. Answers the URL; stopped after the test.
  def fake_listener(kind = :tcp, *)
    server = kind == :tcp ? TCPServer.new("127.0.0.1", 0) : UNIXServer.new(File.join(tmpdir, "rpc.sock"))
    url = kind == :tcp ? "tcp://127.0.0.1:#{server.addr[1]}" : "unix://#{server.path}"
    @servers = [*@servers, server]
    Thread.new do
      loop do
        conn = server.accept
        Process.detach(Process.spawn(FAKE, "rpc", *, in: conn, out: conn, err: File::NULL))
        conn.close
      end
    rescue IOError, Errno::EBADF
      nil
    end
    url
  end

  def tmpdir = (@tmpdir ||= Dir.mktmpdir("anfs-sdk"))

  def teardown
    @servers&.each(&:close)
    @client&.close
    FileUtils.rm_rf(@tmpdir) if @tmpdir
    super
  end
end
