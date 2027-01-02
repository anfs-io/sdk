# frozen_string_literal: true

require_relative "test_helper"

# A request built without sending it (Client#request, Anfs::SDK.request), and sent by Client#call
class RequestTest < Minitest::Test
  include SDKTest

  def test_a_typed_call_in_the_block_is_the_request_it_would_send_and_nothing_is_sent
    client = Anfs.client(exec: "/nonexistent/anfs")

    args = { id: "anfs-x", assignment: ["state=done"], store: "anfs-dev/docs" }
    request = client.request { it.dsm.item.update(**args, yes: nil) }

    assert_equal Anfs::SDK::Request.of("dsm.item.update", **args), request
    assert_equal({ "id" => "anfs-x", "assignment" => ["state=done"], "store" => "anfs-dev/docs" }, request.params)
    assert_equal(request, Anfs::SDK.request { it.dsm.item.update(**args) })
  end

  def test_a_group_and_a_streaming_method_build_too
    assert_equal(Anfs::SDK::Request.of("pmm.image.list"), Anfs::SDK.request { it.pmm.image.list })
    assert_equal(Anfs::SDK::Request.of("ppm.package.install", package_spec: "stack/ruby"),
                 Anfs::SDK.request { it.ppm.package.install(package_spec: "stack/ruby") { nil } })
  end

  def test_the_methods_keywords_are_checked_as_when_sending
    assert_raises(ArgumentError) { Anfs::SDK.request { it.dsm.item.update(id: "anfs-x") } }
    assert_raises(ArgumentError) do
      Anfs::SDK.request { it.dsm.item.update(id: "anfs-x", assignment: ["state=done"], nope: 1) }
    end
  end

  def test_a_block_that_makes_none_is_nil_and_neither_is_refused
    assert_nil(Anfs::SDK.request { nil })
    assert_nil(Anfs::SDK.request { Anfs::SDK::Request.of("not.made") })
    assert_raises(ArgumentError) { Anfs::SDK.request }
  end

  def test_one_by_name_with_its_nil_params_left_out
    assert_equal Anfs::SDK::Request.new(method: "mine.thing.show", params: { "id" => "x" }),
                 Anfs::SDK.request("mine.thing.show", id: "x", store: nil)
  end

  def test_its_words
    request = Anfs::SDK::Request.of("dsm.item.list", store: "anfs-dev/docs", state: %w[draft ready])

    assert_equal ["dsm.item.list", "store=anfs-dev/docs", "state=draft,ready"], request.words
    assert_equal "dsm.item.list store=anfs-dev/docs state=draft,ready", request.to_s
  end

  def test_call_sends_a_request
    @client = fake_client
    request = @client.request { it.dsm.item.list(state: "draft") }

    expected = { "method" => "dsm.item.list", "params" => { "state" => "draft" }, "grant" => "read" }

    assert_equal expected, @client.call(request)
  end
end
