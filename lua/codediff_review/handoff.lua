-- Fallback handoff (spec 03): used ONLY when herdr is absent. Not a co-equal
-- transport — a convenience so a review is never lost when the user's workspace
-- manager is not running.
--
-- Two trivial paths:
--   * write_doc  -> write the review doc to a file under the repo's state dir and
--                   hand the path back. This is NOT a completed submit, so the
--                   caller leaves the notes as draft.
--   * run_claude -> pipe the doc into `claude -p`; a nonzero exit is surfaced.
--                   A zero exit IS a completed submit (caller flips to submitted).

local M = {}

--- Write the review doc to a file the user can paste into a Claude session.
--- @param root string absolute repo root (used to derive a stable file name)
--- @param review_doc string the assembled markdown document
--- @return string path the file written
function M.write_doc(root, review_doc)
    local dir = vim.fn.stdpath("state") .. "/codediff-review"
    vim.fn.mkdir(dir, "p")
    local key = vim.fn.sha256(root):sub(1, 12)
    local path = string.format("%s/review-%s.md", dir, key)

    local fd = assert(io.open(path, "w"), "failed to open review doc file: " .. path)
    fd:write(review_doc)
    fd:close()
    return path
end

--- Is the `claude` CLI available for the direct-prompt fallback?
--- @return boolean
function M.claude_available()
    return vim.fn.executable("claude") == 1
end

--- Run `claude -p` against the review doc from the repo root, async.
--- @param root string absolute repo root (cwd for the run)
--- @param review_doc string the assembled markdown document
--- @param on_done fun(ok: boolean, stderr: string) called on the main loop
function M.run_claude(root, review_doc, on_done)
    vim.system({ "claude", "-p", review_doc }, { cwd = root, text = true }, function(result)
        vim.schedule(function()
            on_done(result.code == 0, result.stderr or "")
        end)
    end)
end

return M
