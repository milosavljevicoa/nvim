local servers = { "lua_ls", "vtsls", "gopls", "jsonls", "html", "cssls", "eslint", "sqls" }

return {
    -- Rust: owned entirely by rustaceanvim. Do NOT also run rust_analyzer via
    -- lspconfig/mason-lspconfig (would double-attach). vim.g must be set before load.
    {
        "mrcjkb/rustaceanvim",
        version = "^9",
        lazy = false,
        init = function()
            vim.g.rustaceanvim = {}
        end,
    },

    -- C#: owned entirely by roslyn.nvim. Do NOT also enable omnisharp via
    -- mason-lspconfig (would double-attach).
    {
        "seblj/roslyn.nvim",
        ft = "cs",
        dependencies = { "mason-org/mason.nvim" },
        config = function()
            require("roslyn").setup({
                mason = true,
                config = {
                    capabilities = require("blink.cmp").get_lsp_capabilities(),
                    settings = {
                        ["csharp|background_analysis"] = {
                            dotnet_analyzer_diagnostics_scope = "fullSolution",
                            dotnet_compiler_diagnostics_scope = "fullSolution",
                        },
                    },
                },
            })
        end,
    },

    {
        "b0o/SchemaStore.nvim",
        lazy = true,
    },

    {
        "neovim/nvim-lspconfig",
        event = { "BufReadPre", "BufNewFile" },
        dependencies = {
            { "mason-org/mason.nvim", config = true },
            "mason-org/mason-lspconfig.nvim",
            "saghen/blink.cmp",
            "b0o/SchemaStore.nvim",
        },
        config = function()
            -- Pretty diagnostic icons in the sign column, plus inline virtual text.
            -- Icons are Nerd Font codicons referenced by codepoint (nr2char) so no
            -- multibyte glyphs live in this file.
            local icons = {
                [vim.diagnostic.severity.ERROR] = vim.fn.nr2char(0xea87), --
                [vim.diagnostic.severity.WARN] = vim.fn.nr2char(0xea6c), --
                [vim.diagnostic.severity.INFO] = vim.fn.nr2char(0xea74), --
                [vim.diagnostic.severity.HINT] = vim.fn.nr2char(0xea61), --
            }
            vim.diagnostic.config({
                severity_sort = true,
                virtual_text = { prefix = vim.fn.nr2char(0x25cf), spacing = 2 }, -- ●
                signs = {
                    text = {
                        [vim.diagnostic.severity.ERROR] = icons[vim.diagnostic.severity.ERROR],
                        [vim.diagnostic.severity.WARN] = icons[vim.diagnostic.severity.WARN],
                        [vim.diagnostic.severity.INFO] = icons[vim.diagnostic.severity.INFO],
                        [vim.diagnostic.severity.HINT] = icons[vim.diagnostic.severity.HINT],
                    },
                },
                float = { border = "rounded", source = true },
            })

            -- LSP keymaps, buffer-local, on attach.
            vim.api.nvim_create_autocmd("LspAttach", {
                callback = function(args)
                    local client = vim.lsp.get_client_by_id(args.data.client_id)
                    local map = function(keys, fn, desc)
                        vim.keymap.set("n", keys, fn, { buffer = args.buf, desc = "LSP: " .. desc })
                    end
                    map("gd", vim.lsp.buf.definition, "Goto Definition")
                    map("gr", function() require("telescope.builtin").lsp_references() end, "References")
                    map("gI", vim.lsp.buf.implementation, "Goto Implementation")
                    map("gy", vim.lsp.buf.type_definition, "Goto Type Definition")
                    map("K", function()
                        vim.lsp.buf.hover({ max_width = 80, max_height = 20, wrap = true })
                    end, "Hover")
                    map("<leader>cr", vim.lsp.buf.rename, "Rename")
                    map("<leader>ca", vim.lsp.buf.code_action, "Code Action")
                    map("[d", function() vim.diagnostic.jump({ count = -1, float = true }) end, "Prev Diagnostic")
                    map("]d", function() vim.diagnostic.jump({ count = 1, float = true }) end, "Next Diagnostic")
                    map("<leader>cd", vim.diagnostic.open_float, "Line Diagnostics")
                    map("<leader>cf", function() vim.lsp.buf.format() end, "Format")

                    -- Inlay hints (parameter names, return types shown inline).
                    if client and client:supports_method("textDocument/inlayHint") then
                        vim.lsp.inlay_hint.enable(true, { bufnr = args.buf })
                        map("<leader>ci", function()
                            vim.lsp.inlay_hint.enable(
                                not vim.lsp.inlay_hint.is_enabled({ bufnr = args.buf }),
                                { bufnr = args.buf }
                            )
                        end, "Toggle Inlay Hints")
                    end

                    -- Code lens ("N references", "run", "debug", etc.).
                    if client and client:supports_method("textDocument/codeLens") then
                        vim.lsp.codelens.enable(true, { bufnr = args.buf })
                        vim.api.nvim_create_autocmd({ "BufEnter", "InsertLeave", "BufWritePost" }, {
                            buffer = args.buf,
                            callback = vim.lsp.codelens.refresh,
                        })
                        map("<leader>cl", vim.lsp.codelens.run, "Run Code Lens")
                    end
                end,
            })

            -- Advertise blink.cmp's completion capabilities to every server.
            local capabilities = require("blink.cmp").get_lsp_capabilities()

            -- Register configs BEFORE mason-lspconfig's automatic_enable calls vim.lsp.enable.
            for _, name in ipairs(servers) do
                vim.lsp.config(name, { capabilities = capabilities })
            end

            vim.lsp.config("lua_ls", {
                settings = {
                    Lua = {
                        -- Tell lua_ls that `vim` is a global (fixes "undefined global vim").
                        diagnostics = { globals = { "vim" } },
                        -- Make Neovim's runtime API available for completion/hover on vim.*.
                        workspace = {
                            library = vim.api.nvim_get_runtime_file("", true),
                            checkThirdParty = false,
                        },
                        -- Don't prompt about setting up a luarc.
                        telemetry = { enable = false },
                    },
                },
            })

            vim.lsp.config("jsonls", {
                settings = {
                    json = {
                        schemas = require("schemastore").json.schemas(),
                        validate = { enable = true },
                    },
                },
            })

            require("mason-lspconfig").setup({
                ensure_installed = servers,
                -- roslyn_ls is excluded: roslyn.nvim owns C# and attaches its own client.
                -- rust_analyzer is excluded: rustaceanvim owns Rust.
                automatic_enable = {
                    exclude = { "roslyn_ls" },
                },
            })
        end,
    },
}
