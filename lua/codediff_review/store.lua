-- Note store: the single source of truth for review annotations.
--
-- Owns the note record shape, persists notes per git repo to a JSON file in
-- private nvim state, and exposes CRUD + status transitions. This module is
-- pure data/persistence: it never reads notes back out of a buffer or extmark,
-- and it does not depend on codediff or herdr. Callers push every change in
-- through the API.
--
-- A Store handle is a plain table:
--   {
--     dir       = <absolute dir the json file lives in>,
--     path      = <absolute path of this repo's json file>,
--     git_root  = <absolute repo root the notes' files are relative to>,
--     repo_key  = <stable id derived from the git root>,
--     notes     = { [id] = Note, ... },  -- in-memory table, mirrors the file
--     next_seq  = <last id number minted; persisted so ids are never reused>,
--   }
--
-- A Note record:
--   {
--     id          = <string, unique within the store, stable across reloads>,
--     file        = <repo-relative path of the modified-side file>,
--     range       = { start = <1-based line>, ["end"] = <1-based line> },
--     snippet     = <verbatim text of the selected lines at capture time>,
--     text        = <the user's note body, may be multi-line markdown>,
--     status      = "draft" | "submitted",
--     head_commit = <repo HEAD commit hash at capture time>,
--   }

local M = {}

M.STATUS = {
    DRAFT = "draft",
    SUBMITTED = "submitted",
}

-- Default base directory for all per-repo stores. Overridable (mainly for
-- tests) via M.set_base_dir so the pure operations never touch real state.
local base_dir = vim.fn.stdpath("state") .. "/codediff-review"

--- Override the base directory that per-repo store files live in.
--- @param dir string absolute directory path
function M.set_base_dir(dir)
    assert(type(dir) == "string" and dir ~= "", "base dir must be a non-empty string")
    base_dir = dir
end

--- @return string the current base directory for store files
function M.get_base_dir()
    return base_dir
end

-- Turn a git root absolute path into a stable, filesystem-safe filename stem.
-- The same repo always maps to the same key because sha256 is deterministic.
local function repo_key_for(git_root)
    assert(type(git_root) == "string" and git_root ~= "", "git_root must be a non-empty string")
    local normalized = vim.fn.fnamemodify(git_root, ":p"):gsub("/+$", "")
    return vim.fn.sha256(normalized)
end
M.repo_key_for = repo_key_for

local function ensure_dir(dir)
    if vim.fn.isdirectory(dir) == 1 then
        return
    end
    local ok = vim.fn.mkdir(dir, "p")
    assert(ok == 1, "failed to create store directory: " .. dir)
end

local function read_file(path)
    local fd = io.open(path, "r")
    if not fd then
        return nil
    end
    local contents = fd:read("*a")
    fd:close()
    return contents
end

-- Write-temp-then-rename so a crash mid-write cannot corrupt a previously good
-- store. The rename is atomic on the same filesystem.
local function write_file_atomic(path, contents)
    local tmp = path .. ".tmp." .. vim.fn.getpid()
    local fd, open_err = io.open(tmp, "w")
    assert(fd, "failed to open temp store file for writing: " .. tostring(open_err))
    local ok, write_err = fd:write(contents)
    fd:close()
    if not ok then
        os.remove(tmp)
        error("failed to write store file: " .. tostring(write_err))
    end
    local rename_ok, rename_err = os.rename(tmp, path)
    if not rename_ok then
        os.remove(tmp)
        error("failed to commit store file: " .. tostring(rename_err))
    end
end

-- Highest id number among loaded notes: the starting point for store files
-- written before `next_seq` was persisted.
local function highest_seq(notes)
    local highest = 0
    for id in pairs(notes) do
        local seq = tonumber(id:match("^n(%d+)$"))
        if seq and seq > highest then
            highest = seq
        end
    end
    return highest
end

local function persist(store)
    ensure_dir(store.dir)
    local payload = { version = 1, next_seq = store.next_seq, notes = store.notes }
    local encoded = vim.json.encode(payload)
    write_file_atomic(store.path, encoded)
end
M.persist = persist

--- Load (or initialize) the store for a given git root. Reads the on-disk JSON
--- into memory; returns an empty store if no file exists yet. Never writes.
--- @param git_root string absolute path of the git repository root
--- @return table store handle
function M.load(git_root)
    local repo_key = repo_key_for(git_root)
    local store = {
        dir = base_dir,
        path = base_dir .. "/" .. repo_key .. ".json",
        git_root = git_root,
        repo_key = repo_key,
        notes = {},
        next_seq = 0,
    }

    local raw = read_file(store.path)
    if raw and raw ~= "" then
        local ok, decoded = pcall(vim.json.decode, raw)
        assert(ok, "corrupt store file (invalid JSON): " .. store.path)
        store.notes = decoded.notes or {}
        store.next_seq = math.max(decoded.next_seq or 0, highest_seq(store.notes))
    end

    return store
