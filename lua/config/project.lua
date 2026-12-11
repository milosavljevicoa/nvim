local M = {}

local _cwd = nil
local _name = nil
local _path = nil

local function git_root()
    return vim.fs.root(0, ".git")
end

local function load_projects()
    local root = git_root()
    if not root then
        vim.notify("Not in a git repository", vim.log.levels.WARN)
        return nil, nil
    end

    local path = root .. "/.projects"
    local lines = vim.fn.readfile(path)
    if not lines or #lines == 0 then
        vim.notify("No .projects file found at " .. path, vim.log.levels.WARN)
        return nil, nil
    end

    local projects = {}
    local current = nil
    for _, line in ipairs(lines) do
        line = line:match("^%s*(.-)%s*$")
        if line == "" or line:sub(1, 1) == "#" then
        elseif line == "[[projects]]" then
            current = {}
            table.insert(projects, current)
        elseif current then
            local k, v = line:match('^(%w+)%s*=%s*"(.-)"$')
            if k and v then current[k] = v end
        end
    end
    if #projects == 0 then
        vim.notify("No projects found in .projects", vim.log.levels.WARN)
        return nil, nil
    end

    return root, projects
end

function M.pick()
    local root, projects = load_projects()
    if not projects then return end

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
                local sel = state.get_selected_entry()
                if sel then
                    _cwd = root .. "/" .. sel.value.path
                    _name = sel.value.name
                    _path = sel.value.path
                    vim.notify("Project: " .. sel.value.name)
                end
            end)
            return true
        end,
    }):find()
end

function M.from_file()
    local root, projects = load_projects()
    if not projects then return end

    local file = vim.fn.expand("%:p")
    local rel = file:sub(#root + 2)

    for _, entry in ipairs(projects) do
        if rel:sub(1, #entry.path) == entry.path then
            _cwd = root .. "/" .. entry.path
            _name = entry.name
            _path = entry.path
            vim.notify("Project: " .. entry.name)
            return
        end
    end

    vim.notify("Current file is not in any known project", vim.log.levels.WARN)
end

function M.clear()
    _cwd = nil
    _name = nil
    _path = nil
    vim.notify("Project scope cleared")
end

function M.find_files()
    if not _cwd then
        vim.notify("No project selected — use <leader>pp first", vim.log.levels.INFO)
        return
    end
    local title = _name .. " (" .. _path .. ")"
    require("telescope.builtin").find_files({ cwd = _cwd, prompt_title = title })
end

function M.live_grep()
    if not _cwd then
        vim.notify("No project selected — use <leader>pp first", vim.log.levels.INFO)
        return
    end
    local title = _name .. " (" .. _path .. ")"
    require("telescope.builtin").live_grep({ cwd = _cwd, prompt_title = title })
end

return M
