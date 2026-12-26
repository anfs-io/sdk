# frozen_string_literal: true

require "test_helper"

# Views::Failure: what broke and what to run, natively and in a container
class FailureTest < UiTest
  def page(error) = Views::Failure.new(error:).call

  def with_config(**settings)
    saved = Anfs::UIKit.config
    Anfs::UIKit.configure(**settings)
    yield
  ensure
    Anfs::UIKit.instance_variable_set(:@config, saved)
  end

  def native(&) = with_config(native: true, restart_says: "anfs ui restart", &)

  test "a native app: a missing gem is its restart, which checks the bundle" do
    native do
      body = page(LoadError.new("cannot load such file -- kramdown"))
      assert_has body, "A gem is missing from the ui&#39;s bundle", "<code>anfs ui restart</code>"
      refute_has body, "pcm"
    end
  end

  test "a native app: code it cannot reload is its restart" do
    native do
      body = page(RuntimeError.new("boom"))
      assert_has body, "Restart the ui:", "<code>anfs ui restart</code>"
      refute_has body, "pcm"
    end
  end

  test "a container: a missing gem is its image built again, then up" do
    assert_has page(LoadError.new("x")), "Rebuild it and start again:",
               "<code>pcm build kit &amp;&amp; pcm up kit</code>"
  end
end
