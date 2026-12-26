# anfs SDKs

Clients of anfs's toolkit API (`anfs rpc`: JSON-RPC 2.0, a request per line), so a program
uses anfs's tools as methods rather than the wire. One schema, exported from anfs itself
(`rpc.discover`, an OpenRPC document); one generator; a hand-written runtime per language.

| Directory | What |
| --- | --- |
| `schema/anfs.openrpc.json` | the API's methods as the installed anfs serves them |
| `generator/` | the generator and its ERB templates, one directory per language |
| `ruby/` | the gem `anfs-sdk`: [ruby/README.md](ruby/README.md) |
| `model/` | the gem `anfs-model`: ActiveModel models over it, generated too: [model/README.md](model/README.md) |

Python and TypeScript come later, from the same schema and generator.

## Methods

A method is a tool's command, by its full name: `pmm image list` is `pmm.image.list`, `wim list`
(the item noun implied) is `wim.item.list`, so what you know of the commands, their help and their errors carries over.
Each language's SDK groups the methods by tool and command group. A method's result is
declared in the schema (a list's columns, a detail's keys), and the SDK returns it typed, with
those fields; a method with no declaration (`result` open) returns the JSON as it is.

## Regenerating

```sh
bin/export-schema    # schema/anfs.openrpc.json, from the installed anfs's rpc.discover
bin/generate         # each language's stubs, from the schema
```

## Stability and compatibility

Every method is `stable` or `experimental`, as anfs says it (`rpc.discover`'s
`x-anfs-stability`; a tool's command declared `cli_cmd --stable` is stable). **Every method is
experimental for now**; one is promoted as it settles.

- **Experimental**: its name, params or result may change, or it may go, in any release,
  without a note.
- **Stable**: before 1.0, it changes incompatibly only with a release note that says what
  changed and what to do. From 1.0, semver: an incompatible change only in a major release.
- Compatible in any release: a new method, a new optional param, a new field in a result.

The policy is anfs's (core AGENTS.md, "The toolkit API").

## Versions

Each SDK is released with anfs, at anfs's version, and checks before its first call that the
anfs it reached has the MAJOR.MINOR of the schema it was generated from. Each language's README
says how.
