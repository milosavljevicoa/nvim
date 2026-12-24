local M = {}

-- The project searches are scoped to: { name, path (repo-relative), cwd }, or nil.
local active = nil

local function parse_projects(lines)
    local projects = {}
    for _, line in ipairs(lines) do
        line = vim.trim(line)
        if line == "[[projects]]" then
            projects[#projects + 1] = {}
        elseif #projects > 0 then
            local key, value = line:match('^(%w+)%s*=%s*"(.-)"$')
            if key then
                projects[#projects][key] = value
            end
        end
    end
    return projects
end

local function load_projects()
    local root = vim.fs.root(0, ".git")
    if not root then
        vim.notify("Not in a git repository", vim.log.levels.WARN)
        return nil
    end

    local path = root .. "/.projects"
    if vim.fn.filereadable(path) == 0 then
        vim.notify("No .projects file found at " .. path, vim.log.levels.WARN)
        return nil
    end

    local projects = parse_projects(vim.fn.readfile(path))
    if #projects == 0 then
        vim.notify("No projects found in " .. path, vim.log.levels.WARN)
        return nil
    end
    return root, projects
end

function M.pick()
    local root, projects = load_projects()
    if not projects then
        return
    end

    local pickers = require("telescope.pickers")
    local finders = require("telescope.finders")
    local conf = require("telescope.config").values
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")

    pickers.new({}, {
        prompt_title = "Pick Project",
        finder = finders.new_table({
            results = projects,
            entry_maker = function(entry)
                return { value = entry, display = entry.name .. " (" .. entry.path .. ")", ordinal = entry.name }
            end,
        }),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
                actions.close(prompt_bufnr)
                local selection = state.get_selected_entry()
                if selection then
                    local project = selection.value
                    active = { name = project.name, path = project.path, cwd = root .. "/" .. project.path }
                    vim.notify("Project: " .. project.name)
                end
            end)
            return true
        end,
    }):find()
end

function M.get_path()
    return active and active.path
end

function M.clear()
    active = nil
    vim.notify("Project scope cleared")
end

local function with_active_project(action)
    if not active then
        vim.notify("No project selected — use <leader>pp first", vim.log.levels.INFO)
        return
    end
    action(active)
end

local function search_options(project)
    return { cwd = project.cwd, prompt_title = ("%s (%s)"):format(project.name, project.path) }
end

function M.find_files()
    with_active_project(function(project)
        require("telescope.builtin").find_files(search_options(project))
    end)
end

function M.live_grep()
    with_active_project(function(project)
        require("telescope.builtin").live_grep(search_options(project))
    end)
end

function M.tree()
    with_active_project(function(project)
        local saved = vim.fn.getcwd()
        require("neo-tree.command").execute({
            action = "focus",
            source = "filesystem",
            dir = project.cwd,
            toggle = true,
            reveal = true,
        })
        vim.schedule(function()
            vim.fn.chdir(saved)
        end)
    end)
end

return M
