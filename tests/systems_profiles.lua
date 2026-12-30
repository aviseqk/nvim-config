vim.opt.runtimepath:prepend(vim.fn.getcwd())

local uv = vim.uv
local workspace = require("systems.workspace")
local inventory = require("systems.inventory")
local profiles = require("systems.profiles")
local state = require("systems.profile_state")

local join = vim.fs.joinpath
local tmp = vim.fn.tempname()

vim.fn.mkdir(tmp, "p")

local state_root = join(tmp, "profile-state")
local old_xdg = vim.env.XDG_STATE_HOME
local old_cwd = vim.fn.getcwd()

local function mkdir(path)
    vim.fn.mkdir(path, "p")
    return path
end

local function write_manifest(root, declarations, projects)
    assert(vim.fn.writefile(
        {
            vim.json.encode({
                version = 1,
                name = "engineering",
                projects = projects,
                profiles = declarations,
            }),
        },
        join(root, ".nvim-systems.json")
    ) == 0)
end

local function load(root)
    local ws = assert(workspace.load(root))

    return ws, assert(
        profiles.list(ws, assert(inventory.list(ws)))
    )
end

local function expect_error(fragment, value, err)
    assert(
        value == nil
        and type(err) == "string"
        and err:find(fragment, 1, true),
        tostring(err)
    )
end

