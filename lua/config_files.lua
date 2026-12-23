local M = {}

-- Search configuration files without Git internals.
local function find_config_files(directory)
    require("telescope.builtin").find_files({
        cwd = directory,

        prompt_title = "Config: " ..
            vim.fn.fnamemodify(directory, ":~"),

        find_command = {
            "fd",
            "--type", "f",
            "--hidden",
            "--exclude", ".git",
        },
    })
end

-- Search Neovim's own configuration directory.
function M.nvim()
    find_config_files(vim.fn.stdpath("config"))
end

-- Select an application configuration directory.
function M.select()
    local root = vim.fn.expand("~/.config")

    if vim.fn.isdirectory(root) == 0 then
        vim.notify(
            "Configuration directory does not exist: " .. root,
            vim.log.levels.WARN
        )
        return
    end

    local directories = {}

    -- Only inspect immediate children of ~/.config.
    for name, kind in vim.fs.dir(root) do
        local path = vim.fs.joinpath(root, name)

        if name ~= ".git" then
            if kind == "directory"
                or (
                    kind == "link"
                    and vim.fn.isdirectory(path) == 1
                )
            then
                directories[#directories + 1] = name
            end
        end
    end

    table.sort(directories)

    if #directories == 0 then
        vim.notify(
            "No application configuration directories found",
            vim.log.levels.INFO
        )
        return
    end

    local pickers = require("telescope.pickers")
    local finders = require("telescope.finders")
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")
    local conf = require("telescope.config").values

    pickers.new({}, {
        prompt_title = "Application configurations",

        finder = finders.new_table({
            results = directories,
        }),

        sorter = conf.generic_sorter({}),
        previewer = false,

        attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
                local selection =
                    action_state.get_selected_entry()

                if not selection then
                    return
                end

                local directory = vim.fs.joinpath(
                    root,
                    selection.value
                )

                actions.close(prompt_bufnr)

                vim.schedule(function()
                    find_config_files(directory)
                end)
            end)

            return true
        end,
    }):find()
end

return M
