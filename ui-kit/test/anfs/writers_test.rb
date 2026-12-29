# frozen_string_literal: true

require "test_helper"

# Who may change things through the tailnet (anfs-0ha10): ANFS_UI_WRITERS, else none; never asked
# of tsm (anfs-zob9x Q8)
class WritersTest < UiTest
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
    assert_equal %w[me@example.com you@example.com], writers.logins
  end

  test "it reads the setting each time: a change is seen at once" do
    env = { "ANFS_UI_WRITERS" => "me@example.com" }
    writers = Anfs::Writers.new(env:)

    refute writers.include?("you@example.com")
    env["ANFS_UI_WRITERS"] = "you@example.com"
    assert writers.include?("you@example.com")
  end
end
