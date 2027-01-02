# frozen_string_literal: true

# anfs/report's own extension (a test's): a domain method, read in its source's module (class
# Report reopens Anfs::Report), never storage
class Report
  def findings_total = blocking_count.to_i + minor_count.to_i
end
