-- In diff mode, fall back to Vim's own ]c / [c.
local function goto_hunk(direction, diff_key)
    return function()
        if vim.wo.diff then
            vim.cmd.normal({ vim.v.count1 .. diff_key, bang = true })
        else
            require("gitsigns").nav_hunk(direction)
        end
    end
end

return {
    {
        "esmuellert/codediff.nvim",
        cmd = "CodeDiff",
        keys = {
            { "<leader>gc", "<cmd>CodeDiff<CR>",          desc = "CodeDiff working tree" },
            { "<leader>gC", "<cmd>CodeDiff --staged<CR>", desc = "CodeDiff staged" },
            { "<leader>gh", "<cmd>CodeDiff history<CR>",  desc = "CodeDiff history" },
        },
        opts = {
            keymaps = {
                -- Same hunk keys as gitsigns below.
                view = {
                    stage_hunk = "<leader>gs",
                    unstage_hunk = "<leader>gu",
                    discard_hunk = "<leader>gr",
                },
            },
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
            { "]c", goto_hunk("next", "]c"), desc = "Next hunk" },
            { "[c", goto_hunk("prev", "[c"), desc = "Previous hunk" },
            { "<leader>gk", "<cmd>Gitsigns preview_hunk<CR>", desc = "Preview hunk" },
            { "<leader>gr", "<cmd>Gitsigns reset_hunk<CR>", desc = "Reset hunk" },
            { "<leader>gs", "<cmd>Gitsigns stage_hunk<CR>", desc = "Stage / unstage hunk" },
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
