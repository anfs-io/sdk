# frozen_string_literal: true

require "test_helper"

# A plugin's pages for a schema's records (record_view, record_list; beret T048): a claim shown
# only where the store has the schema, the most specific schema's first; one claim per schema
class PluginRecordViewsTest < UiTest
  CLAIMS = File.expand_path("../fixtures/plugins/claims", __dir__)
  AGAIN = File.expand_path("../fixtures/plugins/claims-again", __dir__)

  def plugins = (@plugins ||= Anfs::Plugins.new([CLAIMS], rpc: FakeTools.new))

  test "gives a record's page the plugin's claim where the store has the schema" do
    claim = plugins.record_view(%w[anfs/report anfs/document], schemas: %w[anfs/item anfs/document anfs/report])

    assert_equal ["anfs/report", :view, "claims"], [claim.schema, claim.page, claim.plugin]
    assert_equal "report r1", claim.render("r1", {})
  end

  test "gives none where the store has not the schema: the generic page, or the type's claim" do
    assert_nil plugins.record_list(%w[anfs/report anfs/document], schemas: %w[anfs/item anfs/document])
    claim = plugins.record_view(%w[anfs/report anfs/document], schemas: %w[anfs/item anfs/document])
    assert_equal "anfs/document", claim.schema, "the type's claim, the kind's schema not the store's"
    assert_nil plugins.record_view(%w[anfs/unit], schemas: %w[anfs/unit])
  end

  test "keeps a list's claim apart from a view's, with its label" do
    claim = plugins.record_list(%w[anfs/report], schemas: %w[anfs/report])

    assert_equal [:list, "Reports", "reports 2"], [claim.page, claim.label, claim.render(%w[a b], {})]
    assert_equal 3, plugins.record_claims.size
  end

  test "refuses a second plugin claiming a schema's page another holds, and a claim that is not an address" do
    both = Anfs::Plugins.new([CLAIMS, AGAIN], rpc: FakeTools.new)

    assert_equal [AGAIN], both.failures.map(&:dir)
    assert_match(%r{record_view anfs/report: claims's already}, both.failures.first.error)
    plugin = Anfs::Plugin.new("x", label: "X", dir: CLAIMS, rpc: FakeTools.new)
    error = assert_raises(Anfs::Plugin::Error) { plugin.record_view("report") { nil } }
    assert_match(/a schema's address/, error.message)
    plugin.record_list("anfs/adr") { nil }
    assert_raises(Anfs::Plugin::Error) { plugin.record_list("anfs/adr") { nil } }
  end
end
