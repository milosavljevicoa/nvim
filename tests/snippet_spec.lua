-- Snippets as shown in the notes buffer.

local snippet = require("claude_notes.snippet")

local function texts(rows)
    return vim.tbl_map(function(row)
        return row.text
    end, rows)
end

describe("claude_notes.snippet", function()
    it("removes shared indentation, ignoring blank lines", function()
        local rows = snippet.rows({ file = "a.lua", snippet = "    if x then\n\n        y()\n    end" }, 8)
        assert.are.same({ "if x then", "", "    y()", "end" }, texts(rows))
    end)

    it("keeps lines that mix tabs and spaces intact", function()
        local rows = snippet.rows({ file = "a.lua", snippet = "\tx\n    y" }, 8)
        assert.are.same({ "\tx", "    y" }, texts(rows))
    end)

    it("reports how many lines were cut", function()
        local rows, hidden = snippet.rows({ file = "a.lua", snippet = "a\nb\nc" }, 2)
        assert.are.equal(2, #rows)
        assert.are.equal(1, hidden)
    end)

    it("falls back to a plain colour without a parser", function()
        local rows = snippet.rows({ file = "a.no-such-language", snippet = "abc" }, 8)
        assert.are.same({ { from = 0, to = 3, hl = "ClaudeNotesSnippet" } }, rows[1].spans)
    end)

    it("keeps syntax colours inside the text", function()
        for _, row in ipairs(snippet.rows({ file = "a.lua", snippet = "  local s = [[\n  é\n  ]]" }, 8)) do
            assert.is_true(#row.spans > 0)
            for _, span in ipairs(row.spans) do
                assert.is_true(span.from < span.to and span.to <= #row.text)
            end
        end
    end)
end)
