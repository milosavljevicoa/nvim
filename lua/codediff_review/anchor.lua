-- Re-anchoring: locate a stored note's captured `snippet` inside the current
-- modified-side buffer. Extmarks do not survive the diff closing or nvim
-- restarting, but the store does, so on every (re)open we search the live file
-- for each note's verbatim snippet and re-place it there.
--
-- This module is PURE: it operates on plain line arrays and note records. It
-- never touches a buffer, extmark, codediff, or the filesystem. That keeps the
-- re-anchoring algorithm unit-testable with fixed inputs.

local M = {}

-- Split a captured snippet into its component lines. The store holds the
-- snippet as a single "\n"-joined string (verbatim selected text), so we match
-- against the buffer the same way the lines were captured.
local function snippet_lines(snippet)
    if snippet == nil or snippet == "" then
        return {}
    end
    return vim.split(snippet, "\n", { plain = true })
end

-- Do the buffer lines starting at 1-based `at` equal `needle` exactly?
local function matches_at(haystack, needle, at)
    if at < 1 or (at + #needle - 1) > #haystack then
        return false
    end
    for offset = 1, #needle do
        if haystack[at + offset - 1] ~= needle[offset] then
            return false
        end
    end
    return true
end

--- Find where a captured snippet currently lives in the buffer lines.
---
--- Strategy (cheapest first):
---   1. Try the stored start line — the common case where nothing moved.
---   2. Otherwise scan the whole file for an exact multi-line match.
--- When several matches exist, prefer the one closest to the stored start, so
--- a note tends to re-anchor to "its" occurrence rather than a lookalike.
---
--- @param lines string[] current buffer lines (1-based array, no trailing nil)
--- @param snippet string the note's verbatim captured text
--- @param stored_range table { start = <1-based>, ["end"] = <1-based> }
--- @return table|nil range { start, ["end"] } (1-based) where the snippet now
---         sits, or nil if the snippet cannot be found (orphaned).
function M.find_snippet(lines, snippet, stored_range)
    local needle = snippet_lines(snippet)
    if #needle == 0 then
        return nil
    end

    local stored_start = stored_range and stored_range.start or 1

    -- Fast path: unchanged at the remembered location.
    if matches_at(lines, needle, stored_start) then
        return { start = stored_start, ["end"] = stored_start + #needle - 1 }
    end

    -- Full scan: collect every exact occurrence, keep the closest to where the
    -- note used to be.
    local best_start
    local best_distance
    for at = 1, #lines - #needle + 1 do
        if matches_at(lines, needle, at) then
            local distance = math.abs(at - stored_start)
            if best_distance == nil or distance < best_distance then
                best_start = at
                best_distance = distance
            end
        end
    end

    if best_start == nil then
        return nil
    end
    return { start = best_start, ["end"] = best_start + #needle - 1 }
end

--- Classify every note for a file against the current buffer lines, re-anchoring
--- each as a side effect of searching.
---
--- For each note:
---   - snippet found  -> its `range` is updated in the store (if it moved) and
---                        the note lands in `anchored` with its resolved range,
---   - snippet absent -> the note lands in `orphaned`, untouched in the store.
---
--- The store schema is never extended: orphaned status is computed on demand
--- here, so there is no persisted `orphaned` flag to keep in sync.
---
--- @param store table store handle (spec 01)
--- @param store_api table the `codediff_review.store` module
--- @param file string repo-relative path of the modified file
--- @param lines string[] current buffer lines (1-based)
--- @return table { anchored = { {note, range}, ... }, orphaned = { note, ... } }
function M.classify(store, store_api, file, lines)
    local anchored = {}
    local orphaned = {}

    for _, note in ipairs(store_api.list_by_file(store, file)) do
        local range = M.find_snippet(lines, note.snippet, note.range)
        if range == nil then
            orphaned[#orphaned + 1] = note
        else
            -- Persist the re-anchored location so the store stays the source of
            -- truth for where the note lives next time.
            if range.start ~= note.range.start or range["end"] ~= note.range["end"] then
                store_api.update(store, note.id, { range = range })
            end
            anchored[#anchored + 1] = { note = note, range = range }
        end
    end

    return { anchored = anchored, orphaned = orphaned }
end

return M
