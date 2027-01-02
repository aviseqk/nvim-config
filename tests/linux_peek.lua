vim.opt.rtp:prepend(vim.fn.getcwd())

local api = vim.api
local root = vim.fn.tempname()

local d = {
    root = root,
    build = root,
    profile = "host",
}

package.loaded["systems.linux.context"] = {
    collect = function()
        return d
    end,
}

package.loaded["systems.artifacts"] = {
    setup = function() end,
}

require("systems").setup()

local function run()
    vim.fn.mkdir(root, "p")

    local path = root .. "/.config"

    vim.fn.writefile({
        "CONFIG_OF=y",
        "CONFIG_X=m",
        "# CONFIG_Y is not set",
        'CONFIG_Z="hi"',
        "CONFIG_HZ=250",
    }, path)

    vim.cmd.edit(root .. "/Kconfig")

    api.nvim_set_current_line(
        "depends on OF && CONFIG_X"
    )

    local win = api.nvim_get_current_win()

    local function check(arg, expected, suffix)
        vim.cmd("LinuxConfigPeek " .. arg)

        assert(api.nvim_get_current_win() == win)

        local wins = api.nvim_tabpage_list_wins(0)

        assert(#wins == 2, "Expected floating preview")

        local preview = api.nvim_win_get_buf(wins[2])

        local lines = api.nvim_buf_get_lines(
            preview, 0, -1, false
        )

        assert(lines[1] == expected, vim.inspect(lines))
        assert(lines[2] == "Profile: " .. d.profile)

        assert(
            lines[3] == vim.fn.fnamemodify(path, ":~") .. suffix
        )

        vim.wait(20)

        vim.cmd("doautocmd CursorMoved")

        assert(vim.wait(200, function()
            return #api.nvim_tabpage_list_wins(0) == 1
        end), "Preview did not close")
    end

    -- Bare Kconfig identifier.
    vim.cmd("normal! 0")
    vim.fn.search("OF")

    check("", "CONFIG_OF = y (enabled)", ":1")

    -- Already-prefixed identifier.
    vim.cmd("normal! $")

    check("", "CONFIG_X = m (module)", ":2")

    -- Explicitly disabled.
    check("CONFIG_Y", "CONFIG_Y = n (disabled)", ":3")

    -- String value.
    check("CONFIG_Z", 'CONFIG_Z = "hi"', ":4")

    -- Numeric value.
    check("CONFIG_HZ", "CONFIG_HZ = 250", ":5")

    -- Missing configuration entry.
    check("CONFIG_NONE", "CONFIG_NONE = <absent>", "")

    -- Changed configuration and profile.
    d.profile = "guest"

    vim.fn.writefile({
        "CONFIG_OF=n",
    }, path)

    check("CONFIG_OF", "CONFIG_OF = n (disabled)", ":1")

    -- No selected build.
    d.build = nil

    vim.cmd("LinuxConfigPeek CONFIG_OF")

    assert(#api.nvim_tabpage_list_wins(0) == 1)
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux config peek")
