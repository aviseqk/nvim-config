vim.opt.rtp:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " kernel"

local d = {
    root = root,
    source = "test.c",
    rows = {},
    selection = "saved",
}

local read = require("systems.linux.config").read

local function run()
    -- No selected build.
    assert(not read(d))

    d.build = root .. "/host"
    d.profile = "host"

    vim.fn.mkdir(d.build, "p")

    local path = d.build .. "/.config"

    -- Missing configuration.
    assert(not read(d))

    local lines = {
        "# title",
        "CONFIG_A=y",
        "CONFIG_B=m",
        "# CONFIG_C is not set",
        'CONFIG_D="a=b c"',
        "CONFIG_E=0x20",
    }

    -- Exercise a large configuration.
    for i = 1, 10000 do
        lines[#lines + 1] =
            "CONFIG_TEST_" .. i .. "=y"
    end

    vim.fn.writefile(lines, path)

    local c = assert(read(d))

    assert(c.counts.y == 10001)
    assert(c.counts.m == 1)
    assert(c.counts.n == 1)

    assert(c.by_name.CONFIG_C.value == "n")
    assert(not c.by_name.CONFIG_NONE)

    assert(c.by_name.CONFIG_D.value == '"a=b c"')
    assert(c.by_name.CONFIG_E.value == "0x20")

    -- Isolate the Linux Inspector from workspace discovery.
    package.loaded["systems.linux.context"] = {
        collect = function()
            return vim.deepcopy(d)
        end,
    }

    package.loaded["systems.artifacts"] = {
        setup = function() end,
    }

    require("systems").setup()

    -- Lookup from the source cursor.
    vim.api.nvim_set_current_line("CONFIG_TEST_9999")

    vim.cmd("LinuxConfig")

    assert(
        vim.fn.getline("."):find("CONFIG_TEST_9999")
    )

    -- Simulate external regeneration.
    table.insert(lines, 1, "# moved")

    vim.fn.writefile(lines, path)

    vim.cmd("normal v")

    -- First attempt should refresh the configuration.
    assert(#vim.api.nvim_tabpage_list_wins(0) == 1)

    vim.cmd("normal v")

    -- Second attempt should open at the new location.
    assert(vim.fn.line(".") == 10006)
    assert(not vim.bo.modifiable)

    vim.cmd("normal q")

    -- Change to a different build profile.
    d.build = root .. "/guest"
    d.profile = "guest"

    vim.fn.mkdir(d.build, "p")

    vim.fn.writefile({
        "CONFIG_A=m",
    }, d.build .. "/.config")

    vim.cmd("normal r")

    assert(
        vim.fn.getline("."):match("CONFIG_A%s+m$")
    )

    vim.cmd("normal q")

    -- An absent symbol must remain distinguishable.
    vim.cmd("LinuxConfig CONFIG_C")

    assert(
        vim.fn.getline("."):find("CONFIG_C absent")
    )

    vim.cmd("normal q")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux configuration")
