# frozen_string_literal: true

require "test_helper"

# Who may change things through the tailnet (anfs-0ha10): tsm's policy's writers when tsm has one,
# else ANFS_UI_WRITERS, else none
class WritersTest < UiTest
  Result = Anfs::Result

  # tsm policy show through the toolkit API: its answer, and how often it was asked
  class Policy
    attr_reader :asked

    def initialize(result) = (@result = result) && (@asked = 0)

    def read(method)
      @asked += 1
      raise "unexpected #{method}" unless method == Anfs::Writers::POLICY

      @result
    end
  end

  test "none by default: no tailnet login may change anything" do
    writers = Anfs::Writers.new(env: {})

    refute writers.include?("me@example.com")
    refute writers.include?("")
  end

  test "the setting's logins, comma-separated, case aside" do
    writers = Anfs::Writers.new(env: { "ANFS_UI_WRITERS" => " Me@Example.com ,you@example.com" })

    assert writers.include?("me@example.com")
    assert writers.include?("YOU@example.com")
    refute writers.include?("them@example.com")
  end

  test "tsm's policy's writers over the setting, read at most every TTL seconds" do
    now = 0
    rpc = Policy.new(Result.new(rows: { "writers" => ["boss@example.com"] }, error: nil, exit_code: 0))
    writers = Anfs::Writers.new(rpc:, env: { "ANFS_UI_WRITERS" => "me@example.com" }, clock: -> { now })

    assert writers.include?("boss@example.com")
    refute writers.include?("me@example.com")
    now = Anfs::Writers::TTL - 1
    writers.include?("boss@example.com")
    assert_equal 1, rpc.asked
    now = Anfs::Writers::TTL
    writers.include?("boss@example.com")
    assert_equal 2, rpc.asked
  end

  test "the setting when tsm has no policy to read (no method, no tsm)" do
    rpc = Policy.new(Result.new(rows: nil, error: "no method tsm.policy.show", exit_code: nil, code: -32_601))
    writers = Anfs::Writers.new(rpc:, env: { "ANFS_UI_WRITERS" => "me@example.com" })

    assert writers.include?("me@example.com")
  end
end
