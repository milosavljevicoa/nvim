-- Which notes are being sent right now. In memory only: "sending" is not a note
-- status, so it never reaches the store, and quitting nvim forgets it.

local M = {}

-- in_flight[root][note_id] = true
local in_flight = {}

--- @param root string absolute repo root
--- @param ids string[] note ids
function M.start(root, ids)
    in_flight[root] = in_flight[root] or {}
    for _, id in ipairs(ids) do
        in_flight[root][id] = true
    end
end

--- @param root string absolute repo root
--- @param ids string[] note ids
function M.finish(root, ids)
    for _, id in ipairs(ids) do
        (in_flight[root] or {})[id] = nil
    end
end

--- @param root string absolute repo root
--- @param id string note id
--- @return boolean
function M.is_sending(root, id)
    return in_flight[root] ~= nil and in_flight[root][id] == true
end

return M
