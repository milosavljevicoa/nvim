-- Git queries. Kept apart from store.lua so the store stays unit-testable with a
-- fixed git root and never shells out.

local M = {}

--- Resolve the git root containing a path (defaults to the current buffer's
--- directory, falling back to cwd). Returns nil when outside a git repo.
--- @param path string|nil
--- @return string|nil git_root absolute path
function M.git_root(path)
    local start = path
    if start == nil or start == "" then
        -- The notes buffer is not a file; it records which repo it shows.
        local notes_root = vim.b.claude_notes_root
        if notes_root then
            return notes_root
        end
        start = vim.api.nvim_buf_get_name(0)
    end
    local dir
    if start ~= nil and start ~= "" then
        dir = vim.fn.fnamemodify(start, ":p:h")
    else
        dir = vim.fn.getcwd()
    end

    local result = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
    if vim.v.shell_error ~= 0 or not result[1] or result[1] == "" then
        return nil
    end
    return result[1]
end

--- The repo HEAD commit hash, or "" when unavailable. Callers capture this at
--- note-creation time and store it on the note.
--- @param git_root string
--- @return string
function M.head_commit(git_root)
    local result = vim.fn.systemlist({ "git", "-C", git_root, "rev-parse", "HEAD" })
    if vim.v.shell_error ~= 0 or not result[1] then
        return ""
    end
    return result[1]
end

return M
