-- Capture: turn a range of lines on the modified side into a stored note.
--
-- Flow: the user visual-selects lines in codediff's modified (working) buffer
-- and hits the capture keymap. We read the selection, grab the verbatim lines
-- as the note's `snippet`, capture repo HEAD, then open the note editor float
-- (editor.lua) for the body. On save we write a draft note to the store
-- (spec 01); abandoning the float writes nothing.
--
-- The store is the single source of truth. This module only produces notes; it
-- does not own display (that is ghost.lua) and never reconstructs a note.

local editor = require("codediff_review.editor")
local store_api = require("codediff_review.store")
local repo = require("codediff_review.repo")
local ui = require("codediff_review.ui")

local M = {}

--- The last visual selection as a line range, from the '< / '> marks. Whole
--- lines regardless of column, since notes anchor to line ranges.
--- @return table|nil range { start, ["end"] } (1-based)
function M.visual_range()
    local start_line = vim.fn.line("'<")
    local end_line = vim.fn.line("'>")
    if start_line == 0 or end_line == 0 then
        return nil
    end
    if end_line < start_line then
        start_line, end_line = end_line, start_line
    end
    return { start = start_line, ["end"] = end_line }
end

--- Capture a note on a range of lines in the current (modified) buffer.
---
--- Guard clauses: a valid codediff session, the current buffer being the
--- session's modified side, and a non-blank range. Any failure notifies and
--- no-ops (modified-side-only guard — requirement/constraint).
---
--- @param session table codediff session snapshot (get_session result)
--- @param range table|nil { start, ["end"] } (1-based)
--- @param on_saved fun()|nil called after a note is successfully stored, so the
---        caller can redraw ghost text. Not called on cancel.
function M.capture(session, range, on_saved)
    if not session or not session.modified then
        ui.warn("No active diff session.")
        return
    end

    local cur_buf = vim.api.nvim_get_current_buf()
    if cur_buf ~= session.modified.bufnr then
        ui.warn("Notes can only be captured on the modified (working) side.")
        return
    end

    if not range then
        ui.warn("Make a visual selection first.")
        return
    end

    -- Resolve the repo-relative file path. codediff gives modified.path; fall
    -- back to deriving it from the buffer name relative to the git root.
    local file = session.modified.path
    local git_root = session.git_root
    if (not file or file == "") and git_root then
        local abs = vim.api.nvim_buf_get_name(cur_buf)
        file = abs:gsub("^" .. vim.pesc(git_root) .. "/", "")
    end
    if not file or file == "" then
        ui.warn("Could not resolve the modified file path.")
        return
    end

    local snippet_lines = vim.api.nvim_buf_get_lines(cur_buf, range.start - 1, range["end"], false)
    local snippet = table.concat(snippet_lines, "\n")
    if snippet:match("^%s*$") then
        -- Nothing to find the note by later: it would be orphaned at once.
        ui.warn("Select at least one non-blank line.")
        return
    end
    local head_commit = git_root and repo.head_commit(git_root) or ""

    -- Resolved before the float opens, so a missing repo cannot cost typed text.
    local root = repo.git_root(vim.api.nvim_buf_get_name(cur_buf))
    if not root then
        ui.warn("Not inside a git repository.")
        return
    end

    editor.open({
        title = editor.location_title("New note", file, range),
        range = range,
        on_save = function(text)
            store_api.add(store_api.load(root), {
                file = file,
                range = range,
                snippet = snippet,
                text = text,
                head_commit = head_commit,
            })
            if on_saved then
                on_saved()
            end
        end,
    })
end

return M