local function run()
    local root = mkdir(join(tmp, "engineering workspace"))

    local linux = mkdir(join(root, "linux"))
    local hafnium = mkdir(join(root, "hafnium"))

    for _, dir in ipairs({
        "arch", "kernel", "drivers", "init", "scripts",
    }) do
        mkdir(join(linux, dir))
    end

    for _, file in ipairs({ "Makefile", "Kconfig" }) do
        assert(vim.fn.writefile({}, join(linux, file)) == 0)
    end

    for _, dir in ipairs({
        "project", "src", "inc", "vmlib",
    }) do
        mkdir(join(hafnium, dir))
    end

    local host = mkdir(join(root, "out", "linux", "host"))
    local guest = join(root, "out", "linux", "guest")
    local external = mkdir(join(tmp, "external build"))

    local declarations = {
        {
            project = "linux",
            id = "host",
            build_dir = "out/linux/host",
        },
        {
            project = "linux",
            id = "guest",
            build_dir = "out/linux/guest",
        },
        {
            project = "hafnium",
            id = "fvp",
            build_dir = external,
            default = true,
        },
        {
            project = "hafnium",
            id = "qemu",
            build_dir = "out/hafnium/qemu",
        },
    }

    write_manifest(root, declarations)

    local original = vim.fn.readfile(
        join(root, ".nvim-systems.json")
    )

    local ws, entries = load(root)

    assert(#entries == 4)

    -- No implicit selection between multiple non-default profiles.
    local p, source = profiles.active(
        ws, entries, "linux", state_root
    )

    assert(not p and source == "unselected")

    -- Manifest default.
    p, source = profiles.active(
        ws, entries, "hafnium", state_root
    )

    assert(p.id == "fvp")
    assert(p.build_dir == external)
    assert(source == "default")

    -- Persist an explicit selection.
    p = assert(profiles.select(
        ws, entries, "linux", "host", state_root
    ))

    assert(p.build_exists)
    assert(p.build_dir == host)

    p, source = profiles.active(
        ws, entries, "linux", state_root
    )

    assert(p.id == "host" and source == "saved")

    -- A build directory need not exist.
    p = assert(profiles.select(
        ws, entries, "linux", "guest", state_root
    ))

    assert(not p.build_exists)
    assert(p.build_dir == guest)
    assert(not uv.fs_stat(guest))

    -- Independent project selections.
    assert(profiles.select(
        ws, entries, "hafnium", "qemu", state_root
    ))

    assert(profiles.active(
        ws, entries, "linux", state_root
    ).id == "guest")

    assert(profiles.active(
        ws, entries, "hafnium", state_root
    ).id == "qemu")

    expect_error(
        "Unknown profile",
        profiles.select(
            ws, entries, "linux", "qemu", state_root
        )
    )

    -- Profile selection must not modify the workspace manifest.
    assert(vim.deep_equal(
        original,
        vim.fn.readfile(join(root, ".nvim-systems.json"))
    ))

    -- Confirm persistence across a separate Neovim process.
    local child = join(tmp, "read-state.lua")

    assert(vim.fn.writefile({
        "vim.opt.runtimepath:prepend(vim.fn.getcwd())",

        "local ws = assert(require('systems.workspace').load("
        .. vim.inspect(root) .. "))",

        "assert(require('systems.profile_state').read(ws, 'linux', "
        .. vim.inspect(state_root) .. ") == 'guest')",
    }, child) == 0)

    local result = vim.system({
        vim.v.progpath,
        "--clean",
        "--headless",
        "-l",
        child,
    }, {
        text = true,
    }):wait()

    assert(result.code == 0, result.stderr)

    -- Independent workspaces with identical project IDs.
    local root2 = mkdir(join(tmp, "second"))

    assert(workspace.register(root2))

    assert(state.read(
        assert(workspace.load(root2)),
        "linux",
        state_root
    ) == nil)

    -- Reset returns to the manifest default.
    assert(state.clear(ws, "hafnium", state_root))

    p, source = profiles.active(
        ws, entries, "hafnium", state_root
    )

    assert(p.id == "fvp" and source == "default")

    -- A stale saved profile must not trigger silent selection.
    write_manifest(root, { declarations[1] })

    ws, entries = load(root)

    p, source = profiles.active(
        ws, entries, "linux", state_root
    )

    assert(not p and source == "stale")

    -- A single available profile may be implicitly selected.
    assert(state.clear(ws, "linux", state_root))

    p, source = profiles.active(
        ws, entries, "linux", state_root
    )

    assert(p.id == "host" and source == "single")

    -- Recover from malformed local selection state.
    local path = assert(state.path(ws, "linux", state_root))

    assert(state.write(ws, "linux", "host", state_root))
    assert(vim.fn.writefile({ "not JSON" }, path) == 0)

    p, source = profiles.active(
        ws, entries, "linux", state_root
    )

    assert(not p and source == "state_error")

    assert(profiles.select(
        ws, entries, "linux", "host", state_root
    ))

    assert(state.read(ws, "linux", state_root) == "host")

    -- Manifest validation.
    write_manifest(root, {
        declarations[1],
        declarations[1],
    })

    expect_error("duplicate profile ID", workspace.load(root))

    write_manifest(root, {
        {
            project = "linux",
            id = "a",
            build_dir = ".",
            default = true,
        },
        {
            project = "linux",
            id = "b",
            build_dir = ".",
            default = true,
        },
    })

    expect_error("multiple default", workspace.load(root))

    -- Reject profiles referring to unknown projects.
    write_manifest(root, {
        {
            project = "invalid",
            id = "a",
            build_dir = ".",
        },
    })

    ws = assert(workspace.load(root))

    expect_error(
        "unknown project",
        profiles.list(ws, assert(inventory.list(ws)))
    )

    -- Reject build paths that refer to regular files.
    write_manifest(root, {
        {
            project = "linux",
            id = "a",
            build_dir = "linux/Makefile",
        },
    })

    ws = assert(workspace.load(root))

    expect_error(
        "not a directory",
        profiles.list(ws, assert(inventory.list(ws)))
    )

    -- Arbitrary standalone projects and external sibling builds.
    local generic = mkdir(join(tmp, "axiom"))

    write_manifest(generic, {
        {
            project = "axiom",
            id = "debug",
            build_dir = "../external build",
        },
    }, {
        {
            path = ".",
            id = "axiom",
            kind = "freestanding",
        },
    })

    local generic_ws, generic_entries = load(generic)

    p, source = profiles.active(
        generic_ws,
        generic_entries,
        "axiom",
        state_root
    )

    assert(p.build_dir == external)
    assert(source == "single")

    expect_error(
        "Invalid profile ID",
        state.write(generic_ws, "axiom", "", state_root)
    )

    -- Command and context integration with isolated local state.
    write_manifest(root, declarations)

    vim.env.XDG_STATE_HOME = mkdir(join(tmp, "xdg-state"))

    assert(vim.startswith(
        vim.fn.stdpath("state"),
        vim.env.XDG_STATE_HOME
    ))

    package.preload["systems.artifacts"] = function()
        return { setup = function() end }
    end

    require("systems").setup()

    vim.cmd.edit(
        vim.fn.fnameescape(join(linux, "drivers", "test.c"))
    )

    vim.cmd("SystemsProfileSelect guest")

    local ctx = assert(require("systems.context").resolve(0))

    assert(ctx.project.id == "linux")
    assert(ctx.active_profile.id == "guest")
    assert(ctx.profile_selection == "saved")

    vim.cmd("SystemsProfileReset")

    ctx = assert(require("systems.context").resolve(0))

    assert(not ctx.active_profile)
    assert(ctx.profile_selection == "unselected")

    -- Interactive picker integration.
    local old_select = vim.ui.select

    vim.ui.select = function(items, opts, callback)
        assert(#items == 2)
        callback(items[2])
    end

    vim.cmd("SystemsProfileSelect")

    vim.ui.select = old_select

    ctx = assert(require("systems.context").resolve(0))

    assert(ctx.active_profile.id == "host")

    -- Report integration.
    local old_print = vim.print
    local report

    vim.print = function(value)
        report = value
    end

    vim.cmd("SystemsProfiles")

    vim.print = old_print

    assert(report.active_profile.id == "host")
    assert(#report.profiles == 2)
    assert(vim.fn.getcwd() == old_cwd)
end

local ok, err = xpcall(run, debug.traceback)

vim.env.XDG_STATE_HOME = old_xdg
vim.fn.delete(tmp, "rf")

if not ok then
    error(err)
end

print("PASS: systems build profiles")
