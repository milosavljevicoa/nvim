-- Presentation helpers shared by every view of the notes.

local ui = require("codediff_review.ui")

describe("codediff_review.ui", function()
    it("summarises a body on one line", function()
        assert.are.equal("", ui.summary(nil))
        assert.are.equal("one", ui.summary("one"))
        assert.are.equal("one (+2 lines)", ui.summary("one\ntwo\nthree"))
        assert.are.equal(60, vim.fn.strchars(ui.summary(("é"):rep(100))))
    end)

    it("cuts a summary to the width it is given", function()
        local text = "a fairly long first line\ntwo"
        assert.are.equal("a fairly long… (+1 line)", ui.summary(text, 24))
        assert.are.equal("a fairly…", ui.summary(text, 10))
        assert.is_true(vim.fn.strdisplaywidth(ui.summary("漢字漢字漢字", 7)) <= 7)
    end)

    it("labels ranges", function()
        assert.are.equal("L3", ui.range_label({ start = 3, ["end"] = 3 }))
        assert.are.equal("L3–5", ui.range_label({ start = 3, ["end"] = 5 }))
    end)

    it("keeps a sent note sent when its code is gone", function()
        assert.are.equal("sent", ui.state_of("/r", { id = "n1", status = "submitted" }, true).label)
        assert.are.equal("orphaned", ui.state_of("/r", { id = "n1", status = "draft" }, true).label)
        assert.are.equal("draft", ui.state_of("/r", { id = "n1", status = "draft" }, false).label)
    end)
end)
