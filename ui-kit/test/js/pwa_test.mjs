import { test } from "node:test"
import assert from "node:assert/strict"
import {
  badgeCount, browserLabel, busy, dirty, keyBytes, pushUnsupported, registerWorker, servedAnew, setBadge, subscriptionBody,
} from "../../public/pwa.js"

test("the badge: a whole number, else 0", () => {
  assert.equal(badgeCount(3), 3)
  assert.equal(badgeCount("12"), 12)
  for (const v of [0, -1, 1.5, "x", null, undefined]) assert.equal(badgeCount(v), 0)
})

test("the badge is set, cleared at 0, and nothing without the API", async () => {
  const calls = []
  const nav = { setAppBadge: async (n) => calls.push(["set", n]), clearAppBadge: async () => calls.push(["clear"]) }
  assert.equal(await setBadge(nav, 4), "set")
  assert.equal(await setBadge(nav, 0), "cleared")
  assert.deepEqual(calls, [["set", 4], ["clear"]])
  assert.equal(await setBadge({}, 4), "none")
  assert.equal(await setBadge(undefined, 4), "none")
  assert.equal(await setBadge({ setAppBadge: async () => { throw new Error("denied") } }, 2), "failed")
})

test("the worker is registered at the root in a secure context only", async () => {
  const asked = []
  const nav = { serviceWorker: { register: async (url, options) => { asked.push([url, options.scope]); return "reg" } } }
  assert.equal(await registerWorker(nav, { isSecureContext: true }), "reg")
  assert.deepEqual(asked, [["/sw.js", "/"]])
  assert.equal(await registerWorker(nav, { isSecureContext: false }), null)
  assert.equal(await registerWorker({}, { isSecureContext: true }), null)
  assert.equal(await registerWorker({ serviceWorker: { register: async () => { throw new Error("no") } } }, { isSecureContext: true }), null)
})

const field = (props) => ({ disabled: false, type: "text", tagName: "INPUT", value: "", defaultValue: "", ...props })
const option = (selected, defaultSelected) => ({ selected, defaultSelected })

test("a field is dirty when it holds what the page did not come with", () => {
  assert.equal(dirty(field({ value: "a" })), true)
  assert.equal(dirty(field({ value: "a", defaultValue: "a" })), false)
  assert.equal(dirty(field({ value: "a", disabled: true })), false)
  assert.equal(dirty(field({ type: "hidden", value: "x" })), false)
  assert.equal(dirty(field({ type: "checkbox", checked: true, defaultChecked: false })), true)
  assert.equal(dirty(field({ type: "radio", checked: true, defaultChecked: true })), false)
  assert.equal(dirty(field({ type: "file", files: [{}] })), true)
  assert.equal(dirty(field({ tagName: "TEXTAREA", type: "textarea", value: "note" })), true)
  // a select with none marked selected starts at its first option
  const select = (selectedIndex, options, multiple = false) => ({ tagName: "SELECT", type: multiple ? "select-multiple" : "select-one", selectedIndex, options, multiple })
  assert.equal(dirty(select(0, [option(true, false), option(false, false)])), false)
  assert.equal(dirty(select(1, [option(false, false), option(true, false)])), true)
  assert.equal(dirty(select(1, [option(false, false), option(true, true)])), false)
  assert.equal(dirty(select(-1, [option(false, false), option(true, true)], true)), false)
  assert.equal(dirty(select(-1, [option(true, false), option(true, true)], true)), true)
})

const doc = ({ fields = [], open = [], popover = false }) => ({
  querySelectorAll: (selector) => (selector.startsWith("input") ? fields : open),
  querySelector: () => (popover ? {} : null),
})

test("quiet unless a field holds input or a dialog is open", () => {
  assert.equal(busy(doc({})), null)
  assert.equal(busy(doc({ fields: [field({ value: "typed" })] })), "input")
  assert.equal(busy(doc({ open: [{ tagName: "DIALOG", open: true }] })), "dialog")
  assert.equal(busy(doc({ open: [{ tagName: "DIALOG", open: false }] })), null)
  assert.equal(busy(doc({ open: [{ tagName: "DIV", checkVisibility: () => true }] })), "dialog")
  assert.equal(busy(doc({ open: [{ tagName: "DIV", checkVisibility: () => false }] })), null)
  assert.equal(busy(doc({ popover: true })), "dialog")
  const old = { querySelectorAll: () => [], querySelector: () => { throw new SyntaxError(":popover-open") } }
  assert.equal(busy(old), null)
})

test("another process serves the app: a reload; the same, or nothing said, none", () => {
  assert.equal(servedAnew("a1", "b2"), true)
  assert.equal(servedAnew("a1", "a1"), false)
  assert.equal(servedAnew("a1", ""), false)
  assert.equal(servedAnew("", "b2"), false)
  assert.equal(servedAnew("a1", undefined), false)
})

test("a push key from base64url, and a subscription as the write takes it", () => {
  assert.deepEqual(Array.from(keyBytes("AQID_-8")), [1, 2, 3, 255, 239])
  const json = { endpoint: "https://web.push.apple.com/x", keys: { p256dh: "BA", auth: "AQ" } }
  assert.deepEqual(subscriptionBody(json, "Safari on iPhone"),
    { endpoint: "https://web.push.apple.com/x", p256dh: "BA", auth: "AQ", label: "Safari on iPhone" })
  assert.deepEqual(subscriptionBody(null, "x"), { endpoint: "", p256dh: "", auth: "", label: "x" })
})

test("a browser's label for the list", () => {
  const iphone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"
  const mac = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
  const linux = "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0"
  const safari = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15"
  assert.equal(browserLabel(iphone), "Safari on iPhone")
  assert.equal(browserLabel(mac), "Chrome on Mac")
  assert.equal(browserLabel(linux), "Firefox on Linux")
  assert.equal(browserLabel(safari), "Safari on Mac")
  assert.equal(browserLabel(""), "A browser on this device")
})

test("why a browser cannot be notified: not secure, no push, an iPhone's tab", () => {
  const win = { isSecureContext: true, PushManager: {}, Notification: {}, matchMedia: () => ({ matches: false }) }
  const nav = { serviceWorker: {}, userAgent: "Chrome" }
  assert.equal(pushUnsupported(win, nav), null)
  assert.match(pushUnsupported({ ...win, isSecureContext: false }, nav), /HTTPS/)
  const tab = { isSecureContext: true, matchMedia: () => ({ matches: false }) }
  assert.match(pushUnsupported(tab, { userAgent: "iPhone", serviceWorker: {} }), /Home Screen/)
  assert.match(pushUnsupported(tab, { userAgent: "Firefox" }), /cannot receive/)
})
