-- Command line, messages, notifications, prompts and LSP hover as floats that
-- share one look: rounded border, NormalFloat background, FloatBorder border.
local FLOAT_HL = { Normal = "NormalFloat", FloatBorder = "FloatBorder" }
local MAX_MINI_HEIGHT = 10

-- Scroll the LSP hover float if one is open, else do what the key normally does.
local function scroll_hover(key, lines)
    return function()
        if not require("noice.lsp").scroll(lines) then
            return key
        end
    end
end

return {
    {
        "folke/noice.nvim",
        event = "VeryLazy",
        dependencies = { "MunifTanjim/nui.nvim" },
        keys = {
            { "<C-d>", scroll_hover("<C-d>", 4), expr = true, desc = "Scroll down (hover or window)" },
            { "<C-u>", scroll_hover("<C-u>", -4), expr = true, desc = "Scroll up (hover or window)" },
        },
        opts = {
            -- Classic command line: bottom row, no box, plain ":", "/" and "?".
            cmdline = {
                view = "cmdline",
                format = {
                    cmdline = { conceal = false, icon = false },
                    search_down = { conceal = false, icon = false },
                    search_up = { conceal = false, icon = false },
                    filter = false,
                    lua = false,
                    help = false,
                    calculator = false,
                },
            },
            messages = {
                view = "mini",
                view_error = "mini",
                view_warn = "mini",
                view_history = "popup",
            },
            notify = { view = "mini" },
            lsp = {
                message = { view = "mini" },
                -- blink.cmp owns signature help; two providers would stack floats.
                signature = { enabled = false },
            },
            commands = {
                history = { view = "popup" },
                all = { view = "popup" },
            },
            routes = {
                -- Too long for the corner: open a popup that can be scrolled.
                {
                    view = "popup",
                    filter = {
                        event = "msg_show",
                        kind = { "", "echo", "echomsg", "lua_print", "list_cmd", "shell_out" },
                        min_height = MAX_MINI_HEIGHT + 1,
                    },
                },
            },
            views = {
                hover = {
                    border = { style = "rounded", padding = { 0, 1 } },
                    position = { row = 2, col = 0 },
                    size = { max_width = 80, max_height = 20 },
                },
                mini = {
                    border = { style = "rounded", padding = { 0, 1 } },
                    size = { max_height = MAX_MINI_HEIGHT },
                    timeout = 4000,
                    win_options = { winblend = 0, winhighlight = FLOAT_HL },
                },
                popup = {
                    size = { width = "80%", height = "auto", max_height = 25 },
                    win_options = { winhighlight = FLOAT_HL },
                },
                popupmenu = {
                    border = { style = "rounded" },
                    win_options = { winhighlight = FLOAT_HL },
                },
                -- Used by text prompts such as rename; ":" and "/" use the classic line.
                cmdline_popup = { win_options = { winhighlight = FLOAT_HL } },
                confirm = { win_options = { winhighlight = FLOAT_HL } },
            },
        },
        config = function(_, opts)
            require("noice").setup(opts)
            vim.ui.select = require("config.select")
        end,
    },
}
