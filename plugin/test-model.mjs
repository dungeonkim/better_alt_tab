import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const dir = path.dirname(fileURLToPath(import.meta.url))
const src = fs.readFileSync(path.join(dir, "SwitcherModel.js"), "utf8")
const ctx = {}
vm.createContext(ctx)
vm.runInContext(src, ctx)

// Address normalization and validation
assert.equal(ctx.normalizeAddress("0x00bcca3e43c4c0"), "bcca3e43c4c0")
assert.equal(ctx.normalizeAddress("BCCA3E43C4C0"), "bcca3e43c4c0")
assert.equal(ctx.isValidHexAddress("0xbcca3e43c4c0"), true)
assert.equal(ctx.isValidHexAddress("bcca3e43c4c0"), true)
assert.equal(ctx.isValidHexAddress("0x1234'; os.execute('evil')"), false)
assert.equal(ctx.toSafeHyprAddress("BCCA12"), "0xbcca12")
assert.equal(ctx.toSafeHyprAddress("bad-addr"), "")

// Payload parsing & markup-safe plain string clamping
const sample = JSON.stringify({
  seq: 7,
  visible: true,
  monitorName: "eDP-1",
  originWorkspaceId: 7,
  originAddress: "0xabc1",
  selectedWorkspaceId: 2,
  selectedAddress: "0xabc2",
  selectedTitle: "<img src=x onerror=1>\nTerminal",
  selectedClass: "foot",
  cardWidth: 220,
  cardHeight: 136,
  rows: [
    {
      groups: [
        {
          workspaceId: 1,
          workspaceName: "1",
          isCurrent: false,
          isSelected: false,
          windows: [
            {
              address: "0xabc0",
              class: "google-chrome",
              title: "Browser",
              workspaceId: 1,
              width: 1400,
              height: 820,
              isOrigin: false,
              isSelected: false
            }
          ]
        },
        {
          workspaceId: 2,
          workspaceName: "2",
          isCurrent: false,
          isSelected: true,
          windows: [
            {
              address: "0xabc2",
              class: "foot",
              title: "Terminal",
              workspaceId: 2,
              width: 1400,
              height: 820,
              isOrigin: false,
              isSelected: true
            }
          ]
        }
      ]
    },
    {
      groups: [
        {
          workspaceId: 7,
          workspaceName: "7",
          isCurrent: true,
          isSelected: false,
          windows: [
            {
              address: "0xabc1",
              class: "com.anthropic.Claude",
              title: "Claude",
              workspaceId: 7,
              width: 1400,
              height: 820,
              isOrigin: true,
              isSelected: false
            }
          ]
        }
      ]
    }
  ],
  workspaces: [
    { id: 1, name: "1", count: 1, isCurrent: false, isSelected: false },
    { id: 2, name: "2", count: 1, isCurrent: false, isSelected: true },
    { id: 7, name: "7", count: 1, isCurrent: true, isSelected: false }
  ]
})

const parsed = ctx.parseStatePayload(sample)
assert.equal(parsed.seq, 7)
assert.equal(parsed.visible, true)
assert.equal(parsed.rows.length, 2)
assert.equal(parsed.selectedTitle, "<img src=x onerror=1> Terminal")
assert.equal(ctx.findSelectedWindow(parsed).windowClass, "foot")
assert.equal(ctx.findSelectedRowIndex(parsed.rows, parsed.selectedNormAddress, 2), 0)
assert.equal(ctx.findSelectedRowIndex(parsed.rows, "abc1", 7), 1)
assert.equal(ctx.findSelectedRowIndex(parsed.rows, "", 7), 1)

// Reject invalid JSON & malicious addresses
assert.equal(ctx.parseStatePayload("{broken"), null)
const badWin = ctx.parseStatePayload(JSON.stringify({
  seq: 1,
  visible: true,
  rows: [{ groups: [{ workspaceId: 1, windows: [{ address: "'; drop --", title: "x" }] }] }]
}))
assert.equal(badWin.rows[0].groups[0].windows.length, 0)
assert.equal(badWin.rows[0].groups[0].isEmpty, true)

// Preview aspect calculation
const wide = ctx.computePreviewSize(2880, 1800, 200, 120)
assert.equal(wide.height, 120)
assert.equal(wide.width, 192)
const tall = ctx.computePreviewSize(600, 1200, 200, 120)
assert.equal(tall.height, 120)
assert.equal(tall.width, 66)

console.log("All SwitcherModel tests passed!")
