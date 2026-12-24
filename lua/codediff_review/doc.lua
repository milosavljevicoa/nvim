-- Review-doc assembly (spec 03): turn a batch of notes into the single markdown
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

local M = {}

M.PREAMBLE = "Address the following review comments on your changes:"

-- A fence must be longer than any backtick run it encloses, or a snippet that
-- itself contains a fence (e.g. from a markdown file) would close it early.
local function fence_for(snippet)
    local longest = 2
    for run in snippet:gmatch("`+") do
        longest = math.max(longest, #run)
    end
    return ("`"):rep(longest + 1)
end
M.fence_for = fence_for

local function location_ref(note)
    return string.format("@%s#L%d-L%d", note.file, note.range.start, note.range["end"])
end

-- Group notes by file into a path-sorted list of { file, notes } where each
-- file's notes are sorted by start line. Pure: does not mutate the input notes.
local function group_by_file(notes)
    local by_file = {}
    for _, note in ipairs(notes) do
        local bucket = by_file[note.file]
        if not bucket then
            bucket = {}
            by_file[note.file] = bucket
        end
        bucket[#bucket + 1] = note
    end

    local files = {}
    for file in pairs(by_file) do
        files[#files + 1] = file
    end
    table.sort(files)

    local groups = {}
    for _, file in ipairs(files) do
        local bucket = by_file[file]
        table.sort(bucket, function(a, b)
            if a.range.start ~= b.range.start then
                return a.range.start < b.range.start
            end
            return a.id < b.id
        end)
        groups[#groups + 1] = { file = file, notes = bucket }
    end
    return groups
end
M.group_by_file = group_by_file

local function append_note(lines, note)
    local snippet = note.snippet or ""
    local fence = fence_for(snippet)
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

--- Assemble the review document from a batch of notes.
--- @param notes table[] note records to include (already filtered by the caller)
--- @return string markdown document (empty string if no notes)
function M.build(notes)
    if #notes == 0 then
        return ""
    end

    local lines = { M.PREAMBLE }
    for _, group in ipairs(group_by_file(notes)) do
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
