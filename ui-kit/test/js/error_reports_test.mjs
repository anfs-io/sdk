import { test } from "node:test"
import assert from "node:assert/strict"
import { diagramReport, endpointOf, post, rejectionReport, reporter, scriptReport, MAX_PER_PAGE } from "../../public/error_reports.js"

const origin = "http://127.0.0.1:9292"
const page = "/anfs/technical/docs/abc"

test("reports are on when the page's meta says where to", () => {
  const meta = { getAttribute: () => "/admin/telemetry/errors", dataset: { version: "0.1.0" } }
  assert.deepEqual(endpointOf({ querySelector: () => meta }), { url: "/admin/telemetry/errors", version: "0.1.0" })
  assert.equal(endpointOf({ querySelector: () => null }), null)
})

test("a diagram reports its reason and where, never its source", () => {
  const error = Object.assign(new Error("Error at line 3, column 15: Expected a participant id\n3 |   participant <x>"),
    { line: 3, column: 15 })
  assert.deepEqual(diagramReport(error, { page }),
    { kind: "diagram", message: "Expected a participant id", line: 3, column: 15, page })
})

test("an uncaught error of the ui's own scripts reports; another origin's does not", () => {
  const error = new Error("boom")
  const event = { error, message: "Uncaught Error: boom", filename: `${origin}/app-abc.js?x=1`, lineno: 4, colno: 9 }
  const said = scriptReport(event, { page, origin })
  assert.equal(said.kind, "script")
  assert.equal(said.message, "boom")
  assert.equal(said.source, "/app-abc.js")
  assert.deepEqual([said.line, said.column, said.page], [4, 9, page])
  assert.match(said.stack, /boom/)
  assert.equal(scriptReport({ message: "Script error.", filename: "" }, { page, origin }), null)
  assert.equal(scriptReport({ ...event, filename: "chrome-extension://x/y.js" }, { page, origin }), null)
})

test("an unhandled rejection reports its reason", () => {
  assert.equal(rejectionReport(new TypeError("no"), { page }).message, "no")
  assert.equal(rejectionReport("plain", { page }).stack, null)
  assert.equal(rejectionReport(undefined, { page }), null)
})

test("at most MAX_PER_PAGE a page, the same error once; a new page counts again", () => {
  const sent = []
  const report = reporter({ send: (body) => sent.push(body) })
  assert.equal(report({ kind: "script", message: "a" }), true)
  assert.equal(report({ kind: "script", message: "a" }), false)
  for (let i = 0; i < 10; i++) report({ kind: "script", message: `m${i}` })
  assert.equal(sent.length, MAX_PER_PAGE)
  assert.equal(report(null), false)
  report.reset()
  assert.equal(report({ kind: "script", message: "a" }), true)
})

test("a report is posted with the session's token, and a failure is swallowed", async () => {
  const calls = []
  const doc = { querySelector: () => ({ content: "tok" }) }
  const win = { fetch: (url, init) => { calls.push([url, init]); return Promise.reject(new Error("down")) } }
  assert.equal(await post("/admin/telemetry/errors", { kind: "script" }, { doc, win }), null)
  const [url, init] = calls[0]
  assert.equal(url, "/admin/telemetry/errors")
  assert.equal(init.method, "POST")
  assert.equal(init.headers["x-csrf-token"], "tok")
  assert.equal(init.keepalive, true)
  assert.deepEqual(JSON.parse(init.body), { kind: "script" })
  const throwing = { fetch: () => { throw new Error("no fetch") } }
  assert.equal(await post("/x", {}, { doc, win: throwing }), null)
})
