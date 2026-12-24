-- The note editor float: saving, cancelling, and never losing typed text.

local editor = require("codediff_review.editor")

local function set_body(...)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })
end

local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "xm", false)
end

local function in_float()
    return vim.api.nvim_win_get_config(0).relative ~= ""
end

local function wait_closed()
    return vim.wait(1000, function()
        return not in_float()
    end)
end

describe("codediff_review.editor", function()
    local saved
    local real_confirm = vim.fn.confirm
    local real_notify = vim.notify

    local function open(opts)
        editor.open(vim.tbl_extend("force", {
            title = "t",
            on_save = function(text)
                saved = text
            end,
        }, opts or {}))
        vim.cmd("stopinsert")
    end

    before_each(function()
        saved = nil
        vim.notify = function() end
        vim.cmd("silent! only!")
    end)

    after_each(function()
        vim.fn.confirm = real_confirm
        vim.notify = real_notify
        if in_float() then
            vim.api.nvim_win_close(0, true)
        end
    end)

    it("opens next to the lines it is about, not over them", function()
        vim.cmd("enew!")
        vim.o.lines, vim.o.columns = 40, 120
        vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(("x\n"):rep(35), "\n"))
        local function rows()
            local config = vim.api.nvim_win_get_config(0)
            return config.row + 1, config.row + config.height + 2
        end

        open({ range = { start = 3, ["end"] = 5 } })
        local top = rows()
        assert.are.equal(6, top)
        press("q")

        open({ range = { start = 33, ["end"] = 34 } })
        local _, bottom = rows()
        assert.are.equal(32, bottom)
        press("q")
        vim.cmd("bwipeout!")
    end)

    it("saves with :w and closes", function()
        open()
        set_body("line one", "line two", "")
        vim.cmd("write")
        assert.are.equal("line one\nline two", saved)
        assert.is_true(wait_closed())
    end)

    it(":wq closes only the float", function()
        vim.cmd("vsplit")
        local wins = #vim.api.nvim_tabpage_list_wins(0)
        open()
        set_body("x")
        vim.cmd("wq")
        vim.wait(50)
        assert.are.equal("x", saved)
        assert.are.equal(wins, #vim.api.nvim_tabpage_list_wins(0))
    end)

    it("saves with <CR>, keeping existing multi-line text", function()
        open({ text = "one\ntwo" })
        press("<CR>")
        assert.are.equal("one\ntwo", saved)
        assert.is_false(in_float())
    end)

    it("does not save an empty body", function()
        open()
        set_body("   ")
        press("<CR>")
        assert.is_nil(saved)
        assert.is_false(in_float())
    end)

    it("cancels without asking when nothing changed", function()
        vim.fn.confirm = function()
            error("should not ask")
        end
        open({ text = "one" })
        press("<Esc>")
        assert.is_false(in_float())
        assert.is_nil(saved)
    end)

    it("asks before discarding changed text", function()
        local answer = 2
        vim.fn.confirm = function()
            return answer
        end
        open()
        set_body("precious")
        press("<Esc>")
        assert.is_true(in_float())
        answer = 1
        press("q")
        assert.is_false(in_float())
        assert.is_nil(saved)
    end)

    it("stays open with the text when saving fails", function()
        open({
            on_save = function()
                error("disk full")
            end,
        })
        set_body("precious")
        press("<CR>")
        assert.is_true(in_float())
        assert.are.same({ "precious" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    end)
end)
