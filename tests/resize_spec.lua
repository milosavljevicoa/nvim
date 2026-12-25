-- Which border moves, and that resize mode reads keys until an exit key.

local resize = require("config.resize")

local function width(win)
    return vim.api.nvim_win_get_width(win)
end

local function height(win)
    return vim.api.nvim_win_get_height(win)
end

describe("config.resize", function()
    before_each(function()
        vim.o.columns = 100
        vim.o.lines = 40
        vim.cmd("silent! only")
    end)

    -- Returns the windows left to right (or top to bottom).
    local function split(command, count)
        for _ = 2, count do
            vim.cmd(command)
        end
        vim.cmd("wincmd =")
        return vim.api.nvim_tabpage_list_wins(0)
    end

    it("moves the divider in the pressed direction from either side", function()
        local wins = split("vsplit", 2)
        for _, win in ipairs(wins) do
            vim.api.nvim_set_current_win(win)
            local before = width(wins[1])
            resize.move_border("l")
            assert.are.equal(before + 5, width(wins[1]))
            resize.move_border("h")
            assert.are.equal(before, width(wins[1]))
        end
    end)

    it("moves the divider between stacked windows", function()
        local wins = split("split", 2)
        for _, win in ipairs(wins) do
            vim.api.nvim_set_current_win(win)
            local before = height(wins[1])
            resize.move_border("j")
            assert.are.equal(before + 2, height(wins[1]))
            resize.move_border("k")
            assert.are.equal(before, height(wins[1]))
        end
    end)

    it("grows a middle window on the pressed side", function()
        local wins = split("vsplit", 3)
        vim.api.nvim_set_current_win(wins[2])
        local left, middle, right = width(wins[1]), width(wins[2]), width(wins[3])
        resize.move_border("h")
        assert.are.same({ left - 5, middle + 5, right }, vim.tbl_map(width, wins))
        resize.move_border("l")
        assert.are.same({ left - 5, middle + 10, right - 5 }, vim.tbl_map(width, wins))
    end)

    it("moves the outer divider from a nested window", function()
        local wins = split("vsplit", 2)
        vim.api.nvim_set_current_win(wins[2])
        vim.cmd("split")
        local before = width(wins[1])
        resize.move_border("h")
        assert.are.equal(before - 5, width(wins[1]))
    end)

    it("does nothing with a single window", function()
        local cmdheight = vim.o.cmdheight
        for _, direction in ipairs({ "h", "j", "k", "l" }) do
            resize.move_border(direction)
        end
        assert.are.equal(cmdheight, vim.o.cmdheight)
    end)

    it("reads letters and arrows until an exit key, then restores the statusline", function()
        local wins = split("vsplit", 2)
        vim.api.nvim_set_current_win(wins[1])
        local statusline = vim.wo.statusline
        for _, exit in ipairs({ "<Esc>", "q", "<CR>", "r" }) do
            local before = width(wins[1])
            vim.api.nvim_feedkeys(vim.keycode("lxl<Right><Left>" .. exit), "n", false)
            resize.start()
            assert.are.equal(before + 10, width(wins[1]))
            assert.are.equal(statusline, vim.wo.statusline)
        end
    end)
end)
