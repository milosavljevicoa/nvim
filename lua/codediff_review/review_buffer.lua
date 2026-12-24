-- Review / submit buffer (spec 03): a scratch buffer that is the "submit screen".
--
-- It renders every draft note grouped by file (orphaned notes in their own
-- clearly-separated group) with its code and full text, and supports, keyed on
-- the note under the cursor:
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

local actions = require("codediff_review.actions")
local collect = require("codediff_review.collect")
local doc = require("codediff_review.doc")
local snippet = require("codediff_review.snippet")
local store_api = require("codediff_review.store")
local submit = require("codediff_review.submit")
local ui = require("codediff_review.ui")

local M = {}

local FILETYPE = "codediff-review"
local NS = vim.api.nvim_create_namespace("codediff-review-ui")
local MAX_SNIPPET_LINES = 8
local INDENT = "   " -- room for the state bar
local KEY_HINTS = ui.key_hints({
    { "⏎", "jump" },
    { "]n [n", "next/prev" },
    { "e", "edit" },
    { "d", "delete" },
    { "s", "submit" },
    { "q", "close" },
})

-- views[bufnr] = { root, line_to_id }: which repo a rendered buffer is for, and
-- the note id shown on each 1-based line. Kept per-bufnr so a stale buffer never
-- drives a mutation.
local views = {}

