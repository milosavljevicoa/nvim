-- Unit tests for the pure review-doc assembly. No buffer, git, or process: doc.build
-- takes plain note records and returns a deterministic markdown string.

local doc = require("codediff_review.doc")

local function note(fields)
    return {
        id = fields.id,
        file = fields.file,
        range = { start = fields.start, ["end"] = fields["end"] },
        snippet = fields.snippet or "",
        text = fields.text or "",
        status = fields.status or "draft",
        head_commit = "h",
    }
end

describe("codediff_review.doc.build", function()
    it("returns an empty string for no notes", function()
        assert.are.equal("", doc.build({}))
    end)

    it("renders preamble, file section, mention, fenced snippet and text", function()
        local out = doc.build({
            note({ id = "n1", file = "a.lua", start = 3, ["end"] = 4, snippet = "x\ny", text = "fix this" }),
        })
        local expected = table.concat({
            "Address the following review comments on your changes:",
            "",
            "## a.lua",
            "",
            "@a.lua#L3-L4",
            "```",
            "x",
            "y",
            "```",
            "fix this",
        }, "\n")
        assert.are.equal(expected, out)
    end)

    it("groups by file (path-sorted) and orders notes by start line", function()
        local out = doc.build({
            note({ id = "n1", file = "b.lua", start = 5, ["end"] = 5, snippet = "b5", text = "t" }),
            note({ id = "n2", file = "a.lua", start = 9, ["end"] = 9, snippet = "a9", text = "t" }),
            note({ id = "n3", file = "a.lua", start = 2, ["end"] = 2, snippet = "a2", text = "t" }),
        })
        local a_pos = out:find("## a.lua", 1, true)
        local b_pos = out:find("## b.lua", 1, true)
        assert.is_truthy(a_pos)
        assert.is_truthy(b_pos)
        assert.is_true(a_pos < b_pos)

        local a2 = out:find("@a.lua#L2-L2", 1, true)
        local a9 = out:find("@a.lua#L9-L9", 1, true)
        assert.is_true(a2 < a9)
    end)

    it("is deterministic regardless of input order", function()
        local n1 = note({ id = "n1", file = "a.lua", start = 1, ["end"] = 1, snippet = "s", text = "t" })
        local n2 = note({ id = "n2", file = "a.lua", start = 1, ["end"] = 1, snippet = "s", text = "u" })
        assert.are.equal(doc.build({ n1, n2 }), doc.build({ n2, n1 }))
    end)

    it("uses a fence longer than any backtick run in the snippet", function()
        local built = require("codediff_review.doc").build({
            { id = "n1", file = "r.md", range = { start = 1, ["end"] = 3 }, snippet = "```lua\nx\n```", text = "t" },
        })
        assert.is_truthy(built:find("\n````\n```lua\nx\n```\n````\nt", 1, true))
    end)
end)
