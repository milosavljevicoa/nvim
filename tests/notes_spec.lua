-- Ordering of notes and stepping between their lines. Pure: plain tables only.

local notes = require("claude_notes.notes")

local function note(id, file, start)
    return { id = id, file = file, range = { start = start, ["end"] = start } }
end

describe("claude_notes.notes", function()
    it("groups by file, sorted by path, start line and id, without mutating the input", function()
        local input = { note("n3", "b.lua", 1), note("n2", "a.lua", 9), note("n4", "a.lua", 2), note("n1", "a.lua", 9) }
        local before = vim.deepcopy(input)

        local order = vim.tbl_map(function(group)
            return { group.file, vim.tbl_map(function(n)
                return n.id
            end, group.notes) }
        end, notes.group_by_file(input))

        assert.are.same({ { "a.lua", { "n4", "n1", "n2" } }, { "b.lua", { "n3" } } }, order)
        assert.are.same(before, input)
    end)

    it("steps to the adjacent line and wraps at the ends", function()
        local lines = { 2, 5, 9 }
        assert.are.equal(5, notes.next_line(lines, 2))
        assert.are.equal(2, notes.next_line(lines, 9))
        assert.are.equal(5, notes.previous_line(lines, 9))
        assert.are.equal(9, notes.previous_line(lines, 2))
    end)

    it("has nowhere to step without notes", function()
        assert.is_nil(notes.next_line({}, 1))
        assert.is_nil(notes.previous_line({}, 1))
    end)
end)
