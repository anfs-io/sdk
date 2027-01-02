# frozen_string_literal: true

require_relative "store_helper"

# An external association's value is a GlobalID (rails/globalid; seaside, the domain-modeling
# session): gid://<store_id>/Item/<record_id>, resolved through Store by the store's id; a store
# not reachable here reads unresolved, StoreNotReachable beside RecordNotFound
module StoreTest
  class GlobalIdTest < Case
    def test_an_external_entry_is_a_global_id_resolved_through_the_store
      gids = @item.find("anfs-aaaa3").external_blocked_by
      assert_equal %w[gid://otherstor1/Anfs::Item/rws-bbbb1 gid://zz9zz9zz9z/Anfs::Item/lgat-0abc], gids.map(&:to_s)
      assert(gids.all?(GlobalID))
      assert_equal "Theirs", gids.first.find.title
      assert_equal "Theirs", GlobalID::Locator.locate(gids.first).title
      assert_equal "rws-bbbb1", GlobalID::Locator.locate(gids.first.to_s).key, "its text locates too"
      assert_nil gids.last.find, "a store not reachable here reads unresolved"
      assert_nil GlobalID::Locator.locate(gids.last)
      assert_equal "zz9zz9zz9z", gids.last.app, "the gid is kept"
      assert_raises(Anfs::Model::StoreNotReachable) { gids.last.find! }
      error = assert_raises(GlobalID::Locator::RecordUnavailable) { GlobalID::Locator.fetch(gids.last) }
      assert_kind_of Anfs::Model::StoreNotReachable, error.cause
      assert_equal "Theirs", gids.first.find!.title
    end

    def test_a_record_is_its_global_id_and_back
      theirs = @item.in("other").find("rws-bbbb1")
      gid = theirs.to_global_id
      assert_equal "gid://otherstor1/Anfs::Item/rws-bbbb1", gid.to_s
      assert_equal theirs, GlobalID::Locator.locate(gid)
      assert_equal theirs, GlobalID::Locator.locate(theirs.to_gid_param), "its param form"
      missing = GlobalID.parse("gid://otherstor1/Anfs::Item/rws-none1")
      assert_raises(Anfs::Model::RecordNotFound) { missing.find! }
      assert_raises(Anfs::Model::RecordNotFound) { missing.find } # a store that is here: locate raises, as Rails'
      assert_raises(GlobalID::Locator::RecordNotFound) { GlobalID::Locator.fetch(missing) }
    end

    def test_an_external_field_takes_global_ids_records_and_their_text_and_keeps_pairs
      item = @item.find("anfs-aaaa1")
      theirs = @item.in("other").find("rws-bbbb2")
      item.external_blocked_by = [theirs, "gid://zz9zz9zz9z/Anfs::Item/lgat-0abc"]
      assert_equal [{ "store_id" => "otherstor1", "record_id" => "rws-bbbb2" },
                    { "store_id" => "zz9zz9zz9z", "record_id" => "lgat-0abc" }], item.disk_value(:external_blocked_by)
      assert item.valid?, item.errors.full_messages.inspect
      item.external_blocked_by << GlobalID.parse("gid://otherstor1/Anfs::Item/rws-bbbb1")
      assert item.changed?, "a GlobalID added in place is a change"
      assert_equal ["anfs-aaaa3"], @item.where(external_blocked_by: @item.in("other").find("rws-bbbb1")).pluck(:id)
      assert_equal ["anfs-aaaa3"], @item.where(external_blocked_by: GlobalID.parse("gid://otherstor1/Anfs::Item/rws-bbbb1"))
                                        .pluck(:id)
    end

    def test_external_entries_are_the_rows_then_one_call_per_reachable_store
      items = nil
      seen = calls { items = @item.where(id: %w[anfs-aaaa2 anfs-aaaa3]).preload(:external_blocked_by).to_a }
      assert_equal %w[dsm.record.list dsm.store.show dsm.record.list dsm.store.show], seen,
                   "the rows (their GlobalIDs in them); otherstor1 (asked once), its items; zz9zz9zz9z: not reachable"
      found = nil
      assert_equal([], calls { found = items.map { Array(it.external_blocked_by).map { |g| g.find&.key } } })
      assert_equal [[], ["rws-bbbb1", nil]], found
    end

    def test_what_was_located_is_forgotten_on_a_new_request_and_a_write
      @item.where(id: "anfs-aaaa3").preload(:external_blocked_by).to_a
      gid = GlobalID.parse("gid://otherstor1/Anfs::Item/rws-bbbb1")
      assert_equal([], calls { gid.find })
      @registry.reset!
      assert_equal(["dsm.record.list"], calls { gid.find })
    end

    def test_a_store_id_no_registry_has_reads_unresolved_and_another_app_is_globalids
      Anfs::Model::Registry.current = nil
      assert_nil GlobalID.parse("gid://otherstor1/Anfs::Item/rws-bbbb1").find
      assert_raises(Anfs::Model::StoreNotReachable) { GlobalID.parse("gid://otherstor1/Anfs::Item/rws-bbbb1").find! }
    end
  end
end
