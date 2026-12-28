# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The collections (anfs-0ha10): what `anfs ui` tells the app (its environment), the menu's sections
# in their order, a plugin's and a tool's collection, and a dashboard's figures from its reads
class CollectionsTest < UiTest
  Result = Anfs::Result

  # The toolkit API's reads by method and params: a Result each, and what was asked
  class Reads
    attr_reader :asked

    def initialize(answers) = (@answers = answers) && (@asked = [])

    def cached(method, params = {})
      @asked << [method, params]
      @answers.fetch([method, params]) { @answers.fetch(method) }
    end
  end

  def ok(rows) = Result.new(rows:, error: nil, exit_code: 0)

  def env(dir)
    { "_ANFS_UI_COLLECTIONS" => JSON.generate(
      [{ collection: "agents", label: "Agents", door: "anfs/agents", layers: %w[agents], order: 10, icon: "work",
         dashboard: [{ label: "Spaces", read: "wsm.space.list" }] },
       { collection: "core", label: "Core", door: "anfs/core", layers: %w[core common], order: 90, icon: "",
         dashboard: "[{\"label\":\"Packages\",\"read\":\"ppm.package.list\"}]" },
       { collection: "Bad Key", label: "x" }]
    ),
      "_ANFS_UI_PLUGIN_ROWS" => JSON.generate([{ package: "anfs/dsm", collection: "agents", dir: }]),
      "_ANFS_UI_MEMBERS" => JSON.generate({ "anfs/wsm" => "agents", "anfs/pcm" => "core", "anfs/core" => "core",
                                           "anfs/fleet" => "fleet" }) }
  end

  test "from the app's environment: the collections in their order, a bad key left out, their tiles" do
    Dir.mktmpdir do |dir|
      cols = Anfs::Collections.from_env(env(dir))

      assert_equal %w[agents core], cols.keys
      assert_equal "Agents", cols["agents"].label
      assert_equal :work, cols["agents"].icon
      assert_nil cols["core"].icon
      assert_equal %w[Packages], cols["core"].tiles.map(&:label), "a dashboard as a JSON string too"
      assert_equal "/admin/collections/agents", cols["agents"].path
    end
  end

  test "none told (the container, a test): empty" do
    assert_empty Anfs::Collections.from_env({})
    assert_empty Anfs::Collections.from_env("_ANFS_UI_COLLECTIONS" => "not json")
  end

  test "a plugin's collection by its directory, links followed; a tool's by its package; core what is in none" do
    Dir.mktmpdir do |dir|
      File.symlink(dir, "#{dir}-link")
      cols = Anfs::Collections.from_env(env(dir))

      assert_equal "agents", cols.of_dir("#{dir}-link")
      assert_nil cols.of_dir("/nowhere")
      assert_equal "agents", cols.of_tool("wsm")
      assert_equal "core", cols.of_tool("anfs")
      assert_equal "core", cols.of_tool("pcm")
      assert_nil cols.of_tool("fleet"), "its collection not installed"
      assert_equal "core", cols.fallback
    ensure
      FileUtils.rm_f("#{dir}-link")
    end
  end

  def collection(*tiles)
    Anfs::Collections::Collection.from({ "collection" => "core", "label" => "Core", "dashboard" => tiles })
  end

  test "a dashboard counts what its reads answer: where, except, of, a tone when not zero" do
    rows = [{ "status" => "installed" }, { "status" => "outdated" }, { "status" => nil }]
    sources = ok([{ "status" => "clean" }, { "status" => "dirty" }])
    reads = Reads.new("ppm.package.list" => ok(rows), "anfs.source.list" => sources)
    figures = Anfs::Dashboard.new(collection: collection(
      { "label" => "Packages", "read" => "ppm.package.list", "where" => { "status" => %w[installed outdated] },
        "href" => "/packages" },
      { "label" => "Updates", "read" => "ppm.package.list", "where" => { "status" => ["outdated"] }, "tone" => "warn" },
      { "label" => "Not clean", "read" => "anfs.source.list", "except" => { "status" => ["clean"] }, "of" => true }
    ), rpc: reads).figures

    assert_equal [2, 1, 1], figures.map(&:value)
    assert_equal %i[good warn good], figures.map(&:tone)
    assert_equal "/admin/packages", figures[0].href
    assert_equal "of 2", figures[2].note
  end

  test "a field, a row, a read's own answer, and a failure each say what they are" do
    reads = Reads.new(
      "anfs.version.show" => ok({ "version" => "0.52.0" }),
      ["anfs.bus.status", { "service" => "nats" }] => ok([{ "service" => "nats", "status" => "ok", "detail" => "v2" }]),
      ["anfs.bus.status", {}] => Result.new(rows: nil, error: "exit 1", exit_code: 1),
      "fleet.node.list" => Result.new(rows: nil, error: "next: fleet join", exit_code: 1),
      "tsm.list" => Result.new(rows: nil, error: "no method tsm.list", exit_code: nil, code: -32_601)
    )
    figures = Anfs::Dashboard.new(collection: collection(
      { "label" => "Version", "read" => "anfs.version.show", "field" => "version" },
      { "label" => "Hub", "read" => "anfs.bus.status", "params" => { "service" => "nats" },
        "row" => { "service" => "nats" } },
      { "label" => "The bus", "read" => "anfs.bus.status", "status" => true },
      { "label" => "Nodes", "read" => "fleet.node.list" },
      { "label" => "Tailnet", "read" => "tsm.list" }
    ), rpc: reads).figures

    assert_equal ["0.52.0", "ok", "Not OK", "–", "Not installed"], figures.map(&:value)
    assert_equal %i[good good warn warn mute], figures.map(&:tone)
    assert_equal "v2", figures[1].note
    assert_equal "next: fleet join", figures[3].note
  end

  test "counts: what waits in the collection's plugins, a figure per counted nav" do
    nav = Data.define(:label, :path, :count)
    plugin = Struct.new(:label, :navs) do
      def count(nav) = nav.count.call
    end
    plugins = [plugin.new("Docs", [nav.new("Waiting on you", "/items", -> { 3 }), nav.new("Items", "/i", nil)])]
    figures = Anfs::Dashboard.new(collection: collection({ "label" => "Items", "counts" => true }), rpc: Reads.new({}),
                                  plugins:).figures

    said = figures.map { [it.label, it.value, it.tone, it.href] }

    assert_equal [["Waiting on you", 3, :warn, "/admin/items"]], said
  end
end

# A collection's page (Views::CollectionPage): its head, its tiles, what is in it
class CollectionPageTest < UiTest
  def collection = Anfs::Collections::Collection.from({ "collection" => "core", "label" => "Core" })

  test "the page: its head, a tile per figure (a link when it has a page), what is in it" do
    figure = Anfs::Dashboard::Figure
    html = Views::CollectionPage.new(
      collection: collection,
      figures: [figure.new(label: "Updates", value: 2, note: "anfs upgrade", tone: :warn, href: "/admin/packages"),
                figure.new(label: "The bus", value: "OK", note: nil, tone: :good, href: nil)],
      entries: [Views::Rail::Entry.new(label: "Packages", href: "/admin/packages", icon: :packages)]
    ).call

    assert_has html, "<h1", ">Core</h1>", 'data-tiles="2"', 'href="/admin/packages"', "text-warning", ">anfs upgrade<",
               'data-tile="the-bus"', "In Core", ">Packages<"
  end

  test "the page of a collection that declares no tiles says where they are declared" do
    html = Views::CollectionPage.new(collection: collection, figures: []).call

    assert_has html, "declares no tiles"
  end
end
