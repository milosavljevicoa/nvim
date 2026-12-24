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
            popup_border_style = "rounded",
            source_selector = { winbar = false },
            window = {
                mappings = {
                    ["z"] = "none",
                    ["zE"] = "expand_all_subnodes",
                    -- Scroll and open-in keys match Telescope.
                    ["<C-f>"] = "none",
                    ["<C-b>"] = "none",
                    ["<C-d>"] = { "scroll_preview", config = { direction = -10 } },
                    ["<C-u>"] = { "scroll_preview", config = { direction = 10 } },
                    ["S"] = "none",
                    ["s"] = "none",
                    ["t"] = "none",
                    ["<C-x>"] = "open_split",
                    ["<C-v>"] = "open_vsplit",
                    ["<C-t>"] = "open_tabnew",
                },
            },
            filesystem = {
                window = {
                    position = "left",
                    mappings = {
                        ["<C-x>"] = "open_split", -- clear_filter by default
                        ["F"] = "clear_filter",
                    },
                },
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
        config = function(_, opts)
            require("neo-tree").setup(opts)

            local components = require("neo-tree.sources.common.components")
            local orig_name = components.name
            components.name = function(config, node, state)
                if node:get_depth() == 1 and node.type ~= "message" then
                    local project = require("config.project")
                    local text = project.get_path() or vim.fn.fnamemodify(node.path, ":~")
                    return { text = text, highlight = "NeoTreeRootName" }
                end
                return orig_name(config, node, state)
            end
        end,
    },
}
