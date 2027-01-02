# frozen_string_literal: true

# A plugin of the toolkit's tests: a second claim of a schema's page another plugin holds
Anfs::Plugin.define("claims-again", label: "Claims again") do
  record_view("anfs/report") { |record, _context| "mine #{record}" }
end
