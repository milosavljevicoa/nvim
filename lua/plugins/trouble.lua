return {
    {
        "folke/trouble.nvim",
        cmd = "Trouble",
        opts = {
            focus = true,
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
