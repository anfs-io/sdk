# frozen_string_literal: true

require "test_helper"
require_relative "support/mini_app"

# The toolkit's Roda plugin in the smallest app on it: the guards, the static files, a plugin's
# pages under the top, Telemetry, the error pages
class RodaPluginTest < UiTest
  include Rack::Test::Methods

  def app = MiniApp.app
  def setup = header("Host", "localhost")

  test "renders a page in the app's layout on the Shell, its title with the brand" do
    get "/admin"

    assert last_response.ok?, last_response.status.to_s
    assert_has last_response.body, "<title>Home · kit</title>", '<main id="main"'
    assert_has last_response.headers["content-security-policy"], "default-src 'self'", "frame-ancestors 'none'"
    refute_has last_response.body, "md:pl-14" # no rail: the app gave none
  end

  test "serves a plugin's page under the top, its kind registered" do
    get "/admin/greet"

    assert_equal "hello from greet", last_response.body
    assert_equal %w[greetings], MiniApp.opts[:plugins]["greet"].kinds.map(&:key)
  end

  test "serves the app's static files over the toolkit's, and both" do
    get "/app.css"
    assert_equal "/* the app's own */\n", last_response.body
    get "/app.js"
    assert last_response.ok?
  end

  # anfs-k8nhl: the installed app's worker at the root (its scope the whole app), the offline page
  # and what it needs; the app's own offline page over the toolkit's
  test "serves the service worker and the offline page, revalidated on every use" do
    %w[/sw.js /offline.html /offline.css /offline.js /pwa.js].each do |path|
      get path
      assert last_response.ok?, "#{path}: #{last_response.status}"
      assert_equal "no-cache", last_response.headers["cache-control"], path
    end
    get "/sw.js"
    assert_includes last_response.headers["content-type"], "javascript"
    assert_has last_response.body, 'self.addEventListener("push"'
  end

  test "refuses a host it does not serve" do
    header("Host", "evil.example")
    get "/admin"

    assert_equal 403, last_response.status
  end

  test "has Telemetry under the top, saying the service it is" do
    get "/admin/telemetry"

    assert last_response.ok?, last_response.status.to_s
    assert_has last_response.body, "Telemetry · kit", "kit"
  end

  test "answers a page that is not there with the not-found page" do
    get "/admin/nothing-here"

    assert_equal 404, last_response.status
  end

  test "lets this computer's browser change things, and no other address" do
    get "/may-act"
    assert_equal "true", last_response.body

    get "/may-act", {}, "REMOTE_ADDR" => "192.168.1.20"
    assert_equal "false", last_response.body
  end

  test "lets a tailnet login change things through the serve only when it is a writer (anfs-0ha10)" do
    get "/may-act", {}, "HTTP_TAILSCALE_USER_LOGIN" => "me@example.com"
    assert_equal "true", last_response.body
    get "/may-act", {}, "HTTP_TAILSCALE_USER_LOGIN" => "partner@example.com"
    assert_equal "true", last_response.body, "a login is compared case aside"

    get "/may-act", {}, "HTTP_TAILSCALE_USER_LOGIN" => "someone@example.com"
    assert_equal "false", last_response.body, "a login not listed may look, never change"

    get "/may-act", {}, "HTTP_TAILSCALE_USER_LOGIN" => "me@example.com", "REMOTE_ADDR" => "192.168.1.20"
    assert_equal "false", last_response.body, "the header from anywhere but the serve here is not the serve's"
  end
end
