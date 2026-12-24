-- Unit tests for the note store. Each test loads the store from an isolated
-- temp directory, so nothing touches real nvim state and tests never collide.

local store = require("codediff_review.store")

-- A fixed git root for the whole suite: the store derives its filename from
-- this path deterministically, independent of any real repo on disk.
local GIT_ROOT = "/fake/repo/root"

local function fresh_tmpdir()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
end

local function sample_fields(overrides)
    local fields = {
        file = "lua/foo.lua",
        range = { start = 10, ["end"] = 12 },
        snippet = "local x = 1\nlocal y = 2",
        text = "This looks off.",
        head_commit = "abc123",
    }
    for k, v in pairs(overrides or {}) do
        fields[k] = v
    end
    return fields
end

describe("codediff_review.store", function()
    before_each(function()
        store.set_base_dir(fresh_tmpdir())
    end)

    describe("repo key", function()
        it("is deterministic for the same root", function()
            assert.are.equal(store.repo_key_for(GIT_ROOT), store.repo_key_for(GIT_ROOT))
        end)

        it("ignores a trailing slash", function()
            assert.are.equal(store.repo_key_for("/a/b"), store.repo_key_for("/a/b/"))
        end)

        it("differs for different roots", function()
            assert.are_not.equal(store.repo_key_for("/a/b"), store.repo_key_for("/a/c"))
        end)
    end)

    describe("save / load round-trip", function()
        it("persists notes across a reload", function()
            local s = store.load(GIT_ROOT)
            local note = store.add(s, sample_fields())

            local reloaded = store.load(GIT_ROOT)
            local got = store.get(reloaded, note.id)

            assert.is_not_nil(got)
            assert.are.equal(note.id, got.id)
            assert.are.equal("lua/foo.lua", got.file)
            assert.are.equal(10, got.range.start)
            assert.are.equal(12, got.range["end"])
            assert.are.equal("This looks off.", got.text)
            assert.are.equal("draft", got.status)
            assert.are.equal("abc123", got.head_commit)
            assert.are.equal("local x = 1\nlocal y = 2", got.snippet)
        end)

        it("returns an empty store when no file exists", function()
            local s = store.load(GIT_ROOT)
            assert.are.equal(0, #store.list(s))
        end)

        it("mints ids that never collide with persisted ones after reload", function()
            local s = store.load(GIT_ROOT)
            local first = store.add(s, sample_fields())

            local reloaded = store.load(GIT_ROOT)
            local second = store.add(reloaded, sample_fields())

            assert.are_not.equal(first.id, second.id)
        end)
    end)

    describe("add / get / update / delete", function()
        it("adds a draft note by default", function()
            local s = store.load(GIT_ROOT)
            local note = store.add(s, sample_fields())
            assert.are.equal("draft", note.status)
            assert.is_string(note.id)
        end)

        it("updates text, range and snippet", function()
            local s = store.load(GIT_ROOT)
            local note = store.add(s, sample_fields())

            store.update(s, note.id, {
                text = "Updated body",
                range = { start = 20, ["end"] = 25 },
                snippet = "new snippet",
            })

            local reloaded = store.load(GIT_ROOT)
            local got = store.get(reloaded, note.id)
            assert.are.equal("Updated body", got.text)
            assert.are.equal(20, got.range.start)
            assert.are.equal(25, got.range["end"])
            assert.are.equal("new snippet", got.snippet)
        end)

        it("errors when updating an unknown note", function()
            local s = store.load(GIT_ROOT)
            assert.has_error(function()
                store.update(s, "n999", { text = "x" })
            end)
        end)

        it("deletes a note by id", function()
            local s = store.load(GIT_ROOT)
            local note = store.add(s, sample_fields())

            assert.is_true(store.delete(s, note.id))

            local reloaded = store.load(GIT_ROOT)
            assert.is_nil(store.get(reloaded, note.id))
        end)

        it("delete is a no-op for unknown ids", function()
            local s = store.load(GIT_ROOT)
            assert.is_false(store.delete(s, "nope"))
        end)

        it("lists notes filtered by file", function()
            local s = store.load(GIT_ROOT)
            store.add(s, sample_fields({ file = "a.lua" }))
            store.add(s, sample_fields({ file = "a.lua" }))
            store.add(s, sample_fields({ file = "b.lua" }))

            assert.are.equal(2, #store.list_by_file(s, "a.lua"))
            assert.are.equal(1, #store.list_by_file(s, "b.lua"))
            assert.are.equal(3, #store.list(s))
        end)
    end)

    describe("status flip", function()
        it("flips draft -> submitted and persists", function()
            local s = store.load(GIT_ROOT)
            local note = store.add(s, sample_fields())

            store.mark_submitted(s, note.id)

            local reloaded = store.load(GIT_ROOT)
            assert.are.equal("submitted", store.get(reloaded, note.id).status)
        end)
    end)

    describe("purge operations", function()
        it("purges only submitted notes", function()
            local s = store.load(GIT_ROOT)
            local drafted = store.add(s, sample_fields())
            local sent = store.add(s, sample_fields())
            store.mark_submitted(s, sent.id)

            local removed = store.purge_submitted(s)
            assert.are.equal(1, removed)

            local reloaded = store.load(GIT_ROOT)
            assert.is_nil(store.get(reloaded, sent.id))
            assert.is_not_nil(store.get(reloaded, drafted.id))
        end)

        it("purges all notes", function()
            local s = store.load(GIT_ROOT)
            store.add(s, sample_fields())
            store.add(s, sample_fields())

            local removed = store.purge_all(s)
            assert.are.equal(2, removed)

            local reloaded = store.load(GIT_ROOT)
            assert.are.equal(0, #store.list(reloaded))
        end)
    end)

    it("never reuses the id of a deleted or purged note after a reload", function()
        store.set_base_dir(fresh_tmpdir())
        local first = store.add(store.load(GIT_ROOT), sample_fields())
        store.delete(store.load(GIT_ROOT), first.id)
        local second = store.add(store.load(GIT_ROOT), sample_fields())
        store.purge_all(store.load(GIT_ROOT))
        local third = store.add(store.load(GIT_ROOT), sample_fields())
        assert.are.same({ "n1", "n2", "n3" }, { first.id, second.id, third.id })
    end)
end)
