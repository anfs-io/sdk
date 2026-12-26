# frozen_string_literal: true

require "test_helper"

# Views::StaleBanner while its Restart runs: what the page waits for, and what it says it is late
class StaleBannerTest < UiTest
  RUNNING = Anfs::Restart::State.new(status: "running", error: nil, ended: nil)

  def banner = Views::StaleBanner.new(message: nil, restart: RUNNING, boot: "b1").call

  def with_config(**settings)
    saved = Anfs::UIKit.config
    Anfs::UIKit.configure(**settings)
    yield
  ensure
    Anfs::UIKit.instance_variable_set(:@config, saved)
  end

  test "a native app: a minute, then its own restart and log" do
    with_config(native: true, restart_says: "anfs ui restart", logs_says: "anfs ui logs") do
      assert_has banner, 'data-restart-wait-value="60"',
                 'data-restart-late-value="kit-test has not come back: run anfs ui restart in a terminal ' \
                 '(anfs ui logs says why)"'
      refute_has banner, "pcm"
    end
  end

  test "a container: three minutes, then its down and up and pcm's log" do
    assert_has banner, 'data-restart-wait-value="180"',
               "run pcm down kit && pcm up kit in a terminal (pcm logs kit says why)"
  end
end
