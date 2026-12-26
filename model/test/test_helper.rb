# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "anfs/model"
require "anfs/sdk/fake"
require "minitest/autorun"

module ModelTest
  Fake = Anfs::SDK::Transport::Fake
  ROOT = File.expand_path("../..", __dir__)

  # A noun of its own, with every standard method, a version and a key that is not the show's
  # param (show ref, update id): what the generated models are, over a fake
  class Doc < Anfs::Model::Base
    model "t.doc",
          key: :id,
          list: { method: "t.doc.list", filters: %w[id state tags], options: %w[space limit offset sort] },
          show: { method: "t.doc.show", key: "ref", params: %w[ref space] },
          create: { method: "t.doc.create", key: nil, params: %w[title state space yes], fields: "field" },
          update: { method: "t.doc.update", key: "id", params: %w[id assignment if space yes],
                    assignment: "assignment", if: "if" },
          remove: { method: "t.doc.remove", key: "id", params: %w[id space yes] },
          scope: %w[space],
          version: :version
    attributes :id, :state, :title, :tags, :version, :body, :priority

    def publish(**params, &) = run_verb("t.doc.publish", "id", %w[space], params, &)
  end

  # A note of a doc (its doc a filter that takes globs), and a tag (its doc an option only)
  class Note < Anfs::Model::Base
    model "t.note", key: :id, list: { method: "t.note.list", filters: %w[id doc], options: [] },
                    show: { method: "t.note.show", key: "id", params: %w[id] }
    attributes :id, :doc
  end

  class Tag < Anfs::Model::Base
    model "t.tag", key: :id, list: { method: "t.tag.list", filters: %w[id], options: %w[doc] },
                   show: { method: "t.tag.show", key: "id", params: %w[id] }
    attributes :id
  end

  Doc.has_many :notes, "ModelTest::Note", by: :doc
  Doc.has_many :tag_list, "ModelTest::Tag", by: :doc

  # A fake answering by method (the block gets method and params), every model calling it
  def fake(&block)
    @fake = Fake.new { |method, params, _streaming| block.call(method, params) }
    Anfs::Model.client = Anfs.client(transport: @fake)
    @fake
  end

  def asked = @fake.asked.map { [it.method, it.params] }

  def teardown
    Anfs::Model.client = nil
    super
  end
end
