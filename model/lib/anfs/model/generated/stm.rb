# frozen_string_literal: true

# Generated from schema/anfs.openrpc.json (anfs: the toolkit API, 0.52.0-dev.1) by
# generator/ (bin/generate model): do not edit; regenerate.

module Anfs
  module Model
    # The stm tool's records
    module Stm
      # Every stack in every source: STACK STATUS VERSION (stm: its key stack)
      class Stack < ::Anfs::Model::Base
        model "stm",
              key: :stack,
              list: {
                method: "stm.list",
                filters: %w[stack status version],
                options: %w[sort columns limit after offset pattern]
              },
              show: {
                method: "stm.show",
                key: "stack",
                params: %w[
                  yes resource kind declared actual from sort columns limit after offset stack
                ]
              },
              remove: {
                method: "stm.remove",
                key: "stack",
                params: %w[dry_run yes target stack]
              },
              scope: [],
              version: :version

        attributes(
          :stack, :status, :version, :actual, :declared, :from, :kind, :resource
        )

        # Install stacks, and the stacks they depend on (stm.install)
        def install(**params, &)
          run_verb("stm.install", "stack", [], params, &)
        end

        # Print a stack's directory (stm.path)
        def path(**params, &)
          run_verb("stm.path", "stack", [], params, &)
        end
      end

      # The commits that touched its records, newest first (stm git history: its key commit)
      class GitHistory < ::Anfs::Model::Base
        model "stm.git.history",
              key: :commit,
              list: {
                method: "stm.git.history.list",
                filters: %w[
                  commit date author subject records versions was sha time trailers files
                ],
                options: %w[
                  repo rev trailer since until sort columns limit after offset name
                ]
              },
              show: {
                method: "stm.git.history.show",
                key: "commit",
                params: %w[repo yes commit]
              },
              scope: %w[repo],
              version: nil

        attributes(
          :author, :commit, :date, :files, :records, :sha, :subject, :time, :trailers, :versions,
          :was, :body
        )
      end
    end
  end
end
