import { test } from "node:test"
import assert from "node:assert/strict"
import { failure, answerOf, STALE, UNREACHABLE, MAX } from "../../public/write_errors.js"

const plain = "text/plain; charset=utf-8"

test("a page out of date says so with its Reload: the anfs-reload header, or an empty 403", () => {
  assert.deepEqual(failure({ status: 403, reload: true, type: plain, text: STALE }), { message: STALE, reload: true })
  assert.deepEqual(failure({ status: 403, reload: false, type: "text/html", text: "" }), { message: STALE, reload: true })
  assert.deepEqual(failure({ status: 403, reload: true, type: "", text: "" }), { message: STALE, reload: true })
})

test("another refusal says its own words, without a Reload", () => {
  const words = "Changes cannot be made from here: only from this computer."
  assert.deepEqual(failure({ status: 403, type: plain, text: words }), { message: words, reload: false })
  assert.deepEqual(failure({ status: 422, type: plain, text: " Not accepted. \n" }), { message: "Not accepted.", reload: false })
  assert.deepEqual(failure({ status: 400, type: "application/json", text: '{"error":"No endpoint."}' }),
    { message: "No endpoint.", reload: false })
})

test("an answer with no words says its status", () => {
  assert.match(failure({ status: 500, type: "", text: "" }).message, /went wrong in the ui \(500\)/)
  assert.match(failure({ status: 409, type: "application/json", text: "{}" }).message, /answered 409/)
})

test("a request that never reached the ui says so", () => {
  assert.deepEqual(failure(null), { message: UNREACHABLE, reload: false })
  assert.deepEqual(failure({ status: 0 }), { message: UNREACHABLE, reload: false })
})

test("leaves an HTML answer to Turbo, which draws it", () => {
  assert.equal(failure({ status: 422, type: "text/html; charset=utf-8", text: "<form>…</form>" }), null)
})

test("cuts a long answer", () => {
  const said = failure({ status: 500, type: plain, text: "x".repeat(MAX * 2) }).message
  assert.equal(said.length, MAX)
  assert.ok(said.endsWith("…"))
})

test("reads Turbo's answer: its status, the reload header, its type and body", async () => {
  const headers = new Headers({ "anfs-reload": "1", "content-type": plain })
  const detail = { fetchResponse: { statusCode: 403, response: { headers }, responseText: Promise.resolve(STALE) } }
  assert.deepEqual(await answerOf(detail), { status: 403, reload: true, type: plain, text: STALE })
  assert.equal(await answerOf({ error: new Error("offline") }), null)
})
