# frozen_string_literal: true

require "test_helper"

# A plugin's kinds (kind ...): registered as it loads, its own; a name an app or a kind holds is refused
class PluginKindsTest < UiTest
  GREET = File.expand_path("../fixtures/plugins/greet", __dir__)

  # The register is the process's: another test's app may hold greet's kind; put it back after
  def setup
    @held = [Anfs::KINDS["greetings"], Anfs::KINDS.owner("greetings")]
    Anfs::KINDS.unregister("greetings")
  end

  def teardown
    Anfs::KINDS.unregister("greetings")
    kind, owner = @held
    Anfs::KINDS.register(kind, owner:) if kind
  end

  test "registers the plugin's kinds as it loads, the plugin their owner" do
    plugins = Anfs::Plugins.new([GREET], rpc: FakeTools.new)

    assert_empty plugins.failures
    assert_equal "greet", Anfs::KINDS.owner("greetings")
    assert_equal "/admin/greetings", Anfs::KINDS.fetch("greetings").path
  end

  test "fails a plugin whose name the app keeps, and keeps its kinds out" do
    plugins = Anfs::Plugins.new([GREET], reserved: %w[greet], rpc: FakeTools.new)

    assert_equal [GREET], plugins.failures.map(&:dir)
    refute Anfs::KINDS.key?("greetings")
  end

  test "fails a second plugin that declares a kind the first holds" do
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(GREET, other = File.join(dir, "other"))
      File.write(File.join(other, "plugin.rb"), File.read(File.join(other, "plugin.rb")).sub('"greet"', '"other"'))
      plugins = Anfs::Plugins.new([GREET, other], rpc: FakeTools.new)

      assert_equal [other], plugins.failures.map(&:dir)
      assert_equal "greet", Anfs::KINDS.owner("greetings")
    end
  end
end
