-- Document assembly: turn a batch of notes into the single markdown
-- document sent to Claude as a prompt.
--
-- This module is PURE: it takes plain note records and returns a string. It does
-- no IO, spawns no process, and reads nothing out of a buffer. That keeps the
-- exact document format deterministic and unit-testable.
--
-- Format (stable so it can be asserted in tests):
--
--   <preamble line>
--
--   ## <file A>
--
--   @<file A>#L<start>-L<end>
--   ```
--   <snippet>
--   ```
--   <note text>
--
--   @<file A>#L<start>-L<end>
--   ...
--
--   ## <file B>
--   ...
--
-- Files are sorted by path; notes within a file by start line. The `@path#Lx-Ly`
-- mention makes the location machine-resolvable by Claude's own tooling; the
-- fenced snippet keeps the comment intelligible even if the file has drifted.

local notes_api = require("claude_notes.notes")

local M = {}

M.PREAMBLE = "Address the following notes on the code:"

-- A fence must be longer than any backtick run it encloses, or a snippet that
-- itself contains a fence (e.g. from a markdown file) would close it early.
function M.fence_for(snippet)
    local longest = 2
    for run in snippet:gmatch("`+") do
        longest = math.max(longest, #run)
    end
    return ("`"):rep(longest + 1)
end

local function location_ref(note)
    return string.format("@%s#L%d-L%d", note.file, note.range.start, note.range["end"])
end

local function append_note(lines, note)
    local snippet = note.snippet or ""
    local fence = M.fence_for(snippet)
    lines[#lines + 1] = location_ref(note)
    lines[#lines + 1] = fence
    for _, snippet_line in ipairs(vim.split(snippet, "\n", { plain = true })) do
        lines[#lines + 1] = snippet_line
    end
    lines[#lines + 1] = fence
    for _, text_line in ipairs(vim.split(note.text or "", "\n", { plain = true })) do
        lines[#lines + 1] = text_line
    end
end

--- Assemble the document from a batch of notes.
--- @param notes table[] note records to include (already filtered by the caller)
--- @return string markdown document (empty string if no notes)
function M.build(notes)
    if #notes == 0 then
        return ""
    end

    local lines = { M.PREAMBLE }
    for _, group in ipairs(notes_api.group_by_file(notes)) do
        lines[#lines + 1] = ""
        lines[#lines + 1] = "## " .. group.file
        for _, note in ipairs(group.notes) do
            lines[#lines + 1] = ""
            append_note(lines, note)
        end
    end

    return table.concat(lines, "\n")
end

return M
