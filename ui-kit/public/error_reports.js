// The browser's errors to the ui's own endpoint (nzcppj0ro0), which sends them to GlitchTip with
// the server's Sentry (Anfs::ErrorReports.browser): a diagram that did not draw (the diagram
// controller), and the page's uncaught errors (window's error and unhandledrejection). No DSN and
// no script of another site here: a page the server reports for has <meta name="anfs-error-reports">
// (its content the endpoint, data-version the ui kit's), and without it nothing is sent. Sent with
// the session's CSRF token, at most MAX_PER_PAGE a page (a Turbo visit is a new page), the same
// error once. What is sent: the kind, the error's first line, where (a diagram's line and column,
// a script's path, line and column, its stack cut short), the page's path (never its query) and the
// ui kit's version; never a document's text. A report that fails is dropped, never reported.

import { failureAt, failureReason } from "./diagram.js"

export const MAX_PER_PAGE = 5
export const STACK = 2000

// The endpoint and the ui kit's version from the page's meta, or null (reports are off)
export function endpointOf(doc) {
  const meta = doc?.querySelector?.('meta[name="anfs-error-reports"]')
  const url = meta?.getAttribute("content")
  return url ? { url, version: meta.dataset?.version || "" } : null
}

// What a diagram that did not draw reports
export function diagramReport(error, { page }) {
  const { line, column } = failureAt(error)
  return { kind: "diagram", message: failureReason(error) || "Diagram not drawn", line, column, page }
}

// What an uncaught error (an ErrorEvent) reports; null for one the page cannot see into (another
// origin's script: "Script error.", no file) or from a script not the ui's (an extension's)
export function scriptReport(event, { page, origin }) {
  const source = sameOriginPath(event?.filename, origin)
  if (source === null) return null
  const error = event?.error
  const message = firstLine(error?.message ?? event?.message)
  if (!message) return null
  return { kind: "script", message, source, line: event?.lineno || null, column: event?.colno || null,
    stack: cut(error?.stack), page }
}

// What an unhandled rejection reports (its reason: an Error, or what was thrown)
export function rejectionReport(reason, { page }) {
  const message = firstLine(reason?.message ?? reason)
  if (!message) return null
  return { kind: "promise", message, stack: cut(reason?.stack), page }
}

// A report function: each report sent once (its kind and message), at most max of them until
// reset (a new page); true when sent
export function reporter({ send, max = MAX_PER_PAGE }) {
  let count = 0
  let seen = new Set()
  const report = (body) => {
    if (!body) return false
    const key = `${body.kind}\n${body.message}`
    if (seen.has(key) || count >= max) return false
    seen.add(key)
    count += 1
    send(body)
    return true
  }
  report.reset = () => {
    count = 0
    seen = new Set()
  }
  return report
}

// The page's reporter (install's), for the controllers: nothing while it is off
let active = null
export function report(body) {
  return active ? active(body) : false
}

// Reports are on when the page's meta says where to: the listeners on window, the count again at
// each Turbo visit. The reporter, or null
export function install(doc = document, win = window) {
  const where = endpointOf(doc)
  if (!where) return null
  const send = (body) => post(where.url, { ...body, version: where.version }, { doc, win })
  active = reporter({ send })
  const page = () => win.location.pathname
  win.addEventListener("error", (event) => active(scriptReport(event, { page: page(), origin: win.location.origin })))
  win.addEventListener("unhandledrejection", (event) => active(rejectionReport(event.reason, { page: page() })))
  doc.addEventListener("turbo:load", () => active.reset())
  return active
}

// Sent and forgotten: keepalive (a report survives the page going), a failure swallowed
export function post(url, body, { doc = document, win = window } = {}) {
  const token = doc.querySelector('meta[name="csrf-token"]')?.content || ""
  try {
    return win.fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json", "x-csrf-token": token },
      body: JSON.stringify(body),
      credentials: "same-origin",
      keepalive: true,
    }).catch(() => null)
  } catch {
    return Promise.resolve(null)
  }
}

function firstLine(value) {
  const line = String(value ?? "").split("\n").find((l) => l.trim() !== "")?.trim() ?? ""
  return line.length > 300 ? `${line.slice(0, 299)}…` : line
}

function cut(stack) {
  if (!stack) return null
  const text = String(stack)
  return text.length > STACK ? text.slice(0, STACK) : text
}

// A script's URL as this origin's path; null for another origin's, or none given ("Script error.":
// another origin's, which says nothing)
function sameOriginPath(filename, origin) {
  if (!filename) return null
  try {
    const url = new URL(filename, origin)
    return url.origin === origin ? url.pathname : null
  } catch {
    return null
  }
}
