import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

// public/sw.js is a classic script: run in a context of its own, its functions are that context's
// (outside a service worker it adds no listener)
const context = vm.createContext({ URL })
vm.runInContext(readFileSync(new URL("../../public/sw.js", import.meta.url), "utf8"), context)
const { hashedAsset, safeLink, notice, route } = context
const origin = "https://box.tail.ts.net"

test("keeps only the assets by content", () => {
  assert.equal(hashedAsset(new URL(`${origin}/app.js?v=7b35b99747`)), true)
  assert.equal(hashedAsset(new URL(`${origin}/tailwind.css?v=1766543210`)), true)
  assert.equal(hashedAsset(new URL(`${origin}/app.js`)), false)
  assert.equal(hashedAsset(new URL(`${origin}/admin/items?v=abcdef0123&page=2`)), false)
  assert.equal(hashedAsset(new URL(`${origin}/updates?v=abcdef0123`)), false)
})

const request = (url, mode = "cors", method = "GET") => ({ url, mode, method })

test("a page from the host, else the offline page; an asset from the cache; the rest untouched", () => {
  assert.equal(route(request(`${origin}/admin`, "navigate"), origin), "page")
  assert.equal(route(request(`${origin}/app.js?v=7b35b99747`), origin), "asset")
  assert.equal(route(request(`${origin}/offline.css`), origin), "shell")
  assert.equal(route(request(`${origin}/updates?show=overview`), origin), null)
  assert.equal(route(request(`${origin}/admin/items/waiting`), origin), null)
  assert.equal(route(request(`${origin}/app.js?v=7b35b99747`, "cors", "POST"), origin), null)
  assert.equal(route(request("https://cdn.example.com/x.js?v=7b35b99747"), origin), null)
})

test("a notification opens a path of this origin, nothing else", () => {
  assert.equal(safeLink("/admin/items/waiting", origin), "/admin/items/waiting")
  assert.equal(safeLink("/anfs/items/anfs-k8nhl?x=1#q", origin), "/anfs/items/anfs-k8nhl?x=1#q")
  for (const bad of ["//evil.example/x", "https://evil.example/", "javascript:alert(1)", "", null, 3, "items"]) {
    assert.equal(safeLink(bad, origin), "/")
  }
})

test("a push's title and link; a default title", () => {
  assert.deepEqual({ ...notice({ title: "anfs: 2 approvals waiting", link: "/admin" }, origin) },
    { title: "anfs: 2 approvals waiting", link: "/admin" })
  assert.deepEqual({ ...notice({}, origin) }, { title: "anfs", link: "/" })
  assert.equal(notice({ title: "x".repeat(500) }, origin).title.length, 200)
})
