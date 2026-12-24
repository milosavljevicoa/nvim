-- vim.ui.select as a floating menu. noice renders Neovim's built-in numbered
-- prompt as a yes/no dialog, which garbles the last choice.

local MIN_WIDTH = 30
local BORDER = 2

return function(items, opts, on_choice)
    local Menu = require("nui.menu")
    opts = opts or {}
    local format_item = opts.format_item or tostring
    local title = vim.trim(opts.prompt or "Select one of:")

    local lines, width = {}, math.max(MIN_WIDTH, vim.fn.strdisplaywidth(title) + 2)
    for index, item in ipairs(items) do
        local text = (" %s "):format(format_item(item):gsub("\n", " "))
        width = math.max(width, vim.fn.strdisplaywidth(text))
        lines[index] = Menu.item(text, { index = index })
    end

    Menu({
        relative = "editor",
        position = "50%",
        size = {
            width = math.min(width, vim.o.columns - BORDER),
            height = math.max(1, math.min(#items, math.floor(vim.o.lines * 0.5))),
        },
        border = { style = "rounded", text = { top = (" %s "):format(title), top_align = "left" } },
        win_options = {
            winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:PmenuSel",
            cursorline = true,
        },
    }, {
        lines = lines,
        keymap = {
            focus_next = { "j", "<Down>", "<Tab>", "<C-n>" },
            focus_prev = { "k", "<Up>", "<S-Tab>", "<C-p>" },
            close = { "q", "<Esc>", "<C-c>" },
            submit = { "<CR>" },
        },
        on_submit = function(line) on_choice(items[line.index], line.index) end,
        on_close = function() on_choice(nil, nil) end,
    }):mount()
end
