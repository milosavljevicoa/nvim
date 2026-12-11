return {
    {
        "folke/flash.nvim",
        event = "VeryLazy",
        -- Fixed labels + reuse = "all" so a given on-screen target keeps the
        -- same label key across keystrokes (stable labelling for <leader>jw).
        opts = {
            labels = "asdfghjklqwertyuiopzxcvbnm",
            label = {
                reuse = "all",
            },
        },
        keys = {
            {
                "<leader>jj",
                mode = { "n", "x", "o" },
                function()
                    require("flash").jump()
                end,
                desc = "Jump",
            },
            {
                "<leader>jl",
                mode = { "n", "x", "o" },
                function()
                    require("flash").jump({
                        search = { mode = "search", max_length = 0 },
                        label = { after = { 0, 0 } },
                        pattern = "^",
                    })
                end,
                desc = "Jump Line",
            },
            {
                -- Word jump: labels every word-start on screen immediately with
                -- no narrowing input. Seeded with a "." pattern plus a custom
                -- search mode that turns it into a \<word\> boundary pattern, so
                -- all words are matched and labelled on first invocation.
                "<leader>jw",
                mode = { "n", "x", "o" },
                function()
                    require("flash").jump({
                        pattern = ".",
                        search = {
                            mode = function(pattern)
                                if pattern:sub(1, 1) == "." then
                                    pattern = pattern:sub(2)
                                end
                                return ([[\<%s\w*\>]]):format(pattern), ([[\<%s]]):format(pattern)
                            end,
                        },
                        label = { reuse = "all" },
                        jump = { pos = "range" },
                    })
                end,
                desc = "Jump Word",
            },
            {
                "<leader>jt",
                mode = { "n", "x", "o" },
                function()
                    require("flash").treesitter()
                end,
                desc = "Jump Treesitter",
            },
        },
    },
}
