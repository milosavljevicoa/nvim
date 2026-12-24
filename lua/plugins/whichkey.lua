return {
    {
        "folke/which-key.nvim",
        event = "VeryLazy",
        opts = {
            -- "helix" docks the popup to the right side of the editor as a
            -- single vertical column (one entry per line) instead of the
            -- default bottom grid laid out in rows.
            preset = "helix",
            spec = {
                { "<leader>c", group = "Code / LSP" },
                { "<leader>d", group = "Debug" },
                { "<leader>f", group = "Find" },
                { "<leader>g", group = "Git" },
                { "<leader>h", group = "Harpoon" },
                { "<leader>j", group = "Jump (flash)" },
                { "<leader>n", group = "Notes for Claude" },
                { "<leader>t", group = "Tabs" },
                { "<leader>x", group = "Diagnostics / Trouble" },
                { "<leader>y", group = "Yank / Copy" },
            },
        },
        keys = {
            {
                "<leader>?",
                function()
                    require("which-key").show({ global = false })
                end,
                desc = "Buffer Keymaps (which-key)",
            },
        },
    },
}
