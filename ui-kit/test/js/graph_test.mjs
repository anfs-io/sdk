import { test } from "node:test"
import assert from "node:assert/strict"
import { lit, pathOf, peekLink, peeks, withParam } from "../../public/graph.js"

test("a card's path: itself, its ancestors and its descendants", () => {
  assert.deepEqual([...pathOf({ id: "b", up: "a", down: "d e" })], ["b", "a", "d", "e"])
  assert.deepEqual([...pathOf({ id: "a", up: "", down: undefined })], ["a"])
})

test("an edge is lit when both its ends are on the path", () => {
  const path = new Set(["a", "b"])
  assert.equal(lit(path, "a", "b"), true)
  assert.equal(lit(path, "a", "c"), false)
})

test("one parameter set or taken away, the rest kept in its order", () => {
  assert.equal(withParam("http://h/items/graph?unit=ui", "at", "anfs-1"), "/items/graph?unit=ui&at=anfs-1")
  assert.equal(withParam("http://h/items/graph?at=x&unit=ui", "at", "y"), "/items/graph?at=y&unit=ui")
  assert.equal(withParam("http://h/items?item=a&state=ready", "item", null), "/items?state=ready")
  assert.equal(withParam("http://h/items?item=a", "item", null), "/items")
})

test("a plain primary click peeks; a modifier, another button or a handled click does not", () => {
  const click = { button: 0, metaKey: false, ctrlKey: false, shiftKey: false, altKey: false, defaultPrevented: false }
  assert.equal(peeks(click), true)
  for (const change of [{ metaKey: true }, { ctrlKey: true }, { shiftKey: true }, { button: 1 }, { defaultPrevented: true }]) {
    assert.equal(peeks({ ...click, ...change }), false)
  }
})

test("a peek's link, or what is inside one, is never prefetched; any other link is", () => {
  const link = { closest: (selector) => (selector === "a[data-peek]" ? link : null) }
  const inside = { closest: (selector) => (selector === "a[data-peek]" ? link : null) }
  const plain = { closest: () => null }
  assert.equal(peekLink(link), true)
  assert.equal(peekLink(inside), true)
  assert.equal(peekLink(plain), false)
  assert.equal(peekLink(null), false)
})
