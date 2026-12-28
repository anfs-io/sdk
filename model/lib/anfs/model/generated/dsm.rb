# frozen_string_literal: true

# Generated from schema/anfs.openrpc.json (anfs: the toolkit API, 0.52.0-dev.3) by
# generator/ (bin/generate model): do not edit; regenerate.

module Anfs
  module Model
    # The dsm tool's records
    module Dsm
      # The records of the types dsm keeps: RECORD TYPE ALIAS TITLE (dsm record: its key id)
      class Record < ::Anfs::Model::Base
        model "dsm.record",
              key: :id,
              list: {
                method: "dsm.record.list",
                filters: %w[
                  id type alias title aliases path url store fields markers tasks_done tasks_total
                  links commit blob file body git text files
                ],
                options: %w[
                  where keys up at repo space sort columns limit after offset dir
                ]
              },
              show: {
                method: "dsm.record.show",
                key: "ref",
                params: %w[text url front_matter up source repo space yes ref]
              },
              create: {
                method: "dsm.record.create",
                key: nil,
                params: %w[
                  type from slug name commit message items trailer source repo space yes
                ],
                fields: nil
              },
              update: {
                method: "dsm.record.update",
                key: "ref",
                params: %w[
                  from body_from if commit message items trailer source repo space yes ref
                  assignment
                ],
                assignment: "assignment",
                if: "if"
              },
              scope: %w[up repo space],
              version: :blob

        attributes(
          :alias, :aliases, :blob, :body, :commit, :fields, :file, :files, :git, :id, :links,
          :markers, :path, :store, :tasks_done, :tasks_total, :text, :title, :type, :url,
          :attached_to, :backlinks, :branches, :commit_log, :date, :decision_makers, :decisions,
          :description, :documents, :frozen, :generated, :items, :justifies, :kind, :linked_from,
          :links_to, :refs, :sections, :status, :superseded_by, :supersedes, :tags, :unit,
          :updated, :verified, :version
        )

        # Where references are: REF STATUS STORE RECORD TYPE (dsm.record.resolve)
        def self.resolve(**params, &) = client.call("dsm.record.resolve", wire(params), &)

        # Commit records in one commit, a Dsm-Item: per item (dsm.record.commit)
        def commit(**params, &)
          run_verb("dsm.record.commit", "ref", %w[repo space], params, &)
        end

        # Ask the person questions about a record, answered beside it in the ui (dsm.record.ask)
        def ask(**params, &)
          run_verb("dsm.record.ask", "id", %w[repo space], params, &)
        end

        # Answer a record's question: the one write path, the ui's and yours (dsm.record.answer)
        def answer(**params, &)
          run_verb("dsm.record.answer", "id", %w[repo space], params, &)
        end

        # Wait until a record's questions are answered (dsm.record.wait)
        def wait(**params, &)
          run_verb("dsm.record.wait", "id", %w[repo space], params, &)
        end
      end

      # The register, in order: NOTICE STATE DATE POSTED_BY ROLE STATUS TITLE (dsm notice: its key
      # id)
      class Notice < ::Anfs::Model::Base
        model "dsm.notice",
              key: :id,
              list: {
                method: "dsm.notice.list",
                filters: %w[
                  in_force id state date poster role status title summary posted_at audience
                  responsible consulted informed comment_by expires supersedes superseded_by
                  document visible owed pending written path url asker register
                ],
                options: %w[space repo sort columns limit after offset pattern]
              },
              show: {
                method: "dsm.notice.show",
                key: "id",
                params: %w[space repo url yes id]
              },
              scope: %w[space repo],
              version: nil

        attributes(
          :asker, :audience, :comment_by, :consulted, :date, :document, :expires, :id, :in_force,
          :informed, :owed, :path, :pending, :posted_at, :poster, :register, :responsible, :role,
          :state, :status, :summary, :superseded_by, :supersedes, :title, :url, :visible, :written
        )

        # Post a notice to the register: what everyone is expected to know (dsm.notice.post)
        def self.post(**params, &) = client.call("dsm.notice.post", wire(params), &)

        # Respond to a notice as a Responsible or Consulted space (dsm.notice.respond)
        def respond(**params, &)
          run_verb("dsm.notice.respond", "id", %w[space repo], params, &)
        end

        # Make a proposal final: in force from now (dsm.notice.finalize)
        def finalize(**params, &)
          run_verb("dsm.notice.finalize", "id", %w[space repo], params, &)
        end

        # Withdraw a notice: out of force, kept in the register (dsm.notice.withdraw)
        def withdraw(**params, &)
          run_verb("dsm.notice.withdraw", "id", %w[space repo], params, &)
        end

        # Its register against their rules: those named, or every one (dsm.notice.validate)
        def self.validate(**params, &) = client.call("dsm.notice.validate", wire(params), &)
      end

      # The document stores: STORE SPACE KIND SOURCE REPOS (dsm store: its key store)
      class Store < ::Anfs::Model::Base
        model "dsm.store",
              key: :store,
              list: {
                method: "dsm.store.list",
                filters: %w[
                  store space kind source repos id file settings source_id prefix ids deprecated up
                  above spaces
                ],
                options: %w[repo sort columns limit after offset pattern]
              },
              show: {
                method: "dsm.store.show",
                key: "store",
                params: %w[path repo space yes store]
              },
              scope: %w[repo],
              version: nil

        attributes(
          :above, :deprecated, :file, :id, :ids, :kind, :prefix, :repos, :settings, :source,
          :source_id, :space, :spaces, :store, :up, :adr, :docs, :for_space, :planned,
          :priorities, :register, :unresolved
        )

        # Print a document store's directory (dsm.store.path)
        def path(**params, &)
          run_verb("dsm.store.path", "store", [], params, &)
        end

        # Change to a document store's directory (needs the shell function) (dsm.store.cd)
        def cd(**params, &)
          run_verb("dsm.store.cd", "store", [], params, &)
        end
      end

      # The commits that touched its records, newest first (dsm git history: its key commit)
      class GitHistory < ::Anfs::Model::Base
        model "dsm.git.history",
              key: :commit,
              list: {
                method: "dsm.git.history.list",
                filters: %w[
                  repository commit date items subject sha time author store files
                ],
                options: %w[
                  repo source space rev trailer since until sort columns limit after offset name
                ]
              },
              show: {
                method: "dsm.git.history.show",
                key: "commit",
                params: %w[repo source space yes commit]
              },
              scope: %w[repo source space],
              version: nil

        attributes(
          :author, :commit, :date, :files, :items, :repository, :sha, :store, :subject, :time,
          :body, :records, :trailers
        )
      end
    end
  end
end
