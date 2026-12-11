return {
    {
        "nvim-neo-tree/neo-tree.nvim",
        branch = "v3.x",
        dependencies = {
            "nvim-lua/plenary.nvim",
            "nvim-tree/nvim-web-devicons",
            "MunifTanjim/nui.nvim",
        },
        keys = {
            { "<leader>e", "<cmd>Neotree filesystem reveal toggle<cr>", desc = "File explorer" },
            { "<leader>gt", "<cmd>Neotree git_status toggle<cr>", desc = "Git tree" },
        },
        opts = {
            sources = { "filesystem", "git_status" },
            source_selector = { winbar = false },
            window = {
                mappings = {
                    ["z"] = "none",
                    ["zE"] = "expand_all_subnodes",
                },
            },
            filesystem = {
                window = { position = "left" },
                filtered_items = {
                    hide_dotfiles = false,
                    hide_gitignored = false,
                },
            },
            git_status = {
                window = {
                    position = "left",
                    mappings = {
                        ["A"]  = "none",
                        ["gu"] = "none",
                        ["ga"] = "none",
                        ["gr"] = "none",
                        ["gc"] = "none",
                        ["gp"] = "none",
                        ["gg"] = "none",
                    },
                },
            },
        },
    },
}
