local map = vim.keymap.set

-- Navigation (Helix-style).
map({ "n", "x" }, "gl", "$", { desc = "Go to end of line" })
map({ "n", "x" }, "gs", "^", { desc = "Go to start of line" })
map({ "n", "x" }, "H", "zh", { desc = "Scroll left" })
map({ "n", "x" }, "L", "zl", { desc = "Scroll right" })
map({ "n", "x" }, "mm", "%", { desc = "Matching bracket" })
map({ "n", "x" }, "gp", "<C-^>", { desc = "Alternate file" })

-- Go to bottom. G alone is disabled as a safeguard against accidental jumps.
map("n", "GG", "G", { desc = "Go to bottom of file" })
map("n", "G", "<Nop>")

-- Copy & paste.
map("x", "<leader>yc", '"+y', { desc = "Copy to system clipboard" })
map({ "n", "x" }, "<leader>yy", "yiw", { desc = "Yank inner word" })
map({ "n", "x" }, "<leader>yp", "viwpgvy", { desc = "Paste over word, keep register" })
map({ "n", "x" }, "<leader>yP", "viwp", { desc = "Replace word with paste" })

local function copy_to_clipboard(text)
    vim.fn.setreg("+", text)
    vim.notify("Copied: " .. text)
end

-- Copy filename path (no line number) in normal mode.
map("n", "<leader>yr", function()
    copy_to_clipboard(vim.fn.expand("%:."))
end, { desc = "Copy file path" })

-- Copy a file:line reference for the visual selection (e.g. lua/config/keymaps.lua:L14-L17).
map("x", "<leader>yr", function()
    local file = vim.fn.expand("%:.")
    local lstart, lend = vim.fn.line("v"), vim.fn.line(".")
    if lstart > lend then
        lstart, lend = lend, lstart
    end
    local ref = lstart == lend and string.format("%s:L%d", file, lstart)
        or string.format("%s:L%d-L%d", file, lstart, lend)
    copy_to_clipboard(ref)
end, { desc = "Copy file:line reference" })

-- Exit insert mode.
map("i", "jk", "<Esc>", { desc = "Exit insert mode" })

-- Clear search highlight.
map("n", "<leader>'", "<cmd>noh<CR>", { desc = "Clear search highlight" })

-- Show the diagnostic under the cursor in a floating window.
map("n", "xc", function()
    vim.diagnostic.open_float({ scope = "cursor" })
end, { desc = "Show diagnostic at cursor" })

-- Quickfix list. ]q / [q wrap around at the ends.
map("n", "]q", function()
    if not pcall(vim.cmd.cnext) then vim.cmd.cfirst() end
end, { desc = "Next quickfix" })
map("n", "[q", function()
    if not pcall(vim.cmd.cprev) then vim.cmd.clast() end
end, { desc = "Previous quickfix" })
map("n", "]Q", "<cmd>clast<CR>", { desc = "Last quickfix" })
map("n", "[Q", "<cmd>cfirst<CR>", { desc = "First quickfix" })
map("n", "<leader>qo", "<cmd>copen<CR>", { desc = "Open quickfix" })
map("n", "<leader>qc", "<cmd>cclose<CR>", { desc = "Close quickfix" })

-- Spell checking.
map("n", "<leader>st", function()
    vim.opt.spell = not vim.opt.spell:get()
    vim.notify("Spell " .. (vim.opt.spell:get() and "on" or "off"))
end, { desc = "Toggle spell" })
map("n", "<leader>sn", "]s", { desc = "Next misspelled word" })
map("n", "<leader>sp", "[s", { desc = "Previous misspelled word" })
map("n", "<leader>sc", "<cmd>Telescope spell_suggest<CR>", { desc = "Suggest corrections" })
map("n", "<leader>sa", "zg", { desc = "Add word to dictionary" })

-- Tabs.
map("n", "<leader>tt", "<cmd>tabnew<CR>", { desc = "New tab" })
map("n", "<leader>tc", "<cmd>tabclose<CR>", { desc = "Close tab" })
map("n", "<leader>to", "<cmd>tabonly<CR>", { desc = "Close other tabs" })
map("n", "<leader>tn", "<cmd>tabnext<CR>", { desc = "Next tab" })
map("n", "<leader>tp", "<cmd>tabprevious<CR>", { desc = "Previous tab" })
map("n", "<leader>ts", "<cmd>tab split<CR>", { desc = "Open current file in new tab" })
map("n", "<leader>t>", "<cmd>tabmove +1<CR>", { desc = "Move tab right" })
map("n", "<leader>t<", "<cmd>tabmove -1<CR>", { desc = "Move tab left" })
