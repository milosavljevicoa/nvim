return {
    {
        "saghen/blink.cmp",
        dependencies = { "rafamadriz/friendly-snippets" },
        version = "1.*",
        event = "InsertEnter",
        opts = {
            keymap = {
                preset = "default",
                ["<C-d>"] = { "scroll_documentation_down", "fallback" },
                ["<C-u>"] = { "scroll_documentation_up", "fallback" },
                ["<C-n>"] = { "select_next", "fallback" },
                ["<C-p>"] = { "select_prev", "fallback" },
                ["<C-e>"] = { "show", "hide", "fallback" },
                ["<enter>"] = { "select_and_accept", "fallback" },
                ["<C-s>"] = { function(cmp) cmp.show({ providers = { "snippets" } }) end },
                ["<C-k>"] = { "show_signature", "hide_signature", "fallback" },
            },
            appearance = { nerd_font_variant = "mono" },
            sources = { default = { "lsp", "path", "snippets", "buffer" } },
            fuzzy = { implementation = "prefer_rust_with_warning" },
            completion = {
                menu = {
                    -- Same colours as every other float, not the blue Pmenu.
                    winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:BlinkCmpMenuSelection,Search:None",
                },
                documentation = { auto_show = true, auto_show_delay_ms = 100 },
            },
            -- Clean signature help window (reuses the completion styling). Reads the
            -- LSP signature label directly, so no raw ```cs fences or @@@ markers.
            -- Wide window so long C# qualified types don't wrap mid-identifier,
            -- with treesitter syntax highlighting for the signature.
            signature = {
                enabled = true,
                window = {
                    border = "rounded",
                    max_width = 120,
                    show_documentation = true,
                    treesitter_highlighting = true,
                },
            },
        },
        opts_extend = { "sources.default" },
        config = function(_, opts)
            local blink = require("blink.cmp")
            blink.setup(opts)
            vim.keymap.set("n", "<C-k>", function()
                if blink.is_signature_visible() then
                    blink.hide_signature()
                    return
                end
                blink.show_signature()
                vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufHidden" }, {
                    once = true,
                    callback = function() blink.hide_signature() end,
                })
            end, { desc = "Signature Help" })
        end,
    },
}
