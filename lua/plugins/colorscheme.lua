return {
    {
        "rebelot/kanagawa.nvim",
        lazy = false,
        priority = 1000,
        config = function()
            require("kanagawa").setup()
            vim.cmd.colorscheme("kanagawa")

            -- Make the active argument in signature help stand out (bold + underline,
            -- bright accent bg). Re-applied on colorscheme change so it survives reloads.
            local function signature_hl()
                vim.api.nvim_set_hl(0, "BlinkCmpSignatureHelpActiveParameter", {
                    bold = true,
                    underline = true,
                    fg = "#1f1f28", -- kanagawa sumiInk (dark text) for contrast on the bg
                    bg = "#7e9cd8", -- kanagawa crystalBlue accent
                })
            end
            signature_hl()
            vim.api.nvim_create_autocmd("ColorScheme", { callback = signature_hl })
        end,
    },
}
