import { test } from "node:test"
import assert from "node:assert/strict"
import { execFile } from "node:child_process"
import { mkdtemp, writeFile } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { diagramBlocks, diagramOptions, diagramTheme, failureAt, failureNote, failureReason } from "../../public/diagram.js"

const classes = (...names) => ({ contains: (name) => names.includes(name) })

test("the theme is the page's: .dark or .light on <html>, else the system's", () => {
  assert.equal(diagramTheme({ classes: classes("dark"), prefersDark: false }), "dark")
  assert.equal(diagramTheme({ classes: classes("light"), prefersDark: true }), "default")
  assert.equal(diagramTheme({ classes: classes(), prefersDark: true }), "dark")
  assert.equal(diagramTheme({ classes: classes(), prefersDark: false }), "default")
})

test("mermaid draws strictly, only when asked, in the theme", () => {
  assert.deepEqual(diagramOptions("dark"), { startOnLoad: false, securityLevel: "strict", theme: "dark" })
})

test("a diagram that does not draw says why, in a line", () => {
  assert.equal(failureNote(new Error("Error at line 2, column 8: Expected a node id\n2 |  A -->\n  ^")),
    "Diagram not drawn: Error at line 2, column 8: Expected a node id")
  assert.equal(failureNote(new Error("")), "Diagram not drawn")
  assert.equal(failureNote(new Error("x".repeat(300))).length, "Diagram not drawn: ".length + 160)
})

// mermaid's parse error, as it throws one
const parseError = () => Object.assign(new Error("Error at line 3, column 15: Expected a participant id, got `<x>`\n3 |   participant <x>"), { line: 3, column: 15 })

test("a failure says where: mermaid's line and column, else its message's", () => {
  assert.deepEqual(failureAt(parseError()), { line: 3, column: 15 })
  assert.deepEqual(failureAt(new Error("Parse error on line 7:\n...")), { line: 7, column: null })
  assert.deepEqual(failureAt(new Error("Error at line 21, column 45: x")), { line: 21, column: 45 })
  assert.deepEqual(failureAt(new Error("No diagram type detected")), { line: null, column: null })
})

test("a failure's reason is its first line without where, so one mistake is one issue", () => {
  assert.equal(failureReason(parseError()), "Expected a participant id, got `<x>`")
  assert.equal(failureReason(new Error("No diagram type detected\nmore")), "No diagram type detected")
  assert.equal(failureReason(new Error("x".repeat(400))).length, 300)
})

test("the mermaid fences of a text, as the ui draws them: their first line and source", () => {
  const text = ["# T", "", "```mermaid", "graph TD", "  A-->B", "```", "", "```ruby", "```mermaid", "```",
    "- a list", "  ~~~~ Mermaid", "  sequenceDiagram", "    A->>B: hi", "  ~~~~", "````mermaid", "open"].join("\n")
  assert.deepEqual(diagramBlocks(text), [
    { line: 4, source: "graph TD\n  A-->B" },
    { line: 13, source: "sequenceDiagram\n  A->>B: hi" },
    { line: 17, source: "open" },
  ])
  assert.deepEqual(diagramBlocks("no fences\n"), [])
})

test("bin/diagram-check parses each diagram with the vendored mermaid: a line per one that does not", async () => {
  const dir = await mkdtemp(join(tmpdir(), "diagram-check-"))
  const good = join(dir, "good.md")
  const bad = join(dir, "bad.md")
  await writeFile(good, "```mermaid\ngraph TD\n  A-->B\n```\n")
  await writeFile(bad, "# Bad\n\n```mermaid\nsequenceDiagram\n  A->>B: hi\n  participant <x>\n```\n")
  const bin = fileURLToPath(new URL("../../bin/diagram-check", import.meta.url))
  const run = (...files) => new Promise((resolve) => {
    execFile(process.execPath, [bin, ...files], (error, stdout) => resolve({ code: error ? error.code : 0, stdout }))
  })
  assert.deepEqual(await run(good), { code: 0, stdout: "" })
  const { code, stdout } = await run(good, bad)
  assert.equal(code, 1)
  const [file, line, column, reason] = stdout.trimEnd().split("\t")
  assert.deepEqual([file, line, column], [bad, "6", "15"])
  assert.match(reason, /^Expected a participant id/)
  assert.equal((await run(join(dir, "missing.md"))).code, 2)
})
