import { test } from "node:test"
import assert from "node:assert/strict"
import { nextRow, opensJump, searchHref } from "../../public/jump.js"

test("⌘K or Ctrl+K opens Search or jump to; another key or modifier does not", () => {
  const key = { key: "k", metaKey: true, ctrlKey: false, altKey: false, shiftKey: false }
  assert.equal(opensJump(key), true)
  assert.equal(opensJump({ ...key, metaKey: false, ctrlKey: true }), true)
  assert.equal(opensJump({ ...key, key: "K" }), true)
  for (const change of [{ metaKey: false }, { shiftKey: true }, { altKey: true }, { key: "j" }]) {
    assert.equal(opensJump({ ...key, ...change }), false)
  }
})

test("the next row wraps; none chosen starts at an end; no rows, none", () => {
  assert.equal(nextRow(-1, 3, 1), 0)
  assert.equal(nextRow(-1, 3, -1), 2)
  assert.equal(nextRow(2, 3, 1), 0)
  assert.equal(nextRow(0, 3, -1), 2)
  assert.equal(nextRow(1, 3, 1), 2)
  assert.equal(nextRow(-1, 0, 1), -1)
})

test("the search's address: the words as q, the path's own kept", () => {
  assert.equal(searchHref("/anfs/technical/docs/search", "graph map"), "/anfs/technical/docs/search?q=graph+map")
  assert.equal(searchHref("/docs/search?repo=x", "a&b"), "/docs/search?repo=x&q=a%26b")
})
