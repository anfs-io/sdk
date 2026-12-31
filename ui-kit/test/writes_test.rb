# frozen_string_literal: true

require "test_helper"
require_relative "support/mini_app"

# A page's writes across a restart of its app (anfs-iwhln), and what a refused or failed write
# answers, for the page to say where the person acted (public/write_errors.js)
class WritesTest < UiTest
  include Rack::Test::Methods

  def app = MiniApp.app
  def setup = header("Host", "localhost")

  # The app started again: a new process's class, as `anfs ui restart` makes it, reading the
  # same secret file
  def restarted
    Class.new(Roda) do
      plugin :anfs_ui_kit, hosts: %w[localhost]
      include MiniWrites

      route { |r| mini_writes(r) }
    end.app
  end

  # A write to app as the page sends it: same origin, the session's cookie, the page's token
  def write_to(app, cookie, token, path: "/write")
    Rack::MockRequest.new(app).post(path, "HTTP_HOST" => "localhost", "REMOTE_ADDR" => "127.0.0.1",
                                          "HTTP_ORIGIN" => "http://localhost", "HTTP_COOKIE" => cookie,
                                          "HTTP_X_CSRF_TOKEN" => token)
  end

  def page
    get "/form"
    assert last_response.ok?
    [last_response.headers["set-cookie"].to_s[/\Aanfs_ui\.session=[^;]+/], last_response.body]
  end

  test "a page open across a restart still writes: its session and token check in the new process" do
    cookie, token = page

    answer = write_to(restarted, cookie, token)
    assert_equal 200, answer.status, answer.body
    assert_equal "written", answer.body
  end

  test "a page from before the secret was made again is out of date: it says so, with Reload" do
    cookie, token = page
    file = Anfs::UIKit.config.session_secret_file
    saved = File.binread(file)
    File.unlink(file)
    begin
      answer = write_to(restarted, cookie, token)
    ensure
      File.binwrite(file, saved)
      File.chmod(0o600, file)
    end

    assert_equal 403, answer.status
    assert_equal Anfs::UIKit::STALE_PAGE, answer.body
    assert_equal "1", answer.headers["anfs-reload"]
    assert_includes answer.headers["content-type"], "text/plain"
  end

  test "a refusal says why, in plain text or as JSON to a request that asks for it" do
    cookie, token = page
    answer = write_to(app, cookie, token, path: "/refused")
    assert_equal 422, answer.status
    assert_equal Anfs::UIKit::REFUSALS[422], answer.body
    assert_nil answer.headers["anfs-reload"]

    post "/write", {}, "HTTP_ORIGIN" => "http://localhost", "REMOTE_ADDR" => "192.168.1.20",
                       "HTTP_ACCEPT" => "application/json"
    assert_equal 403, last_response.status
    assert_equal({ "error" => Anfs::UIKit::REFUSALS[403] }, JSON.parse(last_response.body))
  end

  test "a write that raised says what broke in a line, not a page in place of the person's" do
    cookie, token = page
    MiniApp.opts[:render_errors] = true
    answer = nil
    capture_io { answer = write_to(app, cookie, token, path: "/broken") }

    assert_equal 500, answer.status
    assert_includes answer.headers["content-type"], "text/plain"
    assert_equal "Something went wrong in kit-test: the disk is full. Try again; its log says more.", answer.body
  ensure
    MiniApp.opts.delete(:render_errors)
  end
end
