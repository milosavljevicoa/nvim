local opt = vim.opt

-- Indentation: 4-space, global.
opt.tabstop = 4
opt.shiftwidth = 4
opt.softtabstop = 4
opt.expandtab = true

-- Line numbers.
opt.number = true
opt.relativenumber = true

-- Disable auto line wrapping.
opt.wrap = false

-- Appearance.
opt.termguicolors = true
opt.signcolumn = "yes"

-- Rounded borders on every unstyled float
opt.winborder = "rounded"

-- Do not sync to the system clipboard by default.
opt.clipboard = ""

-- Search.
opt.ignorecase = true
opt.smartcase = true
opt.hlsearch = true
opt.incsearch = true

-- Splits.
opt.splitright = true
opt.splitbelow = true

-- Persistent undo.
opt.undofile = true

-- Spell checking.
opt.spell = true
opt.spelllang = "en_us"

-- Treat uppercase .SQL the same as .sql (not matched by Neovim's default detection).
vim.filetype.add({ extension = { SQL = "sql" } })

-- netrw file explorer: tree listing, no banner, 25%-wide left split (for <leader>e).
vim.g.netrw_liststyle = 3
vim.g.netrw_banner = 0
vim.g.netrw_winsize = 25
