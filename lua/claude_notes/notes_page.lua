-- The content of the notes buffer: turns notes into a page of text and
-- highlights. It touches no buffer; notes_buffer.lua draws the page.
--
-- A page is { lines, spans, bars, line_hls, line_to_id }: the text, the
-- highlighted byte ranges, the state-bar and whole-line highlights of 0-based
-- rows, and the id of the note shown on each 1-based line.

local notes_api = require("claude_notes.notes")
local snippet = require("claude_notes.snippet")
local ui = require("claude_notes.ui")

local M = {}

local MAX_SNIPPET_LINES = 8
local INDENT = "   " -- room for the state bar

local function new_page()
    return { lines = {}, spans = {}, bars = {}, line_hls = {}, line_to_id = {} }
end

-- Rows are { text, highlight } chunks, so highlights come from what was rendered
-- rather than from matching the text afterwards.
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

local function add_hint(page, key, description)
    add_row(page, vim.list_extend({ { " " } }, ui.key_hints({ { key, description } })))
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
        page.line_hls[#page.lines] = "ClaudeNotesCode"
        add_note_row(page, note, state, { { number, "ClaudeNotesLineNr" }, { row.text } })
    end
    if hidden > 0 then
        page.line_hls[#page.lines] = "ClaudeNotesCode"
        local more = (" "):rep(number_width + 2) .. "… " .. ui.plural(hidden, "more line")
        add_note_row(page, note, state, { { more, "ClaudeNotesHelp" } })
    end
end

local function add_note(page, root, note, orphaned)
    local state = ui.state_of(root, note, orphaned)
    local header = { { ui.range_label(note.range), "ClaudeNotesRange" } }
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
    heading[#heading + 1] = { name, "ClaudeNotesFile" }
    if dir ~= "." then
        heading[#heading + 1] = { "  " .. dir .. "/", "ClaudeNotesHelp" }
    end
    heading[#heading + 1] = { "  " .. ui.plural(#group.notes, "note"), "ClaudeNotesHelp" }
    return heading
end

local function add_groups(page, root, groups, orphaned)
    for _, group in ipairs(groups) do
        page.line_hls[#page.lines] = "ClaudeNotesHeading"
        add_row(page, file_heading(group))
        for _, note in ipairs(group.notes) do
            add_note(page, root, note, orphaned)
        end
    end
end

local function add_empty_state(page, sent_count)
    if sent_count > 0 then
        add_row(page, { { (" Nothing left to send: %s already sent."):format(ui.plural(sent_count, "note")) } })
        add_hint(page, "<Tab>", "read the sent notes")
        add_hint(page, "<leader>nP", "clear the sent notes")
        return
    end
    add_row(page, { { " No notes yet." } })
    add_hint(page, "<leader>nn", "note on a line or selection, in any file or diff")
    add_hint(page, "<leader>gc", "open the diff")
end

--- The page of sent notes.
--- @param root string absolute repo root
--- @param sent table[] note records
--- @return table page
function M.sent(root, sent)
    local page = new_page()
    if #sent == 0 then
        add_row(page, { { " No sent notes." } })
        add_hint(page, "<Tab>", "back to the drafts")
    end
    add_groups(page, root, notes_api.group_by_file(sent), false)
    return page
end

--- The page of drafts, with orphaned ones in their own group.
--- @param root string absolute repo root
--- @param anchored table[] note records
--- @param orphaned table[] note records
--- @param sent_count integer
--- @return table page
function M.drafts(root, anchored, orphaned, sent_count)
    local page = new_page()
    if #anchored == 0 and #orphaned == 0 then
        add_empty_state(page, sent_count)
        return page
    end

    add_groups(page, root, notes_api.group_by_file(anchored), false)
    if #orphaned > 0 then
        local heading = (" %s Orphaned"):format(ui.STATES.orphaned.icon)
        add_row(page, {
            { heading, "ClaudeNotesOrphan" },
            { "  code no longer found, so these won't be sent", "ClaudeNotesHelp" },
        })
        add_row(page)
        add_groups(page, root, notes_api.group_by_file(orphaned), true)
    end
    return page
end

return M
