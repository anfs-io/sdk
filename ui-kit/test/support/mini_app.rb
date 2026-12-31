# frozen_string_literal: true

# The smallest app on the toolkit, the shape every app on it has (anfs's ui, the fleet's): the Roda
# plugin, a layout on Views::Shell, the toolkit's routes, the plugins' under the app's top
class MiniLayout < Views::Shell
  private

  def places = [Views::Shell::Place.new(key: :home, label: "Home", href: "/admin", icon: :home)]
end

# A write the guards keep (the session's CSRF token, the page's), and the page that gives the token:
# what every app's forms and dialogs are (a restart keeps them working: SessionSecret)
module MiniWrites
  def mini_writes(route)
    route.get("form") { csrf_token }
    route.post("write") do
      refuse(403) unless may_act? && same_origin?
      check_csrf!
      "written"
    end
    route.post("refused") { refuse(422) }
    route.post("broken") { raise "the disk is full\nand more" }
  end
end

class MiniApp < Roda
  plugin :anfs_ui_kit, hosts: %w[localhost example.org]
  include MiniWrites

  opts[:store] = Anfs::Store.new
  opts[:hub] = Anfs::Hub.new
  opts[:jobs] = FakeJobs.new
  opts[:plugins] = Anfs::Plugins.new([File.expand_path("../fixtures/plugins/greet", __dir__)], rpc: FakeTools.new)
  opts[:plugins].mount(self)
  # the tailnet's writers: a setting's
  opts[:writers] = Anfs::Writers.new(env: { "ANFS_UI_WRITERS" => "me@example.com, Partner@Example.com" })

  route do |r|
    check_host_authorization!
    kit_routes(r)
    # whether this request may change things (the guard), for its tests
    r.get("may-act") { may_act?.to_s }
    mini_writes(r)
    r.on "admin" do
      r.is { layout("Home", "home", Views::Markdown.new("# Home")) }
      r.on(String) { |name| (found = plugins.at(name)) && plugin_route(r, *found) }
    end
  end

  def layout(title, show, content, updates: true)
    MiniLayout.new(title:, show:, nonce: page_nonce, content:, nav: Views::PluginNav.new(plugins:, path: request.path),
                   updates:)
  end

  def watch(_show, _params) = nil
end
