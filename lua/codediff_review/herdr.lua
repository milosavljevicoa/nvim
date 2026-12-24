-- herdr transport (spec 03): enumerate running Claude Code sessions and route a
-- review doc to exactly one of them.
--
-- herdr is the PRIMARY transport. When it is absent the caller uses a trivial
-- `claude -p` / file fallback (handoff.lua), never a co-equal path.
--
-- The JSON parse + cwd filter are PURE (parse_agents / filter_by_cwd): they take
-- JSON text and return plain tables, spawn nothing, and are unit-tested. The IO
-- (list / prompt) is kept thin around them.

local M = {}

local BINARY = "herdr"

-- A review can take a while, so the dispatch wait is generous. Milliseconds.
M.PROMPT_TIMEOUT_MS = 10 * 60 * 1000

--- Is the herdr binary available on PATH?
--- @return boolean
function M.available()
    return vim.fn.executable(BINARY) == 1
end

-- Normalize an absolute path for comparison: strip any trailing slash so
-- "/a/b" and "/a/b/" compare equal. Does not resolve symlinks.
local function normalize_path(path)
    if type(path) ~= "string" then
        return nil
    end
    return (path:gsub("/+$", ""))
end
M.normalize_path = normalize_path

--- Parse the JSON emitted by `herdr agent list` into the agents array.
--- `herdr agent list` returns an OBJECT ({ result = { agents = [...] } }), not a
--- bare array. Returns {} on empty/invalid input rather than erroring, so a
--- transient herdr hiccup degrades to "no sessions" instead of a crash.
--- @param json_text string raw stdout from `herdr agent list`
--- @return table[] agents
function M.parse_agents(json_text)
    if type(json_text) ~= "string" or json_text == "" then
        return {}
    end
    local ok, decoded = pcall(vim.json.decode, json_text)
    if not ok or type(decoded) ~= "table" then
        return {}
    end
    local result = decoded.result
    if type(result) ~= "table" or type(result.agents) ~= "table" then
        return {}
    end
    return result.agents
end

--- Extract the error code from a failed herdr command's stderr
--- ({ error = { code = "timeout", ... } }).
--- @param stderr string|nil
--- @return string|nil code nil when stderr is not a herdr error
function M.error_code(stderr)
    local ok, decoded = pcall(vim.json.decode, stderr or "")
    if ok and type(decoded) == "table" and type(decoded.error) == "table" then
        return decoded.error.code
    end
end

--- Keep only the agents whose cwd matches a target repo root (trailing slash
--- insensitive).
--- @param agents table[] parsed agents
--- @param repo_root string absolute repo root to match
--- @return table[] matching agents
function M.filter_by_cwd(agents, repo_root)
    local target = normalize_path(repo_root)
    local matches = {}
    for _, agent in ipairs(agents) do
        if normalize_path(agent.cwd) == target then
            matches[#matches + 1] = agent
        end
    end
    return matches
end

--- List the agents herdr currently knows about (synchronous).
--- @return table[] agents (empty on any failure)
function M.list_agents()
    local result = vim.system({ BINARY, "agent", "list" }, { text = true }):wait()
    if result.code ~= 0 then
        return {}
    end
    return M.parse_agents(result.stdout or "")
end

--- List the running Claude sessions rooted at `repo_root`.
--- @param repo_root string absolute repo root
--- @return table[] matching agents
function M.sessions_for_repo(repo_root)
    return M.filter_by_cwd(M.list_agents(), repo_root)
end

--- Dispatch the review doc to one agent and invoke `on_done` when it finishes.
--- Runs async so the UI thread is not blocked for the whole review. The doc is
--- passed as a single argv element (no shell string) so multi-line markdown needs
--- no quoting.
--- @param pane_id string herdr pane id of the target session
--- @param review_doc string the assembled markdown document
--- @param on_done fun(ok: boolean, stderr: string) called on the main loop
function M.dispatch(pane_id, review_doc, on_done)
    local cmd = {
        BINARY,
        "agent",
        "prompt",
        pane_id,
        review_doc,
        "--wait",
        -- A finished agent is "done" until its pane is looked at, then "idle".
        "--until",
        "idle",
        "--until",
        "done",
        "--timeout",
        tostring(M.PROMPT_TIMEOUT_MS),
    }
    vim.system(cmd, { text = true }, function(result)
        vim.schedule(function()
            on_done(result.code == 0, result.stderr or "")
        end)
    end)
end

return M