local function split_drafts(entries)
    local anchored = {}
    local orphaned = {}
    for _, entry in ipairs(entries) do
        if entry.note.status == store_api.STATUS.DRAFT then
            local bucket = entry.orphaned and orphaned or anchored
            bucket[#bucket + 1] = entry.note
        end
    end
    return anchored, orphaned
end

-- A page collects rows of { text, highlight } chunks, so highlights come from
-- what was rendered rather than from matching the text afterwards.
local function new_page()
    return { lines = {}, spans = {}, bars = {}, code_rows = {}, line_to_id = {} }
end

local function add_row(page, chunks, note_id)
    local text = ""
    for _, chunk in ipairs(chunks or {}) do
        local from = #text
        text = text .. chunk[1]
        if chunk[2] then
            page.spans[#page.spans + 1] = { row = #page.lines, from = from, to = #text, hl = chunk[2] }
        end
    end
    page.lines[#page.lines + 1] = text
    page.line_to_id[#page.lines] = note_id
end

-- A row of a note: indented, with the note's state-coloured bar beside it.
local function add_note_row(page, note, state, chunks)
    page.bars[#page.lines] = state.hl
    table.insert(chunks, 1, { INDENT })
    add_row(page, chunks, note.id)
end

local function add_snippet(page, note, state)
    local rows, hidden = snippet.rows(note, MAX_SNIPPET_LINES)
    local number_width = #tostring(note.range["end"])
    for i, row in ipairs(rows) do
        local number = ("%" .. number_width .. "d  "):format(note.range.start + i - 1)
        local code_from = #INDENT + #number
        for _, span in ipairs(row.spans) do
            page.spans[#page.spans + 1] =
                { row = #page.lines, from = code_from + span.from, to = code_from + span.to, hl = span.hl }
        end
        page.code_rows[#page.code_rows + 1] = #page.lines
        add_note_row(page, note, state, { { number, "CodeDiffReviewLineNr" }, { row.text } })
    end
    if hidden > 0 then
        page.code_rows[#page.code_rows + 1] = #page.lines
        local more = (" "):rep(number_width + 2) .. "… " .. ui.plural(hidden, "more line")
        add_note_row(page, note, state, { { more, "CodeDiffReviewHelp" } })
    end
end

local function add_note(page, root, note, orphaned)
    local state = ui.state_of(root, note, orphaned)
    local header = { { ui.range_label(note.range), "CodeDiffReviewRange" } }
    if state ~= ui.STATES.draft then
        local label = state == ui.STATES.sending and state.label .. "…" or state.label
        header[#header + 1] = { "  " }
        header[#header + 1] = { (" %s %s "):format(state.icon, label), state.badge_hl }
    end
    add_note_row(page, note, state, header)
    add_snippet(page, note, state)
    for _, line in ipairs(vim.split(note.text or "", "\n", { plain = true })) do
        add_note_row(page, note, state, { { line } })
    end
    add_row(page)
end

-- " <icon> user.lua  src/  2 notes"
local function file_heading(group)
    local name = vim.fs.basename(group.file)
    local dir = vim.fs.dirname(group.file)
    local heading = { { " " } }
    local has_icons, devicons = pcall(require, "nvim-web-devicons")
    if has_icons then
        local icon, hl = devicons.get_icon(name, nil, { default = true })
        heading[#heading + 1] = { icon .. " ", hl }
    end
    heading[#heading + 1] = { name, "CodeDiffReviewFile" }
    if dir ~= "." then
        heading[#heading + 1] = { "  " .. dir .. "/", "CodeDiffReviewHelp" }
    end
    heading[#heading + 1] = { "  " .. ui.plural(#group.notes, "note"), "CodeDiffReviewHelp" }
    return heading
end

local function add_groups(page, root, groups, orphaned)
    for _, group in ipairs(groups) do
        add_row(page, file_heading(group))
        for _, note in ipairs(group.notes) do
            add_note(page, root, note, orphaned)
        end
    end
end

local function add_empty_state(page, sent_count)
    if sent_count > 0 then
        add_row(page, { { (" Nothing left to send: %s already sent."):format(ui.plural(sent_count, "note")) } })
        add_row(page, vim.list_extend({ { " " } }, ui.key_hints({ { "<leader>gP", "clear the sent notes" } })))
        return
    end
    add_row(page, { { " No notes yet." } })
    add_row(page, vim.list_extend({ { " " } }, ui.key_hints({ { "<leader>gc", "open the diff" } })))
    add_row(page, vim.list_extend({ { " " } }, ui.key_hints({ { "<leader>gn", "note on a line or selection there" } })))
end

local function build_page(root, anchored, orphaned, sent_count)
    local page = new_page()
    if #anchored == 0 and #orphaned == 0 then
        add_empty_state(page, sent_count)
        return page
    end

    add_groups(page, root, doc.group_by_file(anchored), false)
    if #orphaned > 0 then
        local heading = (" %s Orphaned"):format(ui.STATES.orphaned.icon)
        add_row(page, {
            { heading, "CodeDiffReviewOrphan" },
            { "  code no longer found, so these won't be sent", "CodeDiffReviewHelp" },
        })
        add_row(page)
        add_groups(page, root, doc.group_by_file(orphaned), true)
    end
    return page
end

-- Counts and keys live in the winbar, so they stay visible while scrolling.
local function winbar(draft_count, orphan_count, sent_count)
    local chunks = {
        { " Review ", "CodeDiffReviewTitle" },
        { (" %s %s "):format(ui.STATES.draft.icon, ui.plural(draft_count, "draft")), ui.STATES.draft.badge_hl },
    }
    if orphan_count > 0 then
        local text = (" %s %d orphaned "):format(ui.STATES.orphaned.icon, orphan_count)
        vim.list_extend(chunks, { { " " }, { text, ui.STATES.orphaned.badge_hl } })
    end
    if sent_count > 0 then
        local text = (" %s %d sent "):format(ui.STATES.sent.icon, sent_count)
        vim.list_extend(chunks, { { " " }, { text, ui.STATES.sent.badge_hl } })
    end
    chunks[#chunks + 1] = { "%=%<" } -- a narrow window cuts the keys, not the counts
    vim.list_extend(chunks, KEY_HINTS)

    local parts = {}
    for _, chunk in ipairs(chunks) do
        parts[#parts + 1] = ("%%#%s#%s"):format(chunk[2] or "WinBar", chunk[1])
    end
    return table.concat(parts)
end

local function decorate(bufnr, page)
    local function mark(row, col, opts)
        vim.api.nvim_buf_set_extmark(bufnr, NS, row, col, opts)
    end
    vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
    for _, span in ipairs(page.spans) do
        mark(span.row, span.from, { end_col = span.to, hl_group = span.hl })
    end
    for _, row in ipairs(page.code_rows) do
        mark(row, 0, { line_hl_group = "CodeDiffReviewCode" })
    end
    for row, hl in pairs(page.bars) do
        mark(row, 0, {
            virt_text = { { "▎", hl } },
            virt_text_win_col = 1,
            virt_text_repeat_linebreak = true, -- continue beside wrapped text
            hl_mode = "combine",
        })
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
    local anchored, orphaned = split_drafts(entries)
    local sent_count = #entries - #anchored - #orphaned
    local page = build_page(view.root, anchored, orphaned, sent_count)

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

    vim.bo[bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, page.lines)
    vim.bo[bufnr].modifiable = false
    decorate(bufnr, page)

    local bar = winbar(#anchored, #orphaned, sent_count)
    for win, cursor in pairs(cursors) do
        vim.api.nvim_set_option_value("winbar", bar, { scope = "local", win = win })
        vim.api.nvim_win_set_cursor(win, { line_after_redraw(view, #page.lines, cursor.line, cursor.id), 0 })
    end
end

--- Rebuild every open review buffer from the store.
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
    local anchored = split_drafts(collect.collect(store_api.load(view.root)))
    submit.submit(view.root, anchored)
end

local function goto_note(view, forward)
    local starts = note_starts(view, vim.api.nvim_buf_line_count(0))
    if #starts == 0 then
        ui.warn("No notes to move to.")
        return
    end
    local cursor = vim.api.nvim_win_get_cursor(0)[1]
    local target = forward and starts[1] or starts[#starts] -- wrap around
    for i = 1, #starts do
        local start = forward and starts[i] or starts[#starts + 1 - i]
        if (forward and start.line > cursor) or (not forward and start.line < cursor) then
            target = start
            break
        end
    end
    vim.api.nvim_win_set_cursor(0, { target.line, 0 })
end

local function set_keymaps(bufnr)
    local function map(lhs, action, desc)
        vim.keymap.set("n", lhs, function()
            action(views[bufnr])
        end, { buffer = bufnr, silent = true, nowait = true, desc = desc })
    end
    map("<CR>", on_note(jump_to_note), "Review: jump to code")
    map("]n", function(view)
        goto_note(view, true)
    end, "Review: next note")
    map("[n", function(view)
        goto_note(view, false)
    end, "Review: previous note")
    map("e", on_note(actions.edit), "Review: edit note")
    map("d", on_note(actions.delete), "Review: delete note")
    map("s", submit_batch, "Review: submit batch")
    vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = bufnr, silent = true, desc = "Review: close" })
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
    }
    for name, value in pairs(options) do
        vim.api.nvim_set_option_value(name, value, { scope = "local", win = win })
    end
end

-- Focus the repo's review buffer if one is already on screen.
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

--- Open (or reuse) the review/submit buffer for a repo in a split.
--- @param root string absolute repo root
function M.open(root)
    ui.ensure_highlights()
    if focus_existing(root) then
        return
    end
    local bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[bufnr].bufhidden = "wipe"
    vim.bo[bufnr].filetype = FILETYPE
    vim.api.nvim_buf_set_name(bufnr, "codediff-review://" .. vim.fn.sha256(root):sub(1, 8))

    views[bufnr] = { root = root, line_to_id = {} }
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
    -- Drawn once it is on screen: that also sets the winbar and puts the cursor
    -- on the first note, so the note keys work right away.
    rerender(bufnr)
end

return M
