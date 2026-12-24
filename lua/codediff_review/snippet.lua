-- A note's code as shown in the review buffer: dedented, capped, and with the
-- file's own syntax colours when its treesitter parser is installed.

local M = {}

-- The whitespace every non-blank line starts with.
local function common_indent(lines)
    local indent
    for _, line in ipairs(lines) do
        if line:find("%S") then
            local own = line:match("^%s*")
            indent = indent or own
            while own:sub(1, #indent) ~= indent do
                indent = indent:sub(1, -2)
            end
        end
    end
    return indent or ""
end

-- Captures that carry no colour of their own.
local IGNORED = { spell = true, nospell = true, conceal = true, none = true }

local function add_capture(rows, node, hl)
    local first_row, first_col, last_row, last_col = node:range()
    for row = first_row, math.min(last_row, #rows - 1) do
        local line = rows[row + 1]
        local from = row == first_row and first_col or 0
        local to = row == last_row and last_col or #line.text
        if to > from then
            line.spans[#line.spans + 1] = { from = from, to = to, hl = hl }
        end
    end
end

-- Returns false when the language has no parser or no highlight query.
local function add_syntax(rows, source, file)
    local filetype = vim.filetype.match({ filename = file })
    local lang = filetype and vim.treesitter.language.get_lang(filetype)
    if not lang or not vim.treesitter.language.add(lang) then
        return false
    end
    local query = vim.treesitter.query.get(lang, "highlights")
    if not query then
        return false
    end
    local tree = vim.treesitter.get_string_parser(source, lang):parse()[1]
    for id, node in query:iter_captures(tree:root(), source, 0, #rows) do
        local name = query.captures[id]
        if name:sub(1, 1) ~= "_" and not IGNORED[name] then
            add_capture(rows, node, ("@%s.%s"):format(name, lang))
        end
    end
    return true
end

--- @param note table note record
--- @param max_lines integer
--- @return table[] rows { text, spans = { { from, to, hl }, ... } } (byte columns)
--- @return integer hidden how many lines were cut off
function M.rows(note, max_lines)
    local lines = vim.split(note.snippet or "", "\n", { plain = true })
    local indent = common_indent(lines)
    local rows = {}
    for i = 1, math.min(#lines, max_lines) do
        rows[i] = { text = lines[i]:sub(#indent + 1), spans = {} }
    end

    local source = table.concat(
        vim.tbl_map(function(row)
            return row.text
        end, rows),
        "\n"
    )
    -- Syntax is decoration: a broken parser or query must not hide the notes.
    local ok, highlighted = pcall(add_syntax, rows, source, note.file)
    if not ok or not highlighted then
        for _, row in ipairs(rows) do
            row.spans = { { from = 0, to = #row.text, hl = "CodeDiffReviewSnippet" } }
        end
    end
    return rows, #lines - #rows
end

return M
