-- Minimal init for running the note-store unit tests headlessly.
-- Puts this config's lua/ and plenary on the runtimepath; nothing else loads.

local config_root = vim.fn.fnamemodify(vim.fn.getcwd(), ":p")
vim.opt.runtimepath:append(config_root)

local plenary = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.opt.runtimepath:append(plenary)

vim.cmd("runtime plugin/plenary.vim")
