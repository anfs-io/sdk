# frozen_string_literal: true

# A plugin of the toolkit's tests: a page and a kind of its own
Anfs::Plugin.define("greet", label: "Greet") do
  nav "Greetings", "/", icon: :system
  kind key: "greetings", label: "Greetings", tool: "greet", args: %w[list], id: "greeting",
       columns: { "Greeting" => "greeting" }, statuses: { good: { "said" => "Said." } }

  routes { |r| r.is { "hello from greet" } }
end
