return {
    {
        "esmuellert/codediff.nvim",
        cmd = "CodeDiff",
        keys = {
            { "<leader>gc", "<cmd>CodeDiff<CR>",          desc = "CodeDiff working tree" },
            { "<leader>gC", "<cmd>CodeDiff --staged<CR>", desc = "CodeDiff staged" },
            { "<leader>gh", "<cmd>CodeDiff history<CR>",  desc = "CodeDiff history" },
        },
    },
    {
        "lewis6991/gitsigns.nvim",
        event = { "BufReadPre", "BufNewFile" },
        opts = {
            signs = {
                add          = { text = "┃" },
                change       = { text = "┃" },
                delete       = { text = "_" },
                topdelete    = { text = "‾" },
                changedelete = { text = "~" },
                untracked    = { text = "┆" },
            },
        },
        keys = {
            { "GJ", "<cmd>Gitsigns next_hunk<CR>", desc = "Next hunk" },
            { "GK", "<cmd>Gitsigns prev_hunk<CR>", desc = "Previous hunk" },
            { "GL", "<cmd>Gitsigns preview_hunk<CR>", desc = "Preview hunk" },
            { "GR", "<cmd>Gitsigns reset_hunk<CR>", desc = "Reset hunk" },
            { "<leader>gs", "<cmd>Gitsigns stage_hunk<CR>", desc = "Stage hunk" },
            -- undo_stage_hunk is deprecated; stage_hunk now toggles stage/unstage.
            { "<leader>gu", "<cmd>Gitsigns stage_hunk<CR>", desc = "Undo stage hunk (toggle)" },
            {
                "<leader>gb",
                function()
                    require("gitsigns").blame_line({ full = true })
                end,
                desc = "Blame line",
            },
            { "<leader>gd", "<cmd>Gitsigns diffthis<CR>", desc = "Diff this (vs index)" },
            { "<leader>gD", "<cmd>Gitsigns diffthis HEAD~1<CR>", desc = "Diff this (vs HEAD~1)" },
        },
    },
}
