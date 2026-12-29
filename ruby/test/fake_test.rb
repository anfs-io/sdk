# frozen_string_literal: true

require_relative "test_helper"
require "anfs/sdk/fake"

# A client given a transport (Client.new(transport:)), and Transport::Fake, the public fake
class FakeTest < Minitest::Test
  Fake = Anfs::SDK::Transport::Fake

  def client(results = {}, &) = Anfs.client(transport: Fake.new(results, &))

  def test_a_client_uses_the_transport_it_is_given
    fake = Fake.new("wim.item.list" => [{ "id" => "anfs-x" }])
    anfs = Anfs.client(transport: fake, env: { "ANFS_RPC_URL" => "tcp://127.0.0.1:1" })

    assert_equal %w[anfs-x], anfs.wim.item.list.map(&:id)
    assert_same fake, anfs.transport
    assert_equal "fake:", anfs.url
    assert_same fake, anfs.with(timeout: 5).transport
  end

  def test_a_transport_must_have_the_interface
    error = assert_raises(ArgumentError) { Anfs.client(transport: Object.new) }

    assert_match(/has request, url, close; Object has no request, url, close/, error.message)
  end

  def test_results_by_method_and_params_a_method_alone_with_none
    anfs = client(["psm.skill.show", { "skill" => "stack/hi" }] => { "skill" => "stack/hi" }, "pmm.machine.list" => [])

    assert_equal "stack/hi", anfs.psm.skill.show(skill: "stack/hi").skill
    assert_empty anfs.pmm.machine.list
    error = assert_raises(Anfs::SDK::MethodNotFound) { anfs.psm.skill.show(skill: "stack/other") }
    assert_equal 'the fake has no result for psm.skill.show {"skill":"stack/other"}', error.message
  end

  def test_call_raw_gives_the_json_as_it_is_never_typed
    rows = [{ "id" => "anfs-x", "state" => "ready", "blocked" => false }]
    anfs = client("dsm.record.list" => rows, "a.failed" => Fake.failed("no", exit: 1))

    assert_equal rows, anfs.call_raw("dsm.record.list")
    assert_kind_of Anfs::SDK::Result::Instance, anfs.call("dsm.record.list").first, "call types it"
    assert_raises(Anfs::SDK::CallFailed) { anfs.call_raw("a.failed") }
  end

  def test_a_block_gets_the_method_the_wire_params_and_whether_it_is_streaming
    seen = []
    anfs = client { |method, params, streaming| seen << [method, params, streaming] and nil }

    anfs.call("x.y", key: :value, n: 1)
    anfs.call("x.z") { nil }

    assert_equal [["x.y", { "key" => "value", "n" => 1 }, false], ["x.z", {}, true]], seen
  end

  def test_records_what_it_was_asked
    fake = Fake.new { "ok" }
    anfs = Anfs.client(transport: fake)
    anfs.wim.item.list(state: "draft")
    anfs.ppm.package.install(package_spec: "stack/ruby") { nil }

    assert_equal [Fake::Asked.new(method: "wim.item.list", params: { "state" => "draft" }, streaming: false),
                  Fake::Asked.new(method: "ppm.package.install", params: { "package_spec" => "stack/ruby" }, streaming: true)],
                 fake.asked
    assert_equal Anfs::SDK::Request.of("wim.item.list", state: "draft"), fake.asked.first.request
  end

  def test_errors_by_code_a_failed_run_and_unreachable
    anfs = client("a.refused" => Fake.error("refused: a write", code: -32_002),
                  "a.sudo" => Fake.failed("sudo", exit: 77, command: %w[pmm up -y alpha]),
                  "a.down" => Fake.unreachable("the toolkit API at tcp://127.0.0.1:1: Connection refused"))

    assert_equal(-32_002, assert_raises(Anfs::SDK::Refused) { anfs.call("a.refused") }.code)
    sudo = assert_raises(Anfs::SDK::NeedsTerminal) { anfs.call("a.sudo") }
    assert_equal [77, %w[pmm up -y alpha], true], [sudo.exit_code, sudo.command, sudo.needs_terminal?]
    assert_raises(Anfs::SDK::ConnectionError) { anfs.call("a.down") }
  end

  def test_a_streaming_call_yields_its_lines_then_exit_0_or_its_error
    anfs = client("a.ok" => %w[one two],
                  "a.item" => Fake.streaming([{ "item" => "stack/ruby", "status" => "installed" }]),
                  "a.bad" => Fake.streaming(["booting"], error: Fake.failed("pmm: alpha: no image", exit: 2)))
    lines = []

    assert_equal({ "exit" => 0 }, anfs.call("a.ok") { lines << it.line })
    anfs.call("a.item") { lines << it.line }
    error = assert_raises(Anfs::SDK::CallFailed) { anfs.call("a.bad") { lines << it.line } }

    assert_equal ["one", "two", "  stack/ruby  installed", "booting"], lines
    assert_equal [2, "pmm: alpha: no image"], [error.exit_code, error.message]
  end
end
