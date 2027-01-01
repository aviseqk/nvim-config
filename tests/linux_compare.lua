vim.opt.rtp:prepend(vim.fn.getcwd())

local root = vim.fn.tempname()
local items = {}
local ws = {}

package.loaded["systems.artifacts"] = {
    setup = function() end,
}

package.loaded["systems.context"] = {
    get = function()
        return {
            workspace = ws,
            file = "test.c",
        }
    end,
}

package.loaded["systems.inventory"] = {
    list = function()
        return {}
    end,

    find = function()
        return {
            kind = "linux",
            id = "kernel",
        }
    end,
}

package.loaded["systems.profiles"] = {
    list = function()
        return items
    end,

    active = function()
        error("Unexpected selection lookup")
    end,
}

local function run()
    for _, id in ipairs({
        "debug",
        "release",
        "board",
    }) do
        local dir = root .. "/" .. id

        vim.fn.mkdir(dir, "p")

        items[#items + 1] = {
            id = id,
            project_id = "kernel",
            build_dir = dir,
        }
    end

    local a = root .. "/debug/.config"
    local b = root .. "/release/.config"

    vim.fn.writefile({
        "CONFIG_A=y",
        "# CONFIG_B is not set",
        "CONFIG_C=m",
    }, a)

    vim.fn.writefile({
        "CONFIG_C=m",
        "CONFIG_A=m",
        'CONFIG_D="x=y"',
    }, b)

    require("systems").setup()

    -- Compare without an active profile.
    vim.cmd("LinuxConfigDiff debug release")

    local function report()
        return table.concat(
            vim.api.nvim_buf_get_lines(
                0,
                0,
                -1,
                false
            ),
            "\n"
        )
    end

    -- CONFIG_A changed.
    -- CONFIG_B exists only in A.
    -- CONFIG_D exists only in B.
    -- CONFIG_C is identical and must be omitted.
    assert(report():find("3 differences"))

    assert(not report():find("CONFIG_C"))

    assert(
        report():find("CONFIG_B%s+A: n%s+B: <absent>")
    )

    -- Swap reference and comparison.
    vim.cmd("normal x")

    assert(
        report():find("CONFIG_B%s+A: <absent>%s+B: n")
    )

    vim.cmd("normal q")

    -- Preserve an unrelated active profile.
    ws.active = "board"

    -- An unrelated project must be excluded.
    items[#items + 1] = {
        id = "zzz",
        project_id = "firmware",
    }

    local source = vim.api.nvim_get_current_buf()

    -- Cancelling selection must leave the source untouched.
    vim.ui.select = function(options, _, cb)
        assert(#options == 3)
        cb(nil)
    end

    vim.cmd("LinuxConfigDiff")

    assert(
        vim.api.nvim_get_current_buf() == source
    )

    -- Simulate selecting release and debug.
    vim.ui.select = function(options, _, cb)
        cb(options[#options])
    end

    vim.cmd("LinuxConfigDiff")

    assert(report():find("3 differences"))

    assert(ws.active == "board")

    -- Simulate external configuration regeneration.
    vim.fn.writefile(
        vim.fn.readfile(a),
        b
    )

    vim.cmd("normal r")

    assert(report():find("0 differences"))

    vim.cmd("normal q")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux config comparison")
