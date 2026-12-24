-- nvim-treesitter MAIN branch (rewrite). API differs from master:
-- parsers installed via require('nvim-treesitter').install(), highlighting
-- started per-buffer via vim.treesitter.start() in a FileType autocmd.
local parsers = {
    "lua",
    "typescript",
    "tsx",
    "javascript",
    "go",
    "rust",
    "c_sharp",
    "json",
    "html",
    "css",
    "vim",
    "vimdoc",
    "query",
    "markdown",
    "sql",
}

-- Filetypes to start highlighting on. Distinct from parser names above:
-- the tsx parser backs the typescriptreact filetype, vimdoc backs help, etc.
local filetypes = {
    "lua",
    "typescript",
    "typescriptreact",
    "javascript",
    "javascriptreact",
    "go",
    "rust",
    "cs",
    "json",
    "html",
    "css",
    "vim",
    "help",
    "query",
    "markdown",
    "sql",
}

-- Filetypes missing indents.scm in nvim-treesitter main; fall back to Neovim built-ins.
local no_ts_indent = { "cs", "help", "sql" }

return {
    {
        "nvim-treesitter/nvim-treesitter",
        branch = "main",
        lazy = false,
        build = ":TSUpdate",
        config = function()
            -- main branch stores queries under runtime/, not the plugin root.
            -- lazy.nvim only adds the plugin root to rtp, so runtime/ must be added manually.
            vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/nvim-treesitter/runtime")

            require("nvim-treesitter").install(parsers)

            local no_indent_set = {}
            for _, ft in ipairs(no_ts_indent) do
                no_indent_set[ft] = true
            end

            vim.api.nvim_create_autocmd("FileType", {
                pattern = filetypes,
                callback = function(ev)
                    pcall(vim.treesitter.start)
                    if not no_indent_set[ev.match] then
                        vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
                    end
                end,
            })
        end,
    },
    {
        "nvim-treesitter/nvim-treesitter-context",
        opts = {},
    },
}
