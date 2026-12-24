return {
    {
        "nvim-telescope/telescope.nvim",
        dependencies = {
            "nvim-lua/plenary.nvim",
            {
                "nvim-telescope/telescope-fzf-native.nvim",
                build = "make",
            },
        },
        keys = {
            { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find Files" },
            { "<leader>fF", function() require("telescope.builtin").find_files({ find_command = { "fd", "--type", "f", "--hidden", "--no-ignore" } }) end, desc = "Find Files (hidden)" },
            { "<leader>fg", "<cmd>Telescope live_grep<cr>", desc = "Live Grep" },
            { "<leader>fG", function() require("telescope.builtin").live_grep({ additional_args = { "--hidden", "--no-ignore" } }) end, desc = "Live Grep (hidden)" },
            { "<leader>fb", "<cmd>Telescope buffers<cr>", desc = "Buffers" },
            { "<leader>fh", "<cmd>Telescope help_tags<cr>", desc = "Help Tags" },
            { "<leader>pp", function() require("config.project").pick() end, desc = "Pick Project" },
            { "<leader>pt", function() require("config.project").tree() end, desc = "Project file tree" },
            { "<leader>pc", function() require("config.project").clear() end, desc = "Clear Project" },
            { "<leader>pf", function() require("config.project").find_files() end, desc = "Project Find Files" },
            { "<leader>pg", function() require("config.project").live_grep() end, desc = "Project Live Grep" },
            { "<leader>o", "<cmd>Telescope lsp_document_symbols<cr>", desc = "Document Symbols" },
            { "<leader>O", "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>", desc = "Workspace Symbols" },
        },
        opts = {
            defaults = {
                layout_strategy = "vertical",
                sorting_strategy = "ascending",
                layout_config = {
                    vertical = {
                        prompt_position = "top",
                        mirror = true,
                        preview_height = 0.6,
                        -- show the preview even in short windows (default 40 lines)
                        preview_cutoff = 0,
                    },
                },
                preview = {
                    -- skip the preview for files larger than 1 MB
                    filesize_limit = 1,
                    treesitter = true,
                },
            },
            pickers = {
                find_files = {
                    previewer = true,
                    find_command = { "sh", "-c", "fd --type f; fd --type f --hidden --glob '.claude/**'" },
                },
                buffers = { previewer = true },
            },
        },
        config = function(_, opts)
            local telescope = require("telescope")
            local actions = require("telescope.actions")
            local function send_all(prompt_bufnr)
                actions.send_to_qflist(prompt_bufnr)
                vim.cmd("Trouble qflist open")
            end
            local function send_selected(prompt_bufnr)
                actions.send_selected_to_qflist(prompt_bufnr)
                vim.cmd("Trouble qflist open")
            end
            opts.defaults.mappings = {
                i = {
                    ["<C-q>"] = send_all,
                    ["<M-q>"] = send_selected,
                },
                n = {
                    ["<C-q>"] = send_all,
                    ["<M-q>"] = send_selected,
                },
            }
            telescope.setup(opts)
            telescope.load_extension("fzf")
        end,
    },
}
