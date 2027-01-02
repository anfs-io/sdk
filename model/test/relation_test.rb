# frozen_string_literal: true

require_relative "store_helper"
require "open3"
require "shellwords"
require "pp"

# A relation as Rails' (robin's 7 and 8): its class named (Item::Relation), what it lacks asked of
# its model under its scope (ActiveRecord::Delegation), and to_cli, the toolkit API's to_sql
module StoreTest
  # The flags a method's command takes: its params in the OpenRPC (the schema anfs exports, as
  # core declares each command once: cli_cmd), and with an installed anfs its --help
  module ToolFlags
    module_function

    def schema_method(name)
      doc = JSON.parse(File.read(File.join(ModelTest::ROOT, "schema", "anfs.openrpc.json")))
      doc.fetch("methods").find { it["name"] == name }
    end

    def from_schema(method) = ["--json", *schema_method(method).fetch("params").map { "--#{it["name"].tr("_", "-")}" }]

    # --help's flags of the installed tool: only with ANFS_SDK_LIVE unset (or 1) and the tool there
    def from_help(words)
      return nil if ENV["ANFS_SDK_LIVE"] == "0"

      bin = File.join(ENV.fetch("ANFS_BIN_DIR") { File.join(Dir.home, ".local", "bin") }, words.first)
      return nil unless File.executable?(bin)

      out, status = Open3.capture2e(bin, *words.drop(1), "--help", stdin_data: "")
      status.success? ? out.scan(/--[a-z][a-z-]*/).uniq : nil
    end

    def flags(line) = Shellwords.split(line.split(" # ").first).grep(/\A--/)
  end

  class RelationClassTest < Case
    def test_each_model_has_its_relation_class_named_as_rails
      assert_equal "Anfs::Item::Relation", @item.all.class.name
      assert_same @item.relation_class, @item::Relation
      assert_same @item.relation_class, @registry.models::Item::Relation
      assert_equal Anfs::Model::Quire::Relation, @item::Relation.superclass
      refute @store.const_defined?(:Relation, false), "a Store is no query: Store.all is its stores"
    end

    def test_every_relation_of_a_model_is_its_class_and_inspect_reads_its_name
      assert_equal "Anfs::Item::Relation", @item.find("anfs-aaaa3").blocked_by.class.name, "an association's"
      assert_equal "Anfs::Item::Relation", @item.in("other").order(:id).limit(1).class.name
      assert_match(/\A#<Anfs::Item::Relation \[#<Anfs::Item type: "item", .*id: "anfs-aaaa1", .*>\]>\z/,
                   @item.where(id: "anfs-aaaa1").inspect)
    end

    def test_a_scope_is_a_method_of_the_named_class
      @item.scope :dsm, -> { where(unit: "dsm") }
      assert_includes @item::Relation.public_instance_methods(false), :dsm
      assert_equal "Anfs::Item::Relation", @item.dsm.class.name
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], @item.dsm.order(:id).pluck(:id)
    end
  end

  # Rails' query interface where it is cheap: where.not, where.missing and where.associated
  # (WhereChain), none, offset, take, last, pick, many?, exists? with conditions, find within a where
  class QueryInterfaceTest < Case
    def test_where_not_a_value_any_of_some_nil_and_chained
      assert_equal %w[anfs-aaaa3 anfs-aaaa4], @item.where.not(state: "draft").order(:id).pluck(:id)
      assert_equal %w[anfs-aaaa3], @item.where.not(state: %w[draft done]).pluck(:id)
      assert_equal %w[anfs-aaaa1 anfs-aaaa2 anfs-aaaa3], @item.where.not(unit_id: nil).order(:id).pluck(:id)
      assert_equal %w[anfs-aaaa2], @item.where(unit: "dsm").where.not(id: "anfs-aaaa1").pluck(:id)
      assert_equal %w[anfs-aaaa1],
                   @item.where.not(state: "ready").where.not(state: "done").where.not(tags: "x").pluck(:id)
      assert_equal %w[anfs-aaaa1], @item.where.not(blocked_by_ids: "anfs-aaaa1").where.not(state: "done").pluck(:id),
                   "a list's member"
      assert_equal %w[anfs-aaaa1], @item.where.not(created_at: ..Date.new(2026, 11, 30)).where(priority: 1).pluck(:id)
      assert_equal 2, @item.where(state: "draft").where.not(unit: "ui").count
      assert_equal 4, @item.where.not({}).count
    end

    def test_where_not_of_many_pairs_is_not_all_of_them_as_rails
      assert_equal %w[anfs-aaaa2 anfs-aaaa3 anfs-aaaa4],
                   @item.where.not(unit_id: "dsm", priority: 1).order(:id).pluck(:id)
    end

    def test_a_field_with_no_value_is_not_the_value
      assert_equal %w[anfs-aaaa1 anfs-aaaa2 anfs-aaaa3], @item.where.not(needs: "person").order(:id).pluck(:id)
    end

    def test_where_not_is_one_call_matched_in_ruby
      seen = calls { @item.where(state: "draft").where.not(unit_id: "ui").to_a }
      assert_equal %w[dsm.record.list], seen
      assert_equal ["state=draft"], asked.last.last["where"]
      assert_equal "#{ToCliTest::MAIN} --where state=draft --json " \
                   "# then in Ruby: where.not(unit_id: \"ui\").where.not(state: [\"done\"])",
                   @item.where(state: "draft").where.not(unit_id: "ui").where.not(state: ["done"]).to_cli
    end

    def test_where_missing_and_associated
      assert_equal %w[anfs-aaaa4], @item.where.missing(:unit).pluck(:id)
      assert_equal %w[anfs-aaaa1 anfs-aaaa2 anfs-aaaa3], @item.where.associated(:unit).order(:id).pluck(:id)
      assert_equal %w[anfs-aaaa2 anfs-aaaa3], @item.where.associated(:blocked_by).order(:id).pluck(:id)
      assert_equal %w[anfs-aaaa4], @item.where.missing(:unit, :blocked_by).pluck(:id)
      assert_raises(ArgumentError) { @item.where.missing(:blocks) }
      assert_raises(ArgumentError) { @item.where.missing(:nope) }
    end

    def test_none_is_no_call_and_stays_none
      rel = nil
      assert_equal([], calls { rel = @item.none.where(state: "draft").order(:id) })
      assert_equal([], calls { assert_equal [], rel.to_a })
      assert_equal 0, @item.where(state: "draft").none.count
      refute @item.none.exists?
      assert_equal "# no call: none, nothing matches", @item.none.to_cli
      assert_raises(Anfs::Model::RecordNotFound) { @item.none.find("anfs-aaaa1") }
      assert_equal "#<Anfs::Item::Relation []>", @item.none.inspect
    end

    def test_offset_take_last_pick_many
      assert_equal %w[anfs-aaaa2 anfs-aaaa3], @item.order(:id).offset(1).limit(2).pluck(:id)
      assert_equal "#{ToCliTest::MAIN} --json # then in Ruby: order(id: :asc).offset(1).limit(2)",
                   @item.order(:id).offset(1).limit(2).to_cli
      assert_equal "anfs-aaaa1", @item.order(:id).take.key
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], @item.order(:id).take(2).map(&:key)
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], @item.order(:id).first(2).map(&:key)
      assert_equal "anfs-aaaa4", @item.order(:id).last.key
      assert_equal %w[anfs-aaaa3 anfs-aaaa4], @item.order(:id).last(2).map(&:key)
      assert_equal "First", @item.order(:id).pick(:title)
      assert_equal ["First", 1], @item.order(:id).pick(:title, :priority)
      assert @item.where(unit: "dsm").many?
      refute @item.where(state: "ready").many?
    end

    def test_an_associations_limit_keeps_its_order
      assert_equal %w[anfs-aaaa1], @item.find("anfs-aaaa3").blocked_by.limit(1).map(&:key)
    end

    def test_exists_with_conditions_and_find_within_a_where
      assert @item.exists?(state: "ready")
      refute @item.where(state: "ready").exists?(unit_id: "dsm")
      assert @item.exists?("anfs-aaaa1")
      refute @item.where(state: "done").exists?("anfs-aaaa1")
      assert_equal "anfs-aaaa1", @item.where(state: "draft").find("anfs-aaaa1").key
      assert_raises(Anfs::Model::RecordNotFound) { @item.where(state: "done").find("anfs-aaaa1") }
      assert_nil @item.where.not(state: "draft").find_by(id: "anfs-aaaa1")
    end
  end

  # A relation as a Rails console shows it: its records' own inspect, ten then ..., and in IRB's
  # echo (pretty_inspect) a record a line when they do not fit
  class RelationInspectTest < Case
    def test_its_records_by_their_inspect
      rel = @item.where(unit: "dsm").order(:id)
      assert_equal "#<Anfs::Item::Relation [#{rel.to_a.map(&:inspect).join(", ")}]>", rel.inspect
    end

    def test_ten_then_more
      records = Array.new(12) { |i| @item.find("anfs-aaaa#{(i % 4) + 1}") }
      shown = @item.all.loaded!(records).inspect
      assert_equal 10, shown.scan("#<Anfs::Item ").size
      assert shown.end_with?(", ...]>"), shown
    end

    def test_an_eleventh_is_read_for_the_ellipsis_never_all
      seen = calls { @item.all.inspect }
      assert_equal 1, seen.size
      refute @item.all.tap(&:inspect).loaded?
      assert_equal "#<Anfs::Item::Relation [#{@item.order(:id).limit(1).first.inspect}]>",
                   @item.order(:id).limit(1).inspect
    end

    def test_pretty_inspect_a_record_a_line
      rel = @item.where(unit: "dsm").order(:id)
      assert_equal "#{rel.inspect}\n", PP.pp(rel, +"", 100_000), "on one line when it fits"
      lines = rel.pretty_inspect.lines
      assert_equal "#<Anfs::Item::Relation [#<Anfs::Item\n", lines.first
      assert_equal "  type: \"item\",\n", lines[1]
      assert lines.last.end_with?(">]>\n"), lines.last
      assert_equal 2, lines.grep(/#<Anfs::Item$/).size
    end
  end

  class DelegationTest < Case
    def setup
      super
      @registry.load_extensions(File.join(FIXTURES, "models"))
      @item.find("anfs-aaaa3").update!(needs: "person")
    end

    def test_a_method_of_the_model_answers_through_the_relation
      assert_equal "Anfs::Item", @item.ready_for_me.name
      assert_equal @item.model_name, @item.where(state: "ready").model_name
      assert_equal "id", @item.all.primary_key
    end

    def test_klass_and_model_are_the_model
      assert_same @item, @item.where(state: "ready").klass
      assert_same @item, @item.where(state: "ready").model
      assert_same @item, @unit.in("mainstore1").find("dsm").items.model, "an association's relation: its target's"
    end

    def test_a_scope_after_where_keeps_the_where
      assert_equal ["anfs-aaaa3"], @item.where(unit: "ui").ready_for_me.pluck(:id)
      assert_empty @item.where(unit: "dsm").ready_for_me.pluck(:id)
      assert_equal ["anfs-aaaa3"], @item.ready_for_me.where(unit: "ui").pluck(:id), "and the other way"
    end

    def test_a_class_method_runs_under_the_relations_scope
      rel = @item.where(unit: "ui").next_up
      assert_equal "Anfs::Item::Relation", rel.class.name
      assert_equal({ "unit_id" => "ui", "state" => "ready" }, rel.conditions)
      assert_equal 5, rel.limit_value
      assert_equal ["anfs-aaaa3"], rel.pluck(:id)
      assert_empty @item.where(unit: "dsm").next_up.to_a
      assert_equal ["anfs-aaaa3"], @item.next_up.pluck(:id), "from the class: all"
    end

    def test_scoping_is_the_blocks_and_ends_with_it
      assert_equal(2, @item.in("other").scoping { @item.count })
      assert_equal 4, @item.count
      assert_raises(RuntimeError) { @item.where(unit: "ui").scoping { raise "out" } }
      assert_equal 4, @item.count, "an error ends it too"
    end

    def test_an_association_read_inside_a_scope_starts_afresh
      blockers = @item.where(id: "anfs-aaaa3").scoping { @item.find("anfs-aaaa3").blocked_by.pluck(:id) }
      assert_equal %w[anfs-aaaa1 anfs-aaaa2], blockers
    end

    def test_respond_to_agrees_with_the_delegation
      rel = @item.where(state: "ready")
      %i[name next_up ready_for_me model_name reflect_on_association klass model to_cli].each do |m|
        assert rel.respond_to?(m), m
      end
      refute rel.respond_to?(:nope)
      refute rel.respond_to?(:scope_key), "a private class method is not the relation's"
      assert_equal "Anfs::Item", rel.method(:name).call
    end

    def test_an_unknown_method_raises_naming_the_relation
      e = assert_raises(NoMethodError) { @item.where(state: "ready").nope }
      assert_equal :nope, e.name
      assert_match(/undefined method 'nope' for an instance of Anfs::Item::Relation/, e.message)
    end
  end

  class ToCliTest < Case
    MAIN = "dsm record list --store mainstore1 --view wim"

    def assert_flags(line, method = "dsm.record.list", words = %w[dsm record list])
      flags = ToolFlags.flags(line)
      known = ToolFlags.from_schema(method)
      if flags.include?("--view") && !known.include?("--view")
        skip "the schema has no dsm.record.list view yet: the stubs from the job's kernel"
      end
      assert_empty flags - known, "#{line}: flags #{method} does not take (the OpenRPC's params)"
      help = ToolFlags.from_help(words)
      assert_empty flags - help, "#{line}: flags #{words.join(" ")} --help lacks" if help
    end

    def test_where_order_limit
      line = @item.where(state: "ready", unit_id: "dsm").order(:priority).limit(20).to_cli
      assert_equal "#{MAIN} --where state=ready --where unit_id=dsm --json " \
                   "# then in Ruby: order(priority: :asc).limit(20)", line
      assert_equal "#{MAIN} --where unit_id=dsm --json", @item.where(unit: "dsm").to_cli, "an association's name"
      assert_equal "#{MAIN} --where state=draft,ready --json # then in Ruby: where(needs: nil)",
                   @item.where(state: %w[draft ready], needs: nil).to_cli
      assert_equal "#{MAIN} --where id=anfs-aaaa1 --json # then in Ruby: order(created_at: :desc, title: :asc)",
                   @item.where(id: "anfs-aaaa1").order(created_at: :desc, title: :asc).to_cli
      assert_equal "dsm record list --store otherstor1 --view wim --json", @item.in("other").to_cli
      assert_flags line
    end

    def test_it_reads_nothing_and_is_a_string
      line = nil
      assert_equal([], calls { line = @item.where(state: "ready").preload(:unit).to_cli })
      assert_kind_of String, line
      assert_equal "#{MAIN} --where state=ready --json", line, "a preload is to_cli_all's"
    end

    def test_what_the_store_engine_cannot_filter_is_named_in_ruby
      year = Date.new(2026, 1, 1)..Date.new(2027, 1, 1)
      line = @item.where(created_at: year, state: "ready").to_cli
      assert_equal "#{MAIN} --where state=ready --json # then in Ruby: where(created_at: 2026-01-01..2027-01-01)", line
      assert_equal "#{MAIN} --json # then in Ruby: where(blocked: true)", @item.where(blocked: true).to_cli
      assert_equal "#{MAIN} --json # then in Ruby: where(closed_at: 2026-12-01T00:00:00Z..)",
                   @item.where(closed_at: Time.utc(2026, 12, 1)..).to_cli
      assert_equal "# no call: where(id: []) names no id, nothing matches", @item.where(id: []).to_cli
      assert_flags line
    end

    def test_every_field_is_the_views
      gid = GlobalID.parse("gid://otherstor1/Item/rws-bbbb1")
      line = @item.where(external_blocked_by: gid).to_cli
      assert_equal "#{MAIN} --json # then in Ruby: where(external_blocked_by: " \
                   '{store_id: "otherstor1", record_id: "rws-bbbb1"})', line
      assert_equal "#{MAIN} --where 'objective=The first one' --json", @item.where(objective: "The first one").to_cli
      assert_flags line
    end

    def test_an_associations_relation_keeps_its_order_in_ruby
      line = @item.find("anfs-aaaa3").blocked_by.to_cli
      assert_equal "#{MAIN} --where id=anfs-aaaa1,anfs-aaaa2 --json " \
                   '# then in Ruby: in_order_of_keys("anfs-aaaa1", "anfs-aaaa2")', line
    end

    def test_a_value_the_shell_would_split_is_quoted
      line = @item.where(title: "Fourth: with a colon's").to_cli
      assert_equal "#{MAIN} --where 'title=Fourth: with a colon'\\''s' --json", line
      assert_equal ["--where", "title=Fourth: with a colon's", "--json"], Shellwords.split(line).last(3)
    end

    def test_to_cli_all_gives_a_line_per_preload
      rel = @item.where(id: %w[anfs-aaaa2 anfs-aaaa3]).preload(:unit, :blocked_by, :blocks, :external_blocked_by)
      lines = rel.to_cli_all
      assert_equal ["#{MAIN} --where id=anfs-aaaa2,anfs-aaaa3 --json",
                    "dsm record list --store mainstore1 --view wim.units --where id=dsm,ui --json",
                    "#{MAIN} --where id=anfs-aaaa1,anfs-aaaa2 --json",
                    "#{MAIN} --where blocked_by_ids=anfs-aaaa2,anfs-aaaa3 --json",
                    "dsm record list --store otherstor1 --view wim --where id=rws-bbbb1 --json " \
                    "# if the store is reachable here",
                    "dsm record list --store zz9zz9zz9z --view wim --where id=lgat-0abc --json " \
                    "# if the store is reachable here"], lines
      lines.each { assert_flags it }
    end

    def test_to_cli_all_reads_the_first_line_once_unless_loaded
      rel = @item.where(state: "draft").preload(:unit)
      assert_equal 1, calls { rel.to_cli_all }.size
      refute rel.loaded?, "to_cli_all reads it, the relation stays unloaded"
      rel.to_a
      assert_equal([], calls { assert_equal 2, rel.to_cli_all.size })
      assert_equal [@item.all.to_cli], @item.all.to_cli_all, "no preload: the one line"
      assert_equal ["#{MAIN} --where id=nope --json"], @item.where(id: "nope").preload(:unit).to_cli_all, "no rows"
      assert_raises(ArgumentError) { @item.all.preload(:nope).to_cli_all }
    end
  end
end
