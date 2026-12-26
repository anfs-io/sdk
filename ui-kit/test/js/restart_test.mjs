import { test } from "node:test"
import assert from "node:assert/strict"
import { step } from "../../public/restart.js"

test("reloads once another process answers, or this one's restart is no longer running", () => {
  assert.equal(step({ boot: "b2", status: "running" }, "b1", 500, 60), "reload")
  assert.equal(step({ boot: "b1", status: "failed" }, "b1", 500, 60), "reload")
  assert.equal(step({ boot: "b1", status: null }, "b1", 500, 60), "reload")
  assert.equal(step({ boot: "b2", status: "running" }, "b1", 120_000, 60), "reload")
})

test("waits while this process still runs the restart, or none answers", () => {
  assert.equal(step({ boot: "b1", status: "running" }, "b1", 500, 60), "wait")
  assert.equal(step(null, "b1", 59_000, 60), "wait")
})

test("is late once wait seconds have passed, and keeps asking", () => {
  assert.equal(step(null, "b1", 61_000, 60), "late")
  assert.equal(step({ boot: "b1", status: "running" }, "b1", 181_000, 180), "late")
})
