# frozen_string_literal: true

# A plugin of the toolkit's tests: its own pages for a schema's records (record_view, record_list)
Anfs::Plugin.define("claims", label: "Claims") do
  record_view("anfs/report") { |record, _context| "report #{record}" }
  record_list("anfs/report", label: "Reports") { |records, _context| "reports #{records.size}" }
  record_view("anfs/document") { |record, _context| "document #{record}" }
end
