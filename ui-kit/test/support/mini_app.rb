# frozen_string_literal: true

# The smallest app on the toolkit, the shape every app on it has (anfs's ui, the fleet's): the Roda
# plugin, a layout on Views::Shell, the toolkit's routes, the plugins' under the app's top
class MiniLayout < Views::Shell
  private

  def places = [Views::Shell::Place.new(key: :home, label: "Home", href: "/admin", icon: :home)]
end

class MiniApp < Roda
  plugin :anfs_ui_kit, hosts: %w[localhost example.org]

  opts[:store] = Anfs::Store.new
  opts[:hub] = Anfs::Hub.new
  opts[:jobs] = FakeJobs.new
  opts[:plugins] = Anfs::Plugins.new([File.expand_path("../fixtures/plugins/greet", __dir__)], rpc: FakeTools.new)
  opts[:plugins].mount(self)

  route do |r|
    check_host_authorization!
    kit_routes(r)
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
