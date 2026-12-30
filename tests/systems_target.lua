vim.opt.runtimepath:prepend(vim.fn.getcwd())

local root = vim.fn.tempname()
local build = root .. "/build"

vim.fn.mkdir(build, "p")

-- Simulate an already resolved engineering context.
-- Context resolution has its own independent tests.
local ctx = {
    project = {
        kind = "linux",
    },

    active_profile = {
        project_id = "linux",
        id = "guest",
        project_root = root,
        build_dir = build,
    },
}

package.loaded["systems.context"] = {
    resolve = function()
        return ctx
    end,
}

local inspect = require("systems.target").inspect

local report, warning

vim.print = function(value)
    report = value
end

vim.notify = function(value)
    warning = value
end

local function run()
    local db = "/compile_commands.json"

    -- Source database exists, but the selected build has none.
    assert(vim.fn.writefile(
        { "[]" },
        root .. db
    ) == 0)

    -- Representative kernel configuration.
    assert(vim.fn.writefile({
        "CONFIG_ARM64=y",
        'CONFIG_CC_VERSION_TEXT="fixture GCC"',
    }, build .. "/.config") == 0)

    inspect()

    assert(report.build_database == "not found")
    assert(report.source_database == root .. db)

    assert(report.arch == "arm64")
    assert(report.compiler_at_config_time == "fixture GCC")

    assert(report.database_paths == nil)

    -- Independent source and build database files.
    assert(vim.fn.writefile(
        { "[]" },
        build .. db
    ) == 0)

    inspect()

    assert(report.database_paths == "different")

    -- Source database is a symbolic link to the build database.
    assert(vim.uv.fs_unlink(root .. db))

    assert(vim.uv.fs_symlink(
        build .. db,
        root .. db
    ))

    inspect()

    assert(report.database_paths == "same")

    -- Non-Linux projects should skip Linux configuration parsing.
    ctx.project.kind = "hafnium"

    inspect()

    assert(report.arch == nil)
    assert(report.config == nil)

    -- No active profile.
    ctx.active_profile = nil
    ctx.profile_selection = "unselected"

    inspect()

    assert(warning == "SystemsTarget: unselected")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

if not ok then
    error(err)
end

print("PASS: systems target")
