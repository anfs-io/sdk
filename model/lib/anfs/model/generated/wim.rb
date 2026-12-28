# frozen_string_literal: true

# Generated from schema/anfs.openrpc.json (anfs: the toolkit API, 0.52.0-dev.3) by
# generator/ (bin/generate model): do not edit; regenerate.

module Anfs
  module Model
    # The wim tool's records
    module Wim
      # The items of a document store: ITEM ALIAS KIND STATE PROGRESS UNIT TITLE (wim item: its key
      # id)
      class Item < ::Anfs::Model::Base
        model "wim.item",
              key: :id,
              list: {
                method: "wim.item.list",
                filters: %w[
                  id alias kind state progress unit title path needs needs_line needs_at blocks
                  aliases created closed priority assignee tags repos merged unmerged branches
                  commits tasks_done tasks_total url store blocked blocked_by depth unblocks version
                ],
                options: %w[
                  unblocked after_item up at repo space sort columns limit after offset dir
                ]
              },
              show: {
                method: "wim.item.show",
                key: "ref",
                params: %w[url source repo space yes ref]
              },
              create: {
                method: "wim.item.create",
                key: nil,
                params: %w[
                  kind unit state after needs body alias field commit message trailer source repo
                  space yes title
                ],
                fields: "field"
              },
              update: {
                method: "wim.item.update",
                key: "id",
                params: %w[
                  repo space no_commit message trailer note if yes id assignment
                ],
                assignment: "assignment",
                if: "if"
              },
              scope: %w[repo space],
              version: :version

        attributes(
          :after, :alias, :aliases, :assignee, :blocked, :blocked_by, :blocks, :branches, :closed,
          :commits, :created, :depth, :id, :kind, :merged, :needs, :needs_at, :needs_line, :path,
          :priority, :progress, :repos, :state, :store, :tags, :tasks_done, :tasks_total, :title,
          :unblocks, :unit, :unmerged, :url, :version, :attached_to, :backlinks, :body, :catalog,
          :commit_log, :date, :decision_makers, :decisions, :description, :documents, :features,
          :fields, :files, :frozen, :generated, :items, :justifies, :linked_from, :links_to,
          :refs, :sections, :status, :superseded_by, :supersedes, :type, :updated, :verified
        )

        # Make an item a plan: kind plan, and the plan's sections it lacks (wim.item.promote)
        def promote(**params, &)
          run_verb("wim.item.promote", "id", %w[repo space], params, &)
        end

        # Record the person's review of an item: verified: {by, at} (wim.item.verify)
        def verify(**params, &)
          run_verb("wim.item.verify", "id", %w[repo space], params, &)
        end

        # Items against their own rules: front matter, type, id, title, kind, state (wim.item.validate)
        def self.validate(**params, &) = client.call("wim.item.validate", wire(params), &)
      end

      # The commits that touched its records, newest first (wim git history: its key commit)
      class GitHistory < ::Anfs::Model::Base
        model "wim.git.history",
              key: :commit,
              list: {
                method: "wim.git.history.list",
                filters: %w[commit date author subject records sha time trailers files],
                options: %w[
                  repo rev trailer since until sort columns limit after offset name
                ]
              },
              show: {
                method: "wim.git.history.show",
                key: "commit",
                params: %w[repo yes commit]
              },
              scope: %w[repo],
              version: nil

        attributes(
          :author, :commit, :date, :files, :records, :sha, :subject, :time, :trailers, :body
        )
      end
    end
  end
end
