# anfs SDKs: how this repo works

The SDKs of anfs's toolkit API (anfs-io/docs item anfs-73dj6). The API is core's (core
AGENTS.md "The toolkit API (anfs rpc)"): this repo follows it, never the reverse. Nothing here
names a stack tool.

## The pieces

- `schema/anfs.openrpc.json`: `bin/export-schema` asks the installed `anfs rpc --grant read` for
  `rpc.discover` and keeps the methods of core's tools (`x-anfs-source` `anfs/kernel`, as core
  names it with its `x-anfs-tool` and `x-anfs-package`; `--source` or `ANFS_SDK_SOURCES` names
  others; a tool no package installed, the distro's anfs and ppm, has no source and counts as the
  first one's) and their tools' `x-anfs-tools` entries (summaries: the classes' docs), keys sorted.
  Never edit it by hand.
- `generator/`: `lib/anfs_sdk_generator.rb` reads the schema into tools, groups and methods
  (no language in it); `lib/anfs_sdk_generator/<language>.rb` names things and renders
  `templates/<language>/*.erb`. `bin/generate [language] [--out DIR]`.
- `ruby/`: the gem `anfs-sdk`. `lib/anfs/sdk/` is the runtime, written by hand (client,
  transports and their interface, requests built unsent, errors, output, tool, `result.rb`: the
  typed results the generated methods return, one `Result.define` per method whose schema
  `result` is declared; `fake.rb`, the
  public in-process transport for tests, loaded only by `require "anfs/sdk/fake"`); `lib/anfs/sdk/generated/` is generated and checked in:
  never edit it, change a template or the schema and run `bin/generate`.

- `model/`: the gem `anfs-model` (anfs-sbfx0): `lib/anfs/model/` its runtime by hand (Base,
  Relation, the overrides; a store's schema classes, built at load from dsm's schemas: `schemas.rb`,
  `catalog.rb`, `registry.rb`, `quire/`), `lib/anfs/model/generated/` generated from the schema
  (`generator/lib/anfs_sdk_generator/model.rb`, `templates/model/`) and checked in. Its bundle is
  the machine's gems (`bundle install --local`): activemodel and the SDK at `../ruby`.

## When core's API changes

```sh
bin/export-schema && bin/generate        # then review the diff of schema/ and generated/
cd ruby && bundle exec rake              # Minitest, then RuboCop (bin/ and generator/ too)
cd model && bundle exec rake             # the models' tests, then RuboCop
```

## Tests (Minitest)

`cd ruby && bundle exec rake test`. Ruby from mise (`mise.toml`), gems in `ruby/vendor/bundle`
(`ruby/.bundle/config`): `bundle install` there, nothing installed by hand.

- `client_test.rb`, `tools_test.rb`: against `test/support/fake-anfs-rpc`, a fake `anfs rpc`
  speaking the protocol, over a pipe and over a socket as core's per-connection one (a process
  per connection), and a concurrent fake server as anfsd's (`concurrent_socket`: requests in
  flight at once on one kept connection).
- `result_test.rb`: typed results (fields, nesting, extras tolerated, open results as they are).
- `request_test.rb`, `fake_test.rb`: requests built unsent; a client given a transport, and
  `Transport::Fake`.
- `cache_test.rb`: `Cache` (kept, stale while read again, cleared) and a client's cached reads;
  `Stale` and field errors.
- `version_test.rb`: the client's version check (the contract's rule, `Compatibility`; core
  AGENTS.md, "The toolkit API"), over `Transport::Fake`. The pipe and socket tests run without
  it (`version_check: false`).
- `drift_test.rb`: the stubs are what the schema generates (always), and the schema is the
  installed anfs's discover output (only with an anfs installed).
- `live_test.rb`: the installed `anfs rpc` under the read grant, read-only methods only (and a
  write that must be refused, as a dry run).

`ANFS_SDK_LIVE=0` skips the tests that need an installed anfs (CI has none); they skip
themselves when there is none.

## Releases

In lockstep with anfs: `ruby/lib/anfs/sdk/version.rb`'s `VERSION` is core's
`releases/anfs/release.yml` version (the gem's is the same with `.` for `-`), and the schema's
`info.version` must equal it (`tools_test.rb`). The SDK is to become a part of anfs's release
(after runtime, before core; core pinning it for its ui); publishing (trusted publishing to
rubygems.org) is a vrm plugin's, not this repo's. Until then: no tags, no pushes by agents.

## Commits

Trailers: `Dsm-Item: anfs-73dj6` (or the item the change is for), and the session's
`Co-Authored-By:`.
