-- Notes buffer: a scratch buffer that is the "submit screen".
--
-- It has two views, switched with <Tab>: every draft note grouped by file
-- (orphaned notes in their own clearly-separated group), and the sent notes. Each
-- note comes with its code and full text. Keyed on the note under the cursor:
--   * <CR> -> jump to the note's code
--   * ]n / [n -> next / previous note
--   * e    -> edit the note
--   * d    -> delete the note
--   * s    -> submit the batch of DRAFT, non-orphaned notes (submit.lua)
--   * q    -> close the buffer
--
-- The store is the single source of truth: the buffer is rebuilt from it after
-- every mutation and is itself non-modifiable, so a note is never read back out
-- of buffer text.

local actions = require("claude_notes.actions")
local collect = require("claude_notes.collect")
local notes_api = require("claude_notes.notes")
local notes_page = require("claude_notes.notes_page")
local store_api = require("claude_notes.store")
local submit = require("claude_notes.submit")
local ui = require("claude_notes.ui")

local M = {}

local FILETYPE = "claude-notes"
local NS = vim.api.nvim_create_namespace("claude-notes-ui")
local ACTIVE_NS = vim.api.nvim_create_namespace("claude-notes-active")
local ACTIVE_BAR_PRIORITY = 5000 -- over the regular bar
-- Most useful first: a narrow window drops them from the end.
local KEYS = {
    { "s", "send to Claude" },
    { "Tab", "drafts/sent" },
    { "⏎", "jump" },
    { "e", "edit" },
    { "d", "delete" },
    { "]n [n", "next/prev" },
    { "q", "close" },
}

-- views[bufnr] = { root, showing, line_to_id, bars, counts }: which repo a rendered
-- buffer is for, whether it shows the "draft" or "sent" notes, the note id shown
-- on each 1-based line, the bar highlight of each 0-based row, and the number of
-- notes per state. Kept per-bufnr so a stale buffer never drives a mutation.
local views = {}

local function split_by_state(entries)
    local anchored, orphaned, sent = {}, {}, {}
    for _, entry in ipairs(entries) do
        if entry.note.status == store_api.STATUS.DRAFT then
            local bucket = entry.orphaned and orphaned or anchored
            bucket[#bucket + 1] = entry.note
        else
            sent[#sent + 1] = entry.note
        end
    end
    return anchored, orphaned, sent
end

local function draw_bar(bufnr, ns, row, char, hl)
    vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
        virt_text = { { char, hl } },
        virt_text_win_col = 1,
        virt_text_repeat_linebreak = true, -- continue beside wrapped text
        hl_mode = "combine",
        priority = ns == ACTIVE_NS and ACTIVE_BAR_PRIORITY or nil,
    })
end

local function decorate(bufnr, page)
    local function mark(row, col, opts)
        vim.api.nvim_buf_set_extmark(bufnr, NS, row, col, opts)
    end
    vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
    for _, span in ipairs(page.spans) do
        mark(span.row, span.from, { end_col = span.to, hl_group = span.hl })
    end
    for row, hl in pairs(page.line_hls) do
        mark(row, 0, { line_hl_group = hl })
    end
    for row, hl in pairs(page.bars) do
        draw_bar(bufnr, NS, row, "▎", hl)
    end
end

-- Thicken the bar of the note under the cursor: the one e, d and <CR> act on.
local function mark_active_note(bufnr, line)
    local view = views[bufnr]
    vim.api.nvim_buf_clear_namespace(bufnr, ACTIVE_NS, 0, -1)
    local id = view.line_to_id[line]
    if not id then
        return
    end
    for row, hl in pairs(view.bars) do
        if view.line_to_id[row + 1] == id then
            draw_bar(bufnr, ACTIVE_NS, row, "▌", hl)
        end
    end
end

-- First line of each note, top to bottom.
local function note_starts(view, line_count)
    local starts = {}
    for line = 1, line_count do
        local id = view.line_to_id[line]
        if id and id ~= view.line_to_id[line - 1] then
            starts[#starts + 1] = { line = line, id = id }
        end
    end
    return starts
end

-- As a 'winbar' or 'statusline' value.
local function to_statusline(chunks)
    local parts = {}
    for _, chunk in ipairs(chunks) do
        parts[#parts + 1] = ("%%#%s#%s"):format(chunk[2], (chunk[1]:gsub("%%", "%%%%")))
    end
    return table.concat(parts)
end

--- Winbar of the window being drawn. Counts and keys live here, so they stay
--- visible while scrolling.
--- @return string
function M.winbar()
    local view = views[vim.api.nvim_get_current_buf()]
    if not view then
        return ""
    end
    local counts = view.counts
    local function tab(name, label)
        local state = ui.STATES[name]
        return { (" %s %s "):format(state.icon, label), view.showing == name and state.tab_hl or state.badge_hl }
    end
    local chunks = {
        { " Notes ", "ClaudeNotesTitle" },
        tab("draft", ui.plural(counts.draft, "draft")),
        { " ", "WinBar" },
        tab("sent", counts.sent .. " sent"),
    }
    if counts.orphaned > 0 then
        vim.list_extend(chunks, { { " ", "WinBar" }, tab("orphaned", counts.orphaned .. " orphaned") })
    end

    local room = vim.api.nvim_win_get_width(0) - ui.chunks_width(chunks) - 1
    local hints = {}
    for _, key in ipairs(KEYS) do
        local hint = ui.key_hints({ key })
        room = room - ui.chunks_width(hint)
        if room < 0 then
            break
        end
        vim.list_extend(hints, hint)
    end
    return to_statusline(chunks) .. "%#WinBar#%=" .. to_statusline(hints)
end

--- Statusline of the window being drawn: the repo, and which note the cursor is on.
--- @return string
function M.statusline()
    local view = views[vim.api.nvim_get_current_buf()]
    if not view then
        return ""
    end
    local repo_name = vim.fs.basename(view.root):gsub("%%", "%%%%")
    local starts = note_starts(view, vim.api.nvim_buf_line_count(0))
    local id = view.line_to_id[vim.api.nvim_win_get_cursor(0)[1]]
    local place = ""
    for i, start in ipairs(starts) do
        if start.id == id then
            place = ("note %d of %d "):format(i, #starts)
        end
    end
    return (" Notes · %s%%=%s"):format(repo_name, place)
end

-- Where the cursor belongs after a redraw: on the note it was on, or, when that
-- note is gone, on the one that took its place.
local function line_after_redraw(view, line_count, old_line, old_id)
    local starts = note_starts(view, line_count)
    for _, start in ipairs(starts) do
        if start.id == old_id then
            return start.line
        end
    end
    for _, start in ipairs(starts) do
        if start.line >= old_line then
            return start.line
        end
    end
    return starts[#starts] and starts[#starts].line or 1
end

local function rerender(bufnr)
    local view = views[bufnr]
    if not view or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end
    local entries = collect.collect(store_api.load(view.root))
    local anchored, orphaned, sent = split_by_state(entries)
    local page = view.showing == "sent" and notes_page.sent(view.root, sent)
        or notes_page.drafts(view.root, anchored, orphaned, #sent)

    local cursors = {}
    for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
        local line = vim.api.nvim_win_get_cursor(win)[1]
        local id = view.line_to_id[line]
        local start = line
        while id and view.line_to_id[start - 1] == id do
            start = start - 1
        end
        cursors[win] = { line = start, id = id }
    end
    view.line_to_id = page.line_to_id
    view.bars = page.bars
    view.counts = { draft = #anchored, orphaned = #orphaned, sent = #sent }

    vim.bo[bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, page.lines)
    vim.bo[bufnr].modifiable = false
    decorate(bufnr, page)

    for win, cursor in pairs(cursors) do
        local line = line_after_redraw(view, #page.lines, cursor.line, cursor.id)
        vim.api.nvim_win_set_cursor(win, { line, 0 })
        mark_active_note(bufnr, line)
        vim.api.nvim__redraw({ win = win, winbar = true, statusline = true })
    end
end

--- Rebuild every open notes buffer from the store.
function M.refresh()
    for bufnr in pairs(views) do
        rerender(bufnr)
    end
end

-- Wrap an action so it runs on the note under the cursor.
local function on_note(action)
    return function(view)
        local id = view.line_to_id[vim.api.nvim_win_get_cursor(0)[1]]
        if id then
            action(view.root, id)
        else
            ui.warn("Put the cursor on a note first.")
        end
    end
end

local function jump_to_note(root, id)
    local note = store_api.get(store_api.load(root), id)
    if note then
        actions.jump(root, note)
    end
end

local function submit_batch(view)
    local anchored = split_by_state(collect.collect(store_api.load(view.root)))
    submit.submit(view.root, anchored)
end

local function switch_view(bufnr)
    local view = views[bufnr]
    view.showing = view.showing == "sent" and "draft" or "sent"
    vim.api.nvim_win_set_cursor(0, { 1, 0 }) -- so the redraw lands on the first note
    view.line_to_id = {}
    rerender(bufnr)
end

-- `adjacent_line` is notes_api.next_line or notes_api.previous_line.
local function goto_note(view, adjacent_line)
    local lines = vim.tbl_map(function(start)
        return start.line
    end, note_starts(view, vim.api.nvim_buf_line_count(0)))
    local target = adjacent_line(lines, vim.api.nvim_win_get_cursor(0)[1])
    if not target then
        ui.warn("No notes to move to.")
        return
    end
    vim.api.nvim_win_set_cursor(0, { target, 0 })
end

local function set_keymaps(bufnr)
    local function map(lhs, action, desc)
        vim.keymap.set("n", lhs, function()
            action(views[bufnr])
        end, { buffer = bufnr, silent = true, nowait = true, desc = desc })
    end
    map("<Tab>", function()
        switch_view(bufnr)
    end, "Notes: switch between drafts and sent")
    map("<CR>", on_note(jump_to_note), "Notes: jump to code")
    map("]n", function(view)
        goto_note(view, notes_api.next_line)
    end, "Notes: next note")
    map("[n", function(view)
        goto_note(view, notes_api.previous_line)
    end, "Notes: previous note")
    map("e", on_note(actions.edit), "Notes: edit note")
    map("d", on_note(actions.delete), "Notes: delete note")
    map("s", submit_batch, "Notes: send drafts to Claude")
    vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = bufnr, silent = true, desc = "Notes: close" })
end

local function set_window_options(win)
    local options = {
        number = false,
        relativenumber = false,
        signcolumn = "no",
        spell = false,
        wrap = true,
        linebreak = true,
        breakindent = true,
        cursorline = true,
        winbar = "%{%v:lua.require'claude_notes.notes_buffer'.winbar()%}",
        statusline = "%{%v:lua.require'claude_notes.notes_buffer'.statusline()%}",
    }
    for name, value in pairs(options) do
        vim.api.nvim_set_option_value(name, value, { scope = "local", win = win })
    end
end

-- Focus the repo's notes buffer if one is already on screen.
local function focus_existing(root)
    for bufnr, view in pairs(views) do
        local win = view.root == root and vim.fn.win_findbuf(bufnr)[1]
        if win then
            vim.api.nvim_set_current_win(win)
            rerender(bufnr)
            return true
        end
    end
    return false
end

--- Open (or reuse) the notes buffer for a repo in a split.
--- @param root string absolute repo root
function M.open(root)
    ui.ensure_highlights()
    if focus_existing(root) then
        return
    end
    local bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[bufnr].bufhidden = "wipe"
    vim.bo[bufnr].filetype = FILETYPE
    vim.api.nvim_buf_set_name(bufnr, ("claude-notes://%s/Notes"):format(vim.fn.sha256(root):sub(1, 8)))
    vim.b[bufnr].claude_notes_root = root -- for repo.git_root()

    views[bufnr] = {
        root = root,
        showing = "draft",
        line_to_id = {},
        bars = {},
        counts = { draft = 0, orphaned = 0, sent = 0 },
    }
    vim.api.nvim_create_autocmd("CursorMoved", {
        buffer = bufnr,
        callback = function()
            mark_active_note(bufnr, vim.api.nvim_win_get_cursor(0)[1])
        end,
    })
    vim.api.nvim_create_autocmd("BufWipeout", {
        buffer = bufnr,
        once = true,
        callback = function()
            views[bufnr] = nil
        end,
    })

    set_keymaps(bufnr)

    -- Full width along the bottom: a third column would squeeze the diff panes.
    vim.cmd(("botright %dsplit"):format(math.floor(vim.o.lines * 0.4)))
    vim.api.nvim_win_set_buf(0, bufnr)
    set_window_options(0)
    -- Drawn once it is on screen: that also puts the cursor on the first note, so
    -- the note keys work right away.
    rerender(bufnr)
end

return M
