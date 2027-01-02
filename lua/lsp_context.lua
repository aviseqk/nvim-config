local M = {}

-- Open a read-only scratch window for inspection results.
local function show_report(lines)
    vim.cmd("botright new")

    local buf = vim.api.nvim_get_current_buf()

    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].buflisted = false
    vim.bo[buf].swapfile = false

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

    vim.bo[buf].modifiable = false

    vim.keymap.set("n", "q", "<cmd>close<CR>", {
        buffer = buf,
        silent = true,
        desc = "Close LSP report",
    })

    vim.cmd("normal! gg")
end

-- Inspect the LSP clients attached to the current buffer.
function M.inspect()
    local bufnr = vim.api.nvim_get_current_buf()
    local filename = vim.api.nvim_buf_get_name(bufnr)

    local clients = vim.lsp.get_clients({
        bufnr = bufnr,
    })

    local lines = {
        "LSP CONTEXT",
        "",
        "File: " .. filename,
        "Filetype: " .. vim.bo[bufnr].filetype,
        "Working directory: " .. vim.fn.getcwd(),
        "",
    }

    if #clients == 0 then
        lines[#lines + 1] = "No attached language servers."

        show_report(lines)
        return
    end

    for _, client in ipairs(clients) do
        lines[#lines + 1] = "Client: " .. client.name
        lines[#lines + 1] = "ID: " .. client.id
        lines[#lines + 1] =
            "Root: " .. (client.root_dir or "None")

        lines[#lines + 1] = "Startup command:"

        vim.list_extend(
            lines,
            vim.split(vim.inspect(client.config.cmd), "\n")
        )

        lines[#lines + 1] = "Initialization options:"

        vim.list_extend(
            lines,
            vim.split(
                vim.inspect(client.config.init_options),
                "\n"
            )
        )

        if client.name == "clangd" and filename ~= "" then
            lines[#lines + 1] = ""
            lines[#lines + 1] =
            "Clangd configuration and database candidates:"

            local found = false

            for dir in vim.fs.parents(filename) do
                for _, relative_path in ipairs({
                    ".clangd",
                    "compile_commands.json",
                    "compile_flags.txt",
                    "build/compile_commands.json",
                }) do
                    local path = vim.fs.joinpath(
                        dir,
                        relative_path
                    )

                    local stat = vim.uv.fs_stat(path)

                    if stat and stat.type == "file" then
                        lines[#lines + 1] = "  " .. path

                        found = true
                    end
                end
            end

            if not found then
                lines[#lines + 1] =
                "  No candidates found in ancestor directories."
            end

            local config_home = vim.env.XDG_CONFIG_HOME

            if not config_home or config_home == "" then
                config_home = vim.fn.expand("~/.config")
            end

            local user_config = vim.fs.joinpath(
                config_home,
                "clangd",
                "config.yaml"
            )

            if vim.uv.fs_stat(user_config) then
                lines[#lines + 1] =
                    "  User config: " .. user_config
            end

            lines[#lines + 1] = ""
            lines[#lines + 1] =
            "These are filesystem candidates, not confirmed active files."
            lines[#lines + 1] =
            "Run :ClangdCheck from the source buffer for deeper inspection."
        end

        lines[#lines + 1] = ""
    end

    show_report(lines)
end

-- Reproduce clangd's compilation context for the saved source file.
function M.clangd_check(opts)
    local ctx = require("systems.context").resolve(0)

    local profile = ctx and ctx.active_profile

    local filename = vim.api.nvim_buf_get_name(0)

    local clients = vim.lsp.get_clients({
        bufnr = 0,
        name = "clangd",
    })

    local client = clients[1]

    if not client then
        vim.notify(
            "No clangd client attached to this buffer",
            vim.log.levels.WARN
        )
        return
    end

    if filename == "" or not vim.uv.fs_stat(filename) then
        vim.notify(
            "ClangdCheck requires a saved file",
            vim.log.levels.WARN
        )
        return
    end

    if vim.bo.modified then
        vim.notify(
            "Save the file before running ClangdCheck",
            vim.log.levels.WARN
        )
        return
    end

    local cmd = client.config.cmd

    if type(cmd) ~= "table" then
        vim.notify(
            "Cannot reproduce this clangd startup command",
            vim.log.levels.ERROR
        )
        return
    end

    local args = {}
    local skip_next = false

    -- Preserve the configured clangd arguments, except its log level.
    for _, arg in ipairs(cmd) do
        if skip_next then
            skip_next = false
        elseif arg == "--log" then
            skip_next = true
        elseif not arg:match("^%-%-log=") then
            args[#args + 1] = arg
        end
    end

    args[#args + 1] = "--check=" .. filename
    args[#args + 1] = "--log=verbose"

    vim.notify("Running clangd compilation context check...")

    -- Execute asynchronously to avoid blocking the editor.
    local ok, err = pcall(vim.system, args, {
        text = true,
        cwd = client.config.cmd_cwd,
        env = client.config.cmd_env,
    }, function(result)
        vim.schedule(function()
            local lines = {
                "CLANGD CHECK",
                "",
                "File: " .. filename,
                "Exit code: " .. result.code,
                "",
            }

            local output =
                (result.stderr or "")
                .. "\n"
                .. (result.stdout or "")

            local summary = require("systems.compilation").summary(profile, output)

            vim.list_extend(lines, summary)

            -- preserve access to the complete verbose output.
            if opts and opts.bang then

                lines[#lines + 1] = ""
                lines[#lines + 1] = "COMMAND"
                lines[#lines + 1] = ""

                vim.list_extend(lines, args)

                lines[#lines + 1] = ""
                lines[#lines + 1] = "CLANGD OUTPUT"
                lines[#lines + 1] = ""

                vim.list_extend(
                    lines,
                    vim.split(output, "\n", { plain = true })
                )
            end

            show_report(lines)
        end)
    end)

    if not ok then
        vim.notify(tostring(err), vim.log.levels.ERROR)
    end
end

function M.setup()
    vim.api.nvim_create_user_command(
        "LspContext",
        M.inspect,
        {
            desc = "Inspect attached LSP clients and project context",
        }
    )

    vim.api.nvim_create_user_command(
        "ClangdCheck",
        M.clangd_check,
        {
            bang = true,
            desc = "Inspect clangd effective compilation context (! for full log)",
        }
    )
end

return M
