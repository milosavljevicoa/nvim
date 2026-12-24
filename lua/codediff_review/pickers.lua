-- Telescope pickers (spec 03), modelled on the custom-picker idiom in
-- lua/plugins/telescope.lua:
--
--   * notes_picker   -> search every note (incl. orphaned); preview the body +
--                       snippet; select jumps to the note's file + line.
--   * session_picker -> choose among several running Claude sessions by
--                       terminal title + status when the match is ambiguous.
--
-- Both are thin UI over data the caller passes in; neither touches the store.

local actions = require("codediff_review.actions")
local doc = require("codediff_review.doc")
local ui = require("codediff_review.ui")

local M = {}

local function telescope_modules()
    return {
        pickers = require("telescope.pickers"),
        finders = require("telescope.finders"),
        conf = require("telescope.config").values,
        actions = require("telescope.actions"),
        action_state = require("telescope.actions.state"),
        previewers = require("telescope.previewers"),
    }
end

local MAX_LOCATION_WIDTH = 40

local function location_of(note)
    return ("%s:%d"):format(note.file, note.range.start)
end

-- Wide enough to line up the note texts, unless a path is very long.
local function location_width(entries)
    local width = 0
    for _, entry in ipairs(entries) do
        width = math.max(width, vim.fn.strdisplaywidth(location_of(entry.note)))
    end
    return math.min(width, MAX_LOCATION_WIDTH)
end

-- Returns the row text plus highlights for its state and location.
local function note_display(root, entry, width)
    local note = entry.note
    local state = ui.state_of(root, note, entry.orphaned)
    local tag = ("%s %-8s"):format(state.icon, state.label)
    local location = location_of(note)
    local padding = (" "):rep(width - vim.fn.strdisplaywidth(location))
    local text = ("%s  %s%s  %s"):format(tag, location, padding, ui.summary(note.text))
    return text,
        {
            { { 0, #tag }, state.hl },
            { { #tag + 2, #tag + 2 + #location }, "CodeDiffReviewFile" },
        }
end

-- Rendered as markdown, so the fenced snippet gets its own language's syntax.
local function note_preview_lines(root, entry)
    local note = entry.note
    local state = ui.state_of(root, note, entry.orphaned)
    local status = "**" .. state.label .. "**"
    if entry.orphaned then
        status = status .. " · this code is no longer in the file"
    end
    local snippet = note.snippet or ""
    local fence = doc.fence_for(snippet)
    local lines = {
        ("%s · %s"):format(note.file, ui.range_label(note.range)),
        status,
        "",
        fence .. (vim.filetype.match({ filename = note.file }) or ""),
    }
    vim.list_extend(lines, vim.split(snippet, "\n", { plain = true }))
    vim.list_extend(lines, { fence, "" })
    return vim.list_extend(lines, vim.split(note.text or "", "\n", { plain = true }))
end

--- Open a Telescope picker over all collected notes. Selecting one jumps to its
--- file + line.
--- @param entries table[] list of { note, orphaned } (from collect.collect)
--- @param root string absolute repo root (to resolve repo-relative paths)
function M.notes_picker(entries, root)
    local t = telescope_modules()
    ui.ensure_highlights()
    local width = location_width(entries)

    t.pickers
        .new({}, {
            prompt_title = "Review notes",
            finder = t.finders.new_table({
                results = entries,
                entry_maker = function(entry)
                    local note = entry.note
                    return {
                        value = entry,
                        display = function()
                            return note_display(root, entry, width)
                        end,
                        ordinal = table.concat({
                            ui.state_of(root, note, entry.orphaned).label,
                            note.file,
                            note.text or "",
                        }, " "),
                        filename = root .. "/" .. note.file,
                        lnum = note.range.start,
                    }
                end,
            }),
            sorter = t.conf.generic_sorter({}),
            previewer = t.previewers.new_buffer_previewer({
                title = "Note",
                define_preview = function(self, picker_entry)
                    vim.api.nvim_buf_set_lines(
                        self.state.bufnr,
                        0,
                        -1,
                        false,
                        note_preview_lines(root, picker_entry.value)
                    )
                    require("telescope.previewers.utils").highlighter(self.state.bufnr, "markdown")
                    vim.wo[self.state.winid].wrap = true
                    vim.wo[self.state.winid].conceallevel = 2 -- hide ** and code fences
                end,
            }),
            attach_mappings = function(prompt_bufnr)
                t.actions.select_default:replace(function()
                    local selection = t.action_state.get_selected_entry()
                    t.actions.close(prompt_bufnr)
                    if selection then
                        actions.jump(root, selection.value.note)
                    end
                end)
                return true
            end,
        })
        :find()
end

--- Open a Telescope picker over several candidate Claude sessions, calling
--- `on_choice(agent)` with the picked agent (or never, if the user aborts).
--- @param agents table[] herdr agents (already filtered to the repo)
--- @param on_choice fun(agent: table)
function M.session_picker(agents, on_choice)
    local t = telescope_modules()

    t.pickers
        .new({}, {
            prompt_title = "Send review to which Claude session?",
            finder = t.finders.new_table({
                results = agents,
                entry_maker = function(agent)
                    local title = agent.terminal_title_stripped or agent.terminal_title or agent.pane_id
                    return {
                        value = agent,
                        display = string.format("%s  [%s]  (%s)", title, agent.agent_status, agent.pane_id),
                        ordinal = title .. " " .. agent.pane_id,
                    }
                end,
            }),
            sorter = t.conf.generic_sorter({}),
            attach_mappings = function(prompt_bufnr)
                t.actions.select_default:replace(function()
                    local selection = t.action_state.get_selected_entry()
                    t.actions.close(prompt_bufnr)
                    if selection then
                        on_choice(selection.value)
                    end
                end)
                return true
            end,
        })
        :find()
end

return M
