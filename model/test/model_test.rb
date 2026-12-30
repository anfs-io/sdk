# frozen_string_literal: true

require_relative "test_helper"

# A model over the SDK's fake transport: its list, show, create, save, destroy and verbs as the
# commands' calls, a refusal as errors, a stale edit as StaleObjectError
module ModelTest
  class BaseTest < Minitest::Test
    include ModelTest

    ROWS = [{ "id" => "t-1", "state" => "draft", "version" => "v1" }, { "id" => "t-2", "state" => "done" }].freeze

    def test_where_sends_nothing_until_read_then_one_call_with_its_filters
      fake { ROWS }
      relation = Doc.where(space: "anfs", state: "draft").order(:priority, id: :desc).limit(5)

      assert_empty asked
      assert_equal %w[t-1 t-2], relation.map(&:id)
      assert_equal 2, relation.size
      params = { "space" => "anfs", "state" => "draft", "sort" => %w[priority -id], "limit" => 5 }

      assert_equal [["t.doc.list", params]], asked
    end

    def test_a_filter_the_command_lacks_raises
      fake { ROWS }
      error = assert_raises(Anfs::Model::UnknownFilter) { Doc.where(colour: "red") }

      assert_match(/t\.doc\.list has no filter or option colour \(it has: id, state, tags, space/, error.message)
    end

    def test_a_page_has_its_total_and_cursor
      fake { { "rows" => ROWS, "total" => 40, "offset" => 0, "next_cursor" => "c2" } }
      page = Doc.where(state: "draft").limit(2)

      assert_equal [2, 40, "c2"], [page.size, page.total, page.next_cursor]
      assert_equal 40, page.count
    end

    def test_rows_are_persisted_with_their_scope_and_no_changes
      fake { ROWS }
      doc = Doc.where(space: "anfs").first(1).first

      assert_predicate doc, :persisted?
      refute_predicate doc, :detailed?
      assert_equal({ "space" => "anfs" }, doc.scope)
      refute_predicate doc, :changed?
    end

    def test_find_is_the_show_with_the_scope
      fake { |method| method == "t.doc.show" ? ROWS.first.merge("body" => "text") : flunk }
      doc = Doc.find("t-1", space: "anfs")

      assert_equal ["t-1", "text", true], [doc.id, doc.body, doc.detailed?]
      assert_equal [["t.doc.show", { "space" => "anfs", "ref" => "t-1" }]], asked
    end

    def test_find_of_nothing_is_record_not_found
      fake { |method| method == "t.doc.show" ? Fake.failed("no t-9", exit: 1) : [] }

      assert_raises(Anfs::Model::RecordNotFound) { Doc.find("t-9") }
      refute Doc.exists?("t-9")
    end

    def test_find_that_fails_otherwise_raises_the_sdks_error
      fake { |method| method == "t.doc.show" ? Fake.failed("broken", exit: 1) : ROWS }

      assert_raises(Anfs::SDK::CallFailed) { Doc.find("t-1") }
    end

    def test_save_sends_the_changed_fields_only_with_the_version_read_then_reads_it_again
      fake do |method|
        { "t.doc.show" => ROWS.first.merge("version" => "v2", "state" => "done"), "t.doc.update" => [] }.fetch(method)
      end
      doc = Doc.from_row(ROWS.first, space: "anfs")
      doc.state = "done"
      doc.tags = %w[a b]

      assert doc.save
      assert_equal ["t.doc.update", { "space" => "anfs", "yes" => true, "id" => "t-1",
                                      "assignment" => ["state=done", "tags=a,b"], "if" => "v1" }], asked.first
      assert_equal %w[done v2], [doc.state, doc.version]
      refute_predicate doc, :changed?
    end

    def test_save_with_no_change_sends_nothing
      fake { flunk }

      assert Doc.from_row(ROWS.first).save
    end

    def test_a_stale_save_raises
      fake { Fake.failed("t-1 changed since it was read", exit: 75) }
      doc = Doc.from_row(ROWS.first)
      doc.state = "done"

      error = assert_raises(Anfs::Model::StaleObjectError) { doc.save }
      assert_match(/t-1 changed since it was read/, error.message)
    end

    def test_a_field_error_is_the_fields_error_and_false
      fake { Fake.field_error("a state is one of: draft ready done dropped", field: "state", code: "invalid") }
      doc = Doc.from_row(ROWS.first)
      doc.state = "bogus"

      refute doc.save
      assert_equal ["a state is one of: draft ready done dropped"], doc.errors[:state]
      assert_predicate doc.errors.where(:state, :invalid), :any?
      assert_raises(Anfs::Model::RecordInvalid) { doc.save! }
    end

    def test_a_field_error_with_no_code_is_invalid
      fake { Fake.error("no such state", code: 64, data: { "exit" => 64, "field" => "state" }) }
      doc = Doc.from_row(ROWS.first)
      doc.state = "bogus"

      refute doc.save
      assert_equal ["no such state"], doc.errors[:state]
      assert_predicate doc.errors.where(:state, :invalid), :any?
    end

    def test_a_field_error_on_a_field_the_model_lacks_is_on_base_its_field_named
      fake { Fake.field_error("no tenant acme", field: "tenant", code: "unknown") }
      doc = Doc.from_row(ROWS.first)
      doc.state = "ready"

      refute doc.save
      assert_equal ["tenant: no tenant acme"], doc.errors[:base]
      assert_equal ["tenant: no tenant acme"], doc.errors.full_messages
      assert_equal "tenant: no tenant acme", doc.errors.first.message
      assert_predicate doc.errors.where(:base, :unknown), :any?
      fake { Fake.field_error("tenant acme: none", field: "tenant", code: "") }
      refute doc.save
      assert_equal ["tenant acme: none"], doc.errors[:base], "a message that starts with its field is as it is"
    end

    def test_any_other_refusal_is_on_base
      fake { Fake.failed("t-1: not done: its commits are on a branch not merged", exit: 1) }
      doc = Doc.from_row(ROWS.first)
      doc.state = "done"

      refute doc.save
      assert_equal ["t-1: not done: its commits are on a branch not merged"], doc.errors[:base]
    end

    def test_the_apis_own_refusal_raises
      fake { Fake.error("refused: a write under the read grant", code: -32_002) }
      doc = Doc.from_row(ROWS.first)
      doc.state = "done"

      assert_raises(Anfs::SDK::Refused) { doc.save }
    end

    def test_create_sends_its_params_the_rest_as_fields_then_finds_the_key_it_was_given
      fake do |method, params|
        next [{ "id" => "t-3", "path" => "items/t-3-x.md" }] if method == "t.doc.create"

        { "id" => params["ref"], "title" => "New", "version" => "v1" }
      end
      doc = Doc.create(space: "anfs", title: "New", priority: 1)

      assert_predicate doc, :persisted?
      assert_equal %w[t-3 v1], [doc.id, doc.version]
      assert_equal [["t.doc.create", { "space" => "anfs", "title" => "New", "field" => ["priority=1"], "yes" => true }],
                    ["t.doc.show", { "space" => "anfs", "ref" => "t-3" }]], asked
    end

    def test_create_refused_is_errors_and_not_persisted
      fake { Fake.field_error("an item needs a title", field: "title", code: "required") }
      doc = Doc.create(title: " ")

      refute_predicate doc, :persisted?
      assert_equal ["an item needs a title"], doc.errors[:title]
    end

    def test_save_request_is_the_request_not_sent
      fake { flunk }
      doc = Doc.from_row(ROWS.first, space: "anfs")
      doc.state = "ready"

      request = doc.save_request
      assert_equal "t.doc.update", request.method
      assert_equal ["state=ready"], request.params["assignment"]
    end

    def test_destroy_is_its_remove
      fake { [] }
      doc = Doc.from_row(ROWS.first, space: "anfs")

      assert doc.destroy
      assert_predicate doc, :destroyed?
      assert_equal [["t.doc.remove", { "space" => "anfs", "yes" => true, "id" => "t-1" }]], asked
    end

    def test_a_verb_on_a_record_takes_its_key_and_scope
      fake { [{ "info" => "published" }] }
      Doc.from_row(ROWS.first, space: "anfs").publish(note: "now")

      assert_equal [["t.doc.publish", { "space" => "anfs", "note" => "now", "id" => "t-1" }]], asked
    end

    def test_a_relation_is_read_when_asked_and_preload_reads_it_for_every_row_in_one_call
      fake do |method, params|
        next ROWS if method == "t.doc.list"

        Array(params["doc"]).map { { "id" => "n-#{it}", "doc" => it } }
      end
      docs = Doc.all.preload(:notes).to_a

      assert_equal([%w[n-t-1], %w[n-t-2]], docs.map { it.notes.map(&:id) })
      assert_equal [["t.doc.list", {}], ["t.note.list", { "doc" => %w[t-1 t-2] }]], asked
    end

    def test_preload_of_a_relation_that_is_not_one_call_raises
      fake { ROWS }

      assert_raises(Anfs::Model::CannotPreload) { Doc.all.preload(:tag_list).to_a }
    end

    def test_a_record_is_json_and_equal_by_its_key
      one = Doc.from_row(ROWS.first)

      assert_equal one, Doc.from_row(ROWS.first.merge("state" => "done"))
      assert_equal "t-1", JSON.parse(one.to_json)["id"]
      assert_equal ["t-1"], one.to_key
    end
  end
end
