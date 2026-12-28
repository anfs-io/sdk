# frozen_string_literal: true

require_relative "test_helper"

# Against the installed anfs, under the read grant only, read-only methods; skipped when there is
# no anfs (CI) or ANFS_SDK_LIVE=0
class LiveTest < Minitest::Test
  include SDKTest

  def setup
    skip_unless_live
    @client = Anfs.client(exec: true, grant: "read")
  end

  def test_anfs_version
    versions = @client.anfs.version.show

    assert_equal Anfs::SDK::SCHEMA_VERSION, versions.release
    assert_kind_of Hash, versions.tools
  end

  def test_the_installed_anfs_passes_the_version_check
    assert Anfs::SDK::Compatibility.compatible?(Anfs::SDK::SCHEMA_VERSION, @client.server_version)
  end

  def test_a_list_as_rows
    rows = @client.ppm.package.list(package: "anfs/anfs")

    assert_equal(["anfs/anfs"], rows.map(&:package))
  end

  def test_a_docs_stores_items
    skip "no docs store at #{docs}" unless File.directory?(docs)

    rows = @client.wim.item.list(dir: docs, columns: %w[id state])

    refute_empty rows
    assert(rows.all?(Anfs::SDK::Tools::Wim::Item::ListResult))
    assert(rows.all?(&:id), "the columns asked for are the fields given; the others are nil")
    assert(rows.all? { it.title.nil? })
  end

  def test_a_write_is_refused_under_the_read_grant
    # a dry run, so nothing would change even if the grant were wrong
    error = assert_raises(Anfs::SDK::Refused) { @client.ppm.package.install(package_spec: "anfs/anfs", dry_run: true) }

    assert_match(/under the read grant/, error.message)
  end

  def test_a_read_is_a_streaming_call
    lines = []

    assert_equal({ "exit" => 0 }, @client.ppm.package.list { lines << it.line })
    refute_empty lines
  end

  def test_the_socket_when_there_is_one
    client = Anfs.client(socket: true, grant: "read")
    begin
      versions = client.anfs.version.show
    rescue Anfs::SDK::ConnectionError => e
      skip "no socket: #{e.message}"
    end

    assert_equal Anfs::SDK::SCHEMA_VERSION, versions.release
  end

  def teardown
    @client&.close
    super
  end

  private

  def docs = File.join(Dir.home, "spaces", "anfs-dev", "docs")
end
