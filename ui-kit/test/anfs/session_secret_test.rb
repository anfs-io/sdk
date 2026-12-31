# frozen_string_literal: true

require "test_helper"

# The sessions' secret (anfs-iwhln): made once in the app's state, the app's own file, read again
# at every start
class SessionSecretTest < UiTest
  Secret = Anfs::UIKit::SessionSecret

  def setup
    @dir = Dir.mktmpdir("secret-")
    @path = File.join(@dir, "tools", "anfs-ui", "session.secret")
  end

  def teardown = FileUtils.rm_rf(@dir)

  def mode(path) = File.stat(path).mode & 0o777

  test "is made once, 0600, and read again the same at the next start" do
    first = Secret.load(@path)

    assert_equal Secret::BYTES, first.bytesize
    assert_equal 0o600, mode(@path)
    assert_equal first, Secret.load(@path)
    assert_equal [File.basename(@path)], Dir.children(File.dirname(@path)), "no file of its making is left"
  end

  test "is made 0600 whatever the umask" do
    old = File.umask(0o000)
    Secret.load(@path)
    assert_equal 0o600, mode(@path)
  ensure
    File.umask(old)
  end

  test "two starts at once make one secret between them" do
    secrets = Array.new(8) { Thread.new { Secret.load(@path) } }.map(&:value)

    assert_equal 1, secrets.uniq.size
    assert_equal secrets.first, File.binread(@path)
  end

  test "is in the tools' state home, by the app's name" do
    assert_equal "/s/tools/fleet-ui/session.secret", Secret.default_file("fleet-ui", { "ANFS_STATE_HOME" => "/s" })
    assert_equal "/x/anfs/tools/anfs-ui/session.secret",
                 Secret.default_file("anfs-ui", { "XDG_STATE_HOME" => "/x" })
    assert_equal File.join(Dir.home, ".local/state/anfs/tools/anfs-ui/session.secret"),
                 Secret.default_file("anfs-ui", {})
  end

  test "replaces one others could read, or of the wrong size, with a new one of its own" do
    first = Secret.load(@path)
    File.chmod(0o644, @path)
    second = nil
    _out, err = capture_io { second = Secret.load(@path) }

    refute_equal first, second
    assert_equal 0o600, mode(@path)
    assert_includes err, "others could read it"
    refute_includes err, first, "never its bytes"

    File.binwrite(@path, "short")
    capture_io { assert_equal Secret::BYTES, Secret.load(@path).bytesize }
  end

  test "refuses a link, or what is not a file" do
    target = File.join(@dir, "elsewhere")
    File.binwrite(target, "x" * Secret::BYTES)
    File.chmod(0o600, target)
    FileUtils.mkdir_p(File.dirname(@path))
    File.symlink(target, @path)

    error = assert_raises(Secret::Error) { Secret.load(@path) }
    assert_includes error.message, "symbolic link"

    File.unlink(@path)
    Dir.mkdir(@path)
    assert_raises(Secret::Error) { Secret.load(@path) }
  end
end
