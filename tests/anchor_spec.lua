-- Unit tests for the pure re-anchoring logic. These need no buffer, no git,
-- and no filesystem: anchor.find_snippet works on plain line arrays, and
-- anchor.classify works against an in-memory store loaded from a temp dir.

local anchor = require("codediff_review.anchor")
local store = require("codediff_review.store")

local function fresh_tmpdir()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
end

local GIT_ROOT = "/fake/repo/root"

describe("codediff_review.anchor.find_snippet", function()
    it("matches at the stored start when nothing moved", function()
        local lines = { "a", "b", "local x = 1", "local y = 2", "e" }
        local range = anchor.find_snippet(lines, "local x = 1\nlocal y = 2", { start = 3, ["end"] = 4 })
        assert.are.same({ start = 3, ["end"] = 4 }, range)
    end)

    it("finds the snippet when it moved down", function()
        local lines = { "new", "new", "new", "local x = 1", "local y = 2" }
        local range = anchor.find_snippet(lines, "local x = 1\nlocal y = 2", { start = 1, ["end"] = 2 })
        assert.are.same({ start = 4, ["end"] = 5 }, range)
    end)

    it("prefers the occurrence closest to the stored range", function()
        local lines = { "dup", "x", "dup", "x", "dup" }
        -- "dup" occurs at 1, 3, 5; stored start 4 -> nearest is 5 (dist 1) vs 3 (dist 1)
        -- tie breaks to the first-seen nearest; assert it is one of the valid dups.
        local range = anchor.find_snippet(lines, "dup", { start = 5, ["end"] = 5 })
        assert.are.same({ start = 5, ["end"] = 5 }, range)
    end)

    it("returns nil when the snippet is gone (orphaned)", function()
        local lines = { "a", "b", "c" }
        local range = anchor.find_snippet(lines, "deleted code", { start = 1, ["end"] = 1 })
        assert.is_nil(range)
    end)

    it("returns nil for an empty snippet", function()
        assert.is_nil(anchor.find_snippet({ "a" }, "", { start = 1, ["end"] = 1 }))
    end)
end)

describe("codediff_review.anchor.classify", function()
    before_each(function()
        store.set_base_dir(fresh_tmpdir())
    end)

    it("splits notes into anchored and orphaned and re-anchors moved notes", function()
        local s = store.load(GIT_ROOT)
        local moved = store.add(s, {
            file = "a.lua",
            range = { start = 1, ["end"] = 1 },
            snippet = "moved line",
            text = "n",
            head_commit = "h",
        })
        local gone = store.add(s, {
            file = "a.lua",
            range = { start = 2, ["end"] = 2 },
            snippet = "deleted line",
            text = "n",
            head_commit = "h",
        })

        -- Current buffer: "moved line" now sits at line 3; "deleted line" is gone.
        local lines = { "x", "y", "moved line" }
        local result = anchor.classify(s, store, "a.lua", lines)

        assert.are.equal(1, #result.anchored)
        assert.are.equal(moved.id, result.anchored[1].note.id)
        assert.are.same({ start = 3, ["end"] = 3 }, result.anchored[1].range)

        assert.are.equal(1, #result.orphaned)
        assert.are.equal(gone.id, result.orphaned[1].id)

        -- The moved note's range was persisted.
        local reloaded = store.load(GIT_ROOT)
        assert.are.equal(3, store.get(reloaded, moved.id).range.start)
    end)

    it("ignores notes for other files", function()
        local s = store.load(GIT_ROOT)
        store.add(s, {
            file = "other.lua",
            range = { start = 1, ["end"] = 1 },
            snippet = "x",
            text = "n",
            head_commit = "h",
        })
        local result = anchor.classify(s, store, "a.lua", { "x" })
        assert.are.equal(0, #result.anchored)
        assert.are.equal(0, #result.orphaned)
    end)
end)
