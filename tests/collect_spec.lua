-- Unit tests for the note-collection ordering. collect.collect reads the spec 01
-- store, sorts notes by file then start line, and checks each snippet against the
-- working file (loaded buffer, else disk) in a temp directory.

local collect = require("codediff_review.collect")
local store = require("codediff_review.store")

local function fresh_tmpdir()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
end

local GIT_ROOT

local function write(file, lines)
    vim.fn.writefile(lines, GIT_ROOT .. "/" .. file)
end

local function add(s, fields)
    return store.add(s, {
        file = fields.file,
        range = { start = fields.start, ["end"] = fields["end"] },
        snippet = fields.snippet or "s",
        text = fields.text or "t",
        head_commit = "h",
    })
end

describe("codediff_review.collect.collect", function()
    before_each(function()
        store.set_base_dir(fresh_tmpdir())
        GIT_ROOT = fresh_tmpdir()
    end)

    it("returns an empty list for an empty store", function()
        assert.are.same({}, collect.collect(store.load(GIT_ROOT)))
    end)

    it("sorts by file then start line, marking nothing orphaned when snippets are in place", function()
        write("a.lua", { "x", "s", "x", "x", "x", "x", "x", "x", "x", "s" })
        write("b.lua", { "s" })
        local s = store.load(GIT_ROOT)
        add(s, { file = "b.lua", start = 1, ["end"] = 1 })
        add(s, { file = "a.lua", start = 10, ["end"] = 10 })
        add(s, { file = "a.lua", start = 2, ["end"] = 2 })

        local entries = collect.collect(s)
        assert.are.equal(3, #entries)
        assert.are.equal("a.lua", entries[1].note.file)
        assert.are.equal(2, entries[1].note.range.start)
        assert.are.equal("a.lua", entries[2].note.file)
        assert.are.equal(10, entries[2].note.range.start)
        assert.are.equal("b.lua", entries[3].note.file)

        for _, entry in ipairs(entries) do
            assert.is_false(entry.orphaned)
        end
    end)

    it("orphans notes in unopened files whose snippet or file is gone", function()
        write("changed.lua", { "other" })
        local s = store.load(GIT_ROOT)
        add(s, { file = "changed.lua", start = 1, ["end"] = 1 })
        add(s, { file = "deleted.lua", start = 1, ["end"] = 1 })
        for _, entry in ipairs(collect.collect(s)) do
            assert.is_true(entry.orphaned)
        end
    end)

    it("follows a snippet that moved on disk, and matches CRLF files", function()
        write("moved.lua", { "new\r", "s\r" })
        local s = store.load(GIT_ROOT)
        add(s, { file = "moved.lua", start = 1, ["end"] = 1 })
        local entry = collect.collect(s)[1]
        assert.is_false(entry.orphaned)
        assert.are.equal(2, entry.note.range.start)
    end)

    it("prefers a loaded buffer over the file on disk", function()
        write("open.lua", { "old" })
        local bufnr = vim.fn.bufadd(GIT_ROOT .. "/open.lua")
        vim.fn.bufload(bufnr)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "s" })
        local s = store.load(GIT_ROOT)
        add(s, { file = "open.lua", start = 1, ["end"] = 1 })
        assert.is_false(collect.collect(s)[1].orphaned)
        vim.api.nvim_buf_delete(bufnr, { force = true })
    end)
end)