end

local function mint_id(store)
    store.next_seq = store.next_seq + 1
    return string.format("n%d", store.next_seq)
end

--- Add a new note. `fields` supplies the note body; `id` is minted here.
--- Required: file, range, snippet, text, head_commit. `status` defaults to
--- "draft". Persists immediately.
--- @param store table store handle
--- @param fields table note fields (without id)
--- @return table the stored note
function M.add(store, fields)
    assert(type(fields.file) == "string" and fields.file ~= "", "note.file is required")
    assert(type(fields.range) == "table", "note.range is required")
    assert(type(fields.range.start) == "number", "note.range.start must be a number")
    assert(type(fields.range["end"]) == "number", "note.range.end must be a number")
    assert(fields.text ~= nil, "note.text is required")

    local status = fields.status or M.STATUS.DRAFT
    assert(
        status == M.STATUS.DRAFT or status == M.STATUS.SUBMITTED,
        "note.status must be 'draft' or 'submitted'"
    )

    local note = {
        id = mint_id(store),
        file = fields.file,
        range = { start = fields.range.start, ["end"] = fields.range["end"] },
        snippet = fields.snippet or "",
        text = fields.text,
        status = status,
        head_commit = fields.head_commit or "",
    }
    store.notes[note.id] = note
    persist(store)
    return note
end

--- Fetch a single note by id, or nil if absent.
--- @param store table
--- @param id string
--- @return table|nil
function M.get(store, id)
    return store.notes[id]
end

--- List every note in the store (array, unspecified order).
--- @param store table
--- @return table[] notes
function M.list(store)
    local result = {}
    for _, note in pairs(store.notes) do
        result[#result + 1] = note
    end
    return result
end

--- List notes anchored to a given repo-relative file.
--- @param store table
--- @param file string repo-relative path
--- @return table[] notes
function M.list_by_file(store, file)
    local result = {}
    for _, note in pairs(store.notes) do
        if note.file == file then
            result[#result + 1] = note
        end
    end
    return result
end

--- Update a note's mutable fields. `changes` may carry any of:
--- text, status, range, snippet. Unknown/immutable fields are ignored.
--- Persists immediately. Errors if the id is unknown.
--- @param store table
--- @param id string
--- @param changes table
--- @return table the updated note
function M.update(store, id, changes)
    local note = store.notes[id]
    assert(note, "cannot update unknown note: " .. tostring(id))

    if changes.text ~= nil then
        note.text = changes.text
    end
    if changes.status ~= nil then
        assert(
            changes.status == M.STATUS.DRAFT or changes.status == M.STATUS.SUBMITTED,
            "note.status must be 'draft' or 'submitted'"
        )
        note.status = changes.status
    end
    if changes.range ~= nil then
        assert(type(changes.range.start) == "number", "range.start must be a number")
        assert(type(changes.range["end"]) == "number", "range.end must be a number")
        note.range = { start = changes.range.start, ["end"] = changes.range["end"] }
    end
    if changes.snippet ~= nil then
        note.snippet = changes.snippet
    end

    persist(store)
    return note
end

--- Flip a note draft -> submitted. Convenience over update{status=...}.
--- @param store table
--- @param id string
--- @return table the updated note
function M.mark_submitted(store, id)
    return M.update(store, id, { status = M.STATUS.SUBMITTED })
end

--- Delete a single note by id. No-op (returns false) if the id is unknown.
--- Persists immediately when a note is removed.
--- @param store table
--- @param id string
--- @return boolean deleted whether a note was removed
function M.delete(store, id)
    if not store.notes[id] then
        return false
    end
    store.notes[id] = nil
    persist(store)
    return true
end

--- Purge every note whose status is "submitted". Persists once.
--- @param store table
--- @return integer count of notes removed
function M.purge_submitted(store)
    local removed = 0
    for id, note in pairs(store.notes) do
        if note.status == M.STATUS.SUBMITTED then
            store.notes[id] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        persist(store)
    end
    return removed
end

--- Purge every note in the store (wipe the review). Persists once.
--- @param store table
--- @return integer count of notes removed
function M.purge_all(store)
    local removed = vim.tbl_count(store.notes)
    store.notes = {}
    if removed > 0 then
        persist(store)
    end
    return removed
end

return M
