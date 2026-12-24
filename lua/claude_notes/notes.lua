-- Ordering of notes and of the lines they are on, shared by every view.

local M = {}

--- Sort comparator: by file, then start line, then id.
function M.by_location(a, b)
    if a.file ~= b.file then
        return a.file < b.file
    end
    if a.range.start ~= b.range.start then
        return a.range.start < b.range.start
    end
    return a.id < b.id
end

--- Group notes by file, sorted by path and by start line within a file.
--- @param notes table[] note records
--- @return table[] groups list of { file, notes }
function M.group_by_file(notes)
    local sorted = vim.list_slice(notes)
    table.sort(sorted, M.by_location)

    local groups = {}
    for _, note in ipairs(sorted) do
        local group = groups[#groups]
        if not group or group.file ~= note.file then
            group = { file = note.file, notes = {} }
            groups[#groups + 1] = group
        end
        group.notes[#group.notes + 1] = note
    end
    return groups
end

--- The first line after `line`, wrapping to the top.
--- @param lines integer[] ascending
--- @param line integer
--- @return integer|nil nil when `lines` is empty
function M.next_line(lines, line)
    for _, candidate in ipairs(lines) do
        if candidate > line then
            return candidate
        end
    end
    return lines[1]
end

--- The last line before `line`, wrapping to the bottom.
--- @param lines integer[] ascending
--- @param line integer
--- @return integer|nil nil when `lines` is empty
function M.previous_line(lines, line)
    for i = #lines, 1, -1 do
        if lines[i] < line then
            return lines[i]
        end
    end
    return lines[#lines]
end

return M
