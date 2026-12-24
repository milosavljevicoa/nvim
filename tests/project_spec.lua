-- Picking a project when the repo has no usable .projects file.

local project = require("config.project")

describe("config.project.pick", function()
    local real_notify = vim.notify
    local root, messages

    before_each(function()
        root = vim.fn.tempname()
        vim.fn.mkdir(root .. "/.git", "p")
        vim.cmd("edit " .. root .. "/a.lua")
        messages = {}
        vim.notify = function(msg)
            messages[#messages + 1] = msg
        end
    end)

    after_each(function()
        vim.notify = real_notify
    end)

    it("warns when the file is missing", function()
        project.pick()
        assert.is_truthy(messages[1]:find("No .projects file found", 1, true))
    end)

    it("warns when the file lists no projects", function()
        vim.fn.writefile({ "# nothing here" }, root .. "/.projects")
        project.pick()
        assert.is_truthy(messages[1]:find("No projects found", 1, true))
    end)
end)
