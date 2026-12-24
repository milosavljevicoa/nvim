local function jump_in_tab(_, ctx)
    local item = ctx.item
    if not (item and item.filename) then
        return
    end
    vim.cmd.tabedit(vim.fn.fnameescape(item.filename))
    vim.api.nvim_win_set_cursor(0, item.pos)
end

return {
    {
        "folke/trouble.nvim",
        cmd = "Trouble",
        opts = {
            focus = true,
            -- Open-in keys match Telescope.
            keys = {
                ["<c-s>"] = false,
                ["<c-x>"] = "jump_split",
                ["<c-t>"] = { action = jump_in_tab, desc = "Jump in new tab" },
            },
        },
        keys = {
            { "<leader>xx", "<cmd>Trouble diagnostics toggle<cr>", desc = "Diagnostics (workspace)" },
            { "<leader>xX", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>", desc = "Diagnostics (buffer)" },
            { "<leader>xs", "<cmd>Trouble symbols toggle<cr>", desc = "Symbols" },
            { "<leader>xl", "<cmd>Trouble lsp toggle<cr>", desc = "LSP references/defs" },
            { "<leader>xL", "<cmd>Trouble loclist toggle<cr>", desc = "Location List" },
            { "<leader>xq", "<cmd>Trouble qflist toggle<cr>", desc = "Quickfix List" },
        },
    },
}
