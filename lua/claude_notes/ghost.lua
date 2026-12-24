-- Diff markers: a sign-column bar over each note's lines, and the note's text at
-- the end of its first line. Display-only — always redrawn from the store, and
-- never read back to reconstruct a note. The marks are only asked *where* a note
-- currently is, because they follow edits made since the last redraw.
--
-- The namespace is dedicated so we never collide with codediff's own extmarks.

local anchor = require("claude_notes.anchor")
local ui = require("claude_notes.ui")

local M = {}

M.NS = vim.api.nvim_create_namespace("claude-notes-ghost")

local SIGN = "▎"
-- Above gitsigns (6) and codediff's gutter signs, which share the one column.
local SIGN_PRIORITY = 200

-- placed[bufnr][extmark_id] = note id, for each note's main mark.
local placed = {}

local GAP = "  " -- between the code and the badge
local EOL = 1 -- nvim leaves a column before end-of-line text
local MIN_BADGE_TEXT = 8
local MAX_BADGE_TEXT = 60

-- Columns the note text may take after a line of code, so that it ends in "…"
-- instead of running off the window. nil when the buffer is not on screen.
local function text_room(bufnr, line, icon)
    local room
    for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
        local columns = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
        room = math.min(room or columns, columns)
    end
    if not room then
        return nil
    end
    local code = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)[1] or ""
    local code_width = vim.api.nvim_buf_call(bufnr, function()
        return vim.fn.strdisplaywidth(code) -- tabs depend on the buffer's tabstop
    end)
    local badge_padding = vim.fn.strdisplaywidth(icon) + 3
    return math.max(MIN_BADGE_TEXT, math.min(MAX_BADGE_TEXT, room - code_width - EOL - #GAP - badge_padding))
end

local function place(bufnr, root, note, range)
    local state = ui.state_of(root, note)
    local first, last = range.start - 1, range["end"] - 1 -- extmarks are 0-based

    local mark = vim.api.nvim_buf_set_extmark(bufnr, M.NS, first, 0, {
        end_row = last,
        end_col = 0,
        sign_text = SIGN,
        sign_hl_group = state.hl,
        priority = SIGN_PRIORITY,
        virt_text = {
            { GAP },
            {
                (" %s %s "):format(state.icon, ui.summary(note.text, text_room(bufnr, range.start, state.icon))),
                state.badge_hl,
            },
        },
        virt_text_pos = "eol",
        hl_mode = "combine",
    })
    placed[bufnr][mark] = note.id

    for row = first + 1, last do
        vim.api.nvim_buf_set_extmark(bufnr, M.NS, row, 0, {
            sign_text = SIGN,
            sign_hl_group = state.hl,
            priority = SIGN_PRIORITY,
        })
    end
end

--- Clear every mark this module placed in a buffer.
--- @param bufnr integer
function M.clear(bufnr)
    placed[bufnr] = nil
    if vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, M.NS, 0, -1)
    end
end

--- Redraw the markers for one file's notes onto a buffer, from the store.
--- Orphaned notes get no marker — they are not drawn on a guessed line.
---
--- @param store table store handle
--- @param bufnr integer modified-side buffer
--- @param file string repo-relative path of the file in that buffer
function M.render(store, bufnr, file)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end
    ui.ensure_highlights()
    M.clear(bufnr)
    placed[bufnr] = {}

    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    for _, entry in ipairs(anchor.classify(store, file, lines).anchored) do
        place(bufnr, store.git_root, entry.note, entry.range)
    end
end

-- Where each note is right now: { id, first, last } (1-based), top to bottom.
local function positions(bufnr)
    local result = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, M.NS, 0, -1, { details = true })) do
        local id = (placed[bufnr] or {})[mark[1]]
        if id then
            result[#result + 1] = { id = id, first = mark[2] + 1, last = (mark[4].end_row or mark[2]) + 1 }
        end
    end
    return result
end

--- The note covering a line. When several overlap, the one starting closest.
--- @param bufnr integer
--- @param line integer 1-based
--- @return string|nil note id
--- @return table|nil range { start, ["end"] } (1-based) where the note is now
function M.note_at(bufnr, line)
    local id, range
    for _, pos in ipairs(positions(bufnr)) do
        if pos.first <= line and line <= pos.last then
            id = pos.id
            range = { start = pos.first, ["end"] = pos.last }
        end
    end
    return id, range
end

--- A note's place among the buffer's notes, e.g. "2 of 3".
--- @param bufnr integer
--- @param id string note id
--- @return string|nil
function M.ordinal(bufnr, id)
    local all = positions(bufnr)
    for i, pos in ipairs(all) do
        if pos.id == id then
            return ("%d of %d"):format(i, #all)
        end
    end
end

--- First line of every note in a buffer, top to bottom.
--- @param bufnr integer
--- @return integer[] 1-based lines
function M.note_lines(bufnr)
    return vim.tbl_map(function(pos)
        return pos.first
    end, positions(bufnr))
end

return M
