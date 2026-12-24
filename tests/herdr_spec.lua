-- Unit tests for the PURE herdr parse + cwd filter. No process is spawned: JSON
-- text goes in, plain tables come out.

local herdr = require("codediff_review.herdr")

local LIST_JSON = [[
{
  "id": "cli:agent:list",
  "result": {
    "type": "agent_list",
    "agents": [
      { "agent": "claude", "agent_status": "idle", "cwd": "/repo/a",
        "pane_id": "w3:p2", "terminal_title_stripped": "Claude Code" },
      { "agent": "claude", "agent_status": "working", "cwd": "/repo/b/",
        "pane_id": "w4:p1", "terminal_title_stripped": "Other" },
      { "agent": "claude", "agent_status": "idle", "cwd": "/repo/a",
        "pane_id": "w5:p7", "terminal_title_stripped": "Second here" }
    ]
  }
}
]]

describe("codediff_review.herdr.parse_agents", function()
    it("reads result.agents out of the object (not a bare array)", function()
        local agents = herdr.parse_agents(LIST_JSON)
        assert.are.equal(3, #agents)
        assert.are.equal("w3:p2", agents[1].pane_id)
    end)

    it("returns {} for empty, non-string, or invalid JSON", function()
        assert.are.same({}, herdr.parse_agents(""))
        assert.are.same({}, herdr.parse_agents(nil))
        assert.are.same({}, herdr.parse_agents("not json"))
        assert.are.same({}, herdr.parse_agents("[]"))
        assert.are.same({}, herdr.parse_agents('{"result":{}}'))
    end)
end)

describe("codediff_review.herdr.filter_by_cwd", function()
    it("keeps only agents whose cwd matches the repo root", function()
        local agents = herdr.parse_agents(LIST_JSON)
        local matches = herdr.filter_by_cwd(agents, "/repo/a")
        assert.are.equal(2, #matches)
        assert.are.equal("w3:p2", matches[1].pane_id)
        assert.are.equal("w5:p7", matches[2].pane_id)
    end)

    it("ignores a trailing slash on either side", function()
        local agents = herdr.parse_agents(LIST_JSON)
        assert.are.equal(1, #herdr.filter_by_cwd(agents, "/repo/b"))
        assert.are.equal(1, #herdr.filter_by_cwd(agents, "/repo/b/"))
    end)

    it("returns {} when nothing matches", function()
        local agents = herdr.parse_agents(LIST_JSON)
        assert.are.same({}, herdr.filter_by_cwd(agents, "/repo/none"))
    end)
end)
