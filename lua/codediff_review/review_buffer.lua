-- Review / submit buffer (spec 03): a scratch buffer that is the "submit screen".
--
-- It renders every draft note grouped by file (orphaned notes in their own
-- clearly-separated group) with its code and full text, and supports, keyed on
-- the note under the cursor:
--   * <CR> -> jump to the note's code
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
local store_api = require("codediff_review.store")
local submit = require("codediff_review.submit")
local ui = require("codediff_review.ui")

local M = {}

local FILETYPE = "codediff-review"
local NS = vim.api.nvim_create_namespace("codediff-review-ui")
local MAX_SNIPPET_LINES = 8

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
    return { lines = {}, spans = {}, line_to_id = {} }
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

local function add_note(page, root, note, orphaned)
    local header = { { "   " }, { ui.range_label(note.range), "CodeDiffReviewRange" } }
    local state = ui.state_of(root, note, orphaned)
    if state == ui.STATES.sending then
        header[#header + 1] = { ("  %s %s…"):format(state.icon, state.label), state.hl }
    end
    add_row(page, header, note.id)

    local snippet = vim.split(note.snippet or "", "\n", { plain = true })
    for i = 1, math.min(#snippet, MAX_SNIPPET_LINES) do
        add_row(page, { { "   │ " .. snippet[i], "CodeDiffReviewSnippet" } }, note.id)
    end
    if #snippet > MAX_SNIPPET_LINES then
        local hidden = ("   │ … %d more"):format(#snippet - MAX_SNIPPET_LINES)
        add_row(page, { { hidden, "CodeDiffReviewSnippet" } }, note.id)
    end

    for _, line in ipairs(vim.split(note.text or "", "\n", { plain = true })) do
        add_row(page, { { "   " .. line } }, note.id)
    end
    add_row(page)
end

local function add_groups(page, root, groups, orphaned)
    for _, group in ipairs(groups) do
        add_row(page, { { " " .. group.file, "CodeDiffReviewFile" }, { "  " .. #group.notes, "CodeDiffReviewHelp" } })
        for _, note in ipairs(group.notes) do
            add_note(page, root, note, orphaned)
        end
    end
end

local function plural(count, noun)
    return ("%d %s%s"):format(count, noun, count == 1 and "" or "s")
end

local function add_header(page, draft_count, file_count, orphan_count)
    local title = {
        { " Review", "CodeDiffReviewTitle" },
        { (" · %s · %s"):format(plural(draft_count, "draft"), plural(file_count, "file")), "CodeDiffReviewHelp" },
    }
    if orphan_count > 0 then
        title[#title + 1] = { (" · %d orphaned"):format(orphan_count), "CodeDiffReviewOrphan" }
    end
    add_row(page, title)

    local help = {}
    for _, key in ipairs({ { "⏎", "jump" }, { "e", "edit" }, { "d", "delete" }, { "s", "submit" }, { "q", "close" } }) do
        help[#help + 1] = { " " .. key[1], "CodeDiffReviewKey" }
        help[#help + 1] = { " " .. key[2] .. " ", "CodeDiffReviewHelp" }
    end
    add_row(page, help)
    add_row(page)
end

local function build_page(root, anchored, orphaned)
    local page = new_page()
    local groups = doc.group_by_file(anchored)
    add_header(page, #anchored, #groups, #orphaned)

    if #anchored == 0 and #orphaned == 0 then
        add_row(page, { { " (no draft notes)", "CodeDiffReviewHelp" } })
        return page
    end

    add_groups(page, root, groups, false)
    if #orphaned > 0 then
        local heading = (" %s Orphaned · code no longer found, won't be sent"):format(ui.STATES.orphaned.icon)
        add_row(page, { { heading, "CodeDiffReviewOrphan" } })
        add_row(page)
        add_groups(page, root, doc.group_by_file(orphaned), true)
    end
    return page
end

local function rerender(bufnr)
    local view = views[bufnr]
    if not view or not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end
    local anchored, orphaned = split_drafts(collect.collect(store_api.load(view.root)))
    local page = build_page(view.root, anchored, orphaned)
    view.line_to_id = page.line_to_id

    vim.bo[bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, page.lines)
    vim.bo[bufnr].modifiable = false

    vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
    for _, span in ipairs(page.spans) do
        vim.api.nvim_buf_set_extmark(bufnr, NS, span.row, span.from, { end_col = span.to, hl_group = span.hl })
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

local function set_keymaps(bufnr)
    local function map(lhs, action, desc)
        vim.keymap.set("n", lhs, function()
            action(views[bufnr])
        end, { buffer = bufnr, silent = true, nowait = true, desc = desc })
    end
    map("<CR>", on_note(jump_to_note), "Review: jump to code")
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

-- Start on the first note, so the note keys work right away.
local function focus_first_note(bufnr)
    for line = 1, vim.api.nvim_buf_line_count(bufnr) do
        if views[bufnr].line_to_id[line] then
            vim.api.nvim_win_set_cursor(0, { line, 0 })
            return
        end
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
    rerender(bufnr)

    -- Full width along the bottom: a third column would squeeze the diff panes.
    vim.cmd(("botright %dsplit"):format(math.floor(vim.o.lines * 0.4)))
    vim.api.nvim_win_set_buf(0, bufnr)
    set_window_options(0)
    focus_first_note(bufnr)
end

return M
