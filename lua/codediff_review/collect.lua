-- Collection surfaces (spec 03): read-only views over the note store.
--
--   * quickfix populate  -> one entry per note, so Trouble (<leader>xq) renders
--                           them grouped by file and ]q / [q navigate them.
--   * Telescope picker    -> search all notes with a body preview; select jumps
--                           to the note's file + line.
--
-- Both read the spec 01 store so they never diverge. The only thing written back
-- is a moved note's re-anchored range.
--
-- Orphaned status is computed on demand (never persisted), against the working
-- version of each file: its loaded buffer, or the file on disk when not open.

local anchor = require("codediff_review.anchor")
local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

-- Read a file the way a buffer would show it, so snippets captured from a
-- buffer still match: no BOM, and no CRs when every line is CRLF.
local function disk_lines(path)
    if vim.fn.filereadable(path) == 0 then
        return {}
    end
    local lines = vim.fn.readfile(path)
    if lines[1] then
        lines[1] = lines[1]:gsub("^\239\187\191", "")
    end
    for _, line in ipairs(lines) do
        if line:sub(-1) ~= "\r" then
            return lines
        end
    end
    return vim.tbl_map(function(line)
        return line:sub(1, -2)
    end, lines)
end

-- Loaded file buffers by resolved path, so symlinked roots still match.
local function loaded_buffers()
    local by_path = {}
    for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].buftype == "" then
            local path = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(bufnr))
            if path then
                by_path[path] = bufnr
            end
        end
    end
    return by_path
end

-- Re-anchor every note against the working files; returns the set of ids whose
-- snippet is gone (including notes whose file was deleted).
local function orphaned_ids(store)
    local buffers = loaded_buffers()
    local files = {}
    for _, note in ipairs(store_api.list(store)) do
        files[note.file] = true
    end

    local orphaned = {}
    for file in pairs(files) do
        local path = store.git_root .. "/" .. file
        local bufnr = buffers[vim.uv.fs_realpath(path)]
        local lines = bufnr and vim.api.nvim_buf_get_lines(bufnr, 0, -1, false) or disk_lines(path)
        for _, note in ipairs(anchor.classify(store, store_api, file, lines).orphaned) do
            orphaned[note.id] = true
        end
    end
    return orphaned
end

local function note_sort_key(a, b)
    if a.file ~= b.file then
        return a.file < b.file
    end
    if a.range.start ~= b.range.start then
        return a.range.start < b.range.start
    end
    return a.id < b.id
end

--- Every note in the store, sorted by file then start line, each tagged with its
--- live orphaned status.
--- @param store table store handle
--- @return table[] list of { note, orphaned = boolean }
function M.collect(store)
    local orphaned = orphaned_ids(store)
    local notes = store_api.list(store)
    table.sort(notes, note_sort_key)

    local entries = {}
    for _, note in ipairs(notes) do
        entries[#entries + 1] = { note = note, orphaned = orphaned[note.id] == true }
    end
    return entries
end

--- Populate the quickfix list with one entry per note. Trouble then groups them
--- by file; ]q / [q navigate. Reads the current repo's store.
--- @param root string absolute repo root
function M.populate_quickfix(root)
    local store = store_api.load(root)
    local entries = M.collect(store)

    local items = {}
    for _, entry in ipairs(entries) do
        local note = entry.note
        local state = ui.state_of(root, note, entry.orphaned)
        items[#items + 1] = {
            filename = root .. "/" .. note.file,
            lnum = note.range.start,
            text = ("[%s] %s"):format(state.label, ui.first_line(note.text)),
        }
    end

    vim.fn.setqflist({}, " ", { title = "CodeDiff Review notes", items = items })
    return #items
end

return M
