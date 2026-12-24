-- Repo resolution: the thin, impure glue between "the current buffer" and a
-- store handle. Kept separate from store.lua so the pure store operations stay
-- unit-testable with a fixed git root and never shell out.

local store = require("codediff_review.store")

local M = {}

--- Resolve the git root containing a path (defaults to the current buffer's
--- directory, falling back to cwd). Returns nil when outside a git repo.
--- @param path string|nil
--- @return string|nil git_root absolute path
function M.git_root(path)
    local start = path
    if start == nil or start == "" then
        -- The review buffer is not a file; it records which repo it shows.
        local review_root = vim.b.codediff_review_root
        if review_root then
            return review_root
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

--- Load the store for the repo containing `path` (default: current buffer).
--- Returns nil when not inside a git repository.
--- @param path string|nil
--- @return table|nil store handle
function M.current_store(path)
    local root = M.git_root(path)
    if not root then
        return nil
    end
    return store.load(root)
end

return M
