# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# The client's version check (Client, Compatibility): before its first call, once per client,
# against the public fake transport
class VersionTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake
  Compatibility = Anfs::SDK::Compatibility
  LINE = Compatibility.line(Anfs::SDK::SCHEMA_VERSION)
  NEEDS = "anfs-sdk #{Anfs::SDK::VERSION} needs anfs #{LINE}.x".freeze
  MAJOR, MINOR = LINE.split(".").map(&:to_i)

  # A fake whose check is a request: anfs.version.show returns versions (a Hash), recorded in asked
  def asking(versions, results = {}) = Fake.new({ "anfs.version.show" => versions }.merge(results), version: nil)

  def test_the_rule_is_the_same_major_minor_a_pre_release_on_its_base
    assert Compatibility.compatible?("0.51.0", "0.51.0")
    assert Compatibility.compatible?("0.51.0", "0.51.7")
    assert Compatibility.compatible?("0.51.0-dev.1", "0.51.0-dev.4")
    assert Compatibility.compatible?("0.51.0-dev.1", "0.51.0")
    assert Compatibility.compatible?("0.51.0", "v0.51.2")
    refute Compatibility.compatible?("0.51.0", "0.50.0")
    refute Compatibility.compatible?("0.51.0", "0.52.0-dev.1")
    refute Compatibility.compatible?("0.51.0", "1.51.0")
    refute Compatibility.compatible?("0.51.0", nil)
    refute Compatibility.compatible?("0.51.0", "unknown")
  end

  def test_a_compatible_anfs_is_asked_once_before_the_first_call
    fake = asking({ "version" => "#{LINE}.9", "anfs" => "#{LINE}.9" }, "dsm.item.list" => [])
    anfs = Anfs.client(transport: fake)
    anfs.dsm.item.list
    anfs.dsm.item.list

    assert_equal %w[anfs.version.show dsm.item.list dsm.item.list], fake.asked.map(&:method)
    assert_equal "#{LINE}.9", anfs.server_version
  end

  def test_an_incompatible_anfs_raises_before_anything_is_sent_and_on_every_call
    fake = asking({ "version" => "#{MAJOR}.#{MINOR - 1}.0" }, "dsm.item.list" => [])
    anfs = Anfs.client(transport: fake)
    error = assert_raises(Anfs::SDK::Incompatible) { anfs.dsm.item.list }

    assert_equal "#{NEEDS}; this anfs is #{MAJOR}.#{MINOR - 1}.0", error.message
    assert_equal "#{MAJOR}.#{MINOR - 1}.0", error.server_version
    assert_kind_of Anfs::SDK::Error, error
    assert_raises(Anfs::SDK::Incompatible) { anfs.call("dsm.item.list") }
    assert_equal %w[anfs.version.show], fake.asked.map(&:method)
  end

  def test_an_anfs_without_a_version_key_is_read_by_its_release_then_its_own
    old = asking({ "release" => "#{LINE}.0", "anfs" => "0.2.9" })

    assert_equal "#{LINE}.0", Anfs.client(transport: old).server_version
    assert_equal "#{LINE}.1", Anfs.client(transport: asking({ "release" => nil, "anfs" => "#{LINE}.1" })).server_version
  end

  def test_an_anfs_that_says_no_version_or_has_no_anfs_version_is_incompatible
    error = assert_raises(Anfs::SDK::Incompatible) { Anfs.client(transport: asking([])).call("x.y") }

    assert_equal "#{NEEDS}; this anfs does not say its version", error.message
    assert_raises(Anfs::SDK::Incompatible) { Anfs.client(transport: Fake.new({}, version: nil)).call("x.y") }
  end

  def test_an_unreachable_anfs_is_asked_again_on_the_next_call
    reached = false
    fake = Fake.new(version: nil) do |method, _params|
      next Fake.unreachable("down") unless reached

      method == "anfs.version.show" ? { "version" => Anfs::SDK::SCHEMA_VERSION } : "ok"
    end
    anfs = Anfs.client(transport: fake)

    assert_raises(Anfs::SDK::ConnectionError) { anfs.call("x.y") }
    reached = true

    assert_equal "ok", anfs.call("x.y")
    assert_equal %w[anfs.version.show anfs.version.show x.y], fake.asked.map(&:method)
  end

  def test_the_fake_says_the_sdks_version_without_a_request_or_the_one_it_is_given
    fake = Fake.new("x.y" => "ok")

    assert_equal "ok", Anfs.client(transport: fake).call("x.y")
    assert_equal %w[x.y], fake.asked.map(&:method)
    assert_raises(Anfs::SDK::Incompatible) { Anfs.client(transport: Fake.new({}, version: "0.0.1")).call("x.y") }
  end

  def test_version_check_false_or_the_setting_skips_it
    fake = Fake.new({ "x.y" => "ok" }, version: "0.0.1")

    assert_equal "ok", Anfs.client(transport: fake, version_check: false).call("x.y")
    assert_equal "ok", Anfs.client(transport: fake, env: { "ANFS_SDK_VERSION_CHECK" => "0" }).call("x.y")
    refute_predicate Anfs.client(transport: fake, env: { "ANFS_SDK_VERSION_CHECK" => "0" }), :version_check?
    assert_predicate Anfs.client(transport: fake, env: {}), :version_check?
    # the option wins over the setting
    assert_raises(Anfs::SDK::Incompatible) do
      Anfs.client(transport: fake, version_check: true, env: { "ANFS_SDK_VERSION_CHECK" => "0" }).call("x.y")
    end
  end

  def test_a_client_with_another_timeout_keeps_the_check
    fake = asking({ "version" => Anfs::SDK::SCHEMA_VERSION }, "x.y" => "ok")
    anfs = Anfs.client(transport: fake)
    anfs.call("x.y")
    anfs.with(timeout: 5).call("x.y")

    assert_equal %w[anfs.version.show x.y x.y], fake.asked.map(&:method)
  end
end
