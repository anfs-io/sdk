// What the diagram controller decides (tested under node, test/js/diagram_test.mjs): mermaid's
// theme for the page's, and what a diagram that cannot be drawn says.

// The ui's theme is .dark or .light on <html> (the nav's toggle), else the system's
export function diagramTheme({ classes, prefersDark }) {
  if (classes.contains("dark")) return "dark"
  if (classes.contains("light")) return "default"
  return prefersDark ? "dark" : "default"
}

// mermaid's options: its strict security (the default, said here), nothing started on load (the
// controller draws), the page's theme
export function diagramOptions(theme) {
  return { startOnLoad: false, securityLevel: "strict", theme }
}

// The note over a source that did not draw: the error's first line, short
export function failureNote(error) {
  const line = String(error?.message ?? error ?? "").split("\n").find((l) => l.trim() !== "")?.trim() ?? ""
  const reason = line.length > 160 ? `${line.slice(0, 159)}…` : line
  return reason ? `Diagram not drawn: ${reason}` : "Diagram not drawn"
}

// Where in its source a diagram failed: mermaid's parse error carries line and column (1-based);
// else its message's "Error at line N, column M", else none
export function failureAt(error) {
  const line = Number(error?.line)
  const column = Number(error?.column)
  if (Number.isInteger(line) && line > 0) return { line, column: Number.isInteger(column) && column > 0 ? column : null }
  const found = /\bline (\d+)(?:, column (\d+))?/i.exec(String(error?.message ?? error ?? ""))
  return found ? { line: Number(found[1]), column: found[2] ? Number(found[2]) : null } : { line: null, column: null }
}

// What went wrong, without where: the error's first line, its "Error at line N, column M: " taken
// off (so the same mistake anywhere is one issue), short
export function failureReason(error) {
  const line = String(error?.message ?? error ?? "").split("\n").find((l) => l.trim() !== "")?.trim() ?? ""
  const reason = line.replace(/^(?:Parse )?Error at line \d+(?:, column \d+)?:\s*/i, "")
  return reason.length > 300 ? `${reason.slice(0, 299)}…` : reason
}

// The ```mermaid fences of a markdown text, as Views::Markdown makes them diagrams (a GFM fence of
// ``` or ~~~ (indented too: one in a list), its info string mermaid, any case; closed by a fence of its own character, as long
// or longer; one left open runs to the end): each { line (the source's first line in the text,
// 1-based), source (its lines, the opening fence's indent taken off) }
export function diagramBlocks(text) {
  const lines = String(text ?? "").split(/\r?\n/)
  const blocks = []
  let open = null
  let fence = null
  lines.forEach((raw, i) => {
    if (fence) {
      const close = /^ *(`{3,}|~{3,})\s*$/.exec(raw)
      if (close && close[1][0] === fence.mark[0] && close[1].length >= fence.mark.length) {
        if (open) blocks.push({ line: open.line, source: open.body.join("\n") })
        open = fence = null
      } else if (open) {
        open.body.push(raw.slice(Math.min(fence.indent, raw.length - raw.trimStart().length)))
      }
      return
    }
    const start = /^( *)(`{3,}|~{3,})\s*([^`\s]*)/.exec(raw)
    if (!start) return
    fence = { indent: start[1].length, mark: start[2] }
    if (start[3].toLowerCase() === "mermaid") open = { line: i + 2, body: [] }
  })
  if (open) blocks.push({ line: open.line, source: open.body.join("\n") })
  return blocks
}
