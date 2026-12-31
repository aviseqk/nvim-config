vim.opt.runtimepath:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " kernel"

local host = root .. "/host"
local src = root .. "/linux"

local function write(path, line)
    vim.fn.mkdir(vim.fs.dirname(path), "p")

    assert(vim.fn.writefile({ line }, path) == 0)
end

local function run()
    write(src .. "/drivers/virtio.c", "")

    write(
        host .. "/.config",
        "CONFIG_ARM64=y"
    )

    write(
        host .. "/drivers/.virtio.o.cmd",
        "savedcmd_test := gcc"
    )

    write(host .. "/drivers/virtio.o", "")

    write(
        host .. "/include/generated/compile.h",
        '#define UTS_MACHINE "aarch64"'
    )

    vim.cmd.edit(
        vim.fn.fnameescape(src .. "/drivers/virtio.c")
    )

    local buf = vim.api.nvim_get_current_buf()

    local ctx = {
        project = {
            kind = "linux",
            root = src,
        },
        file = vim.api.nvim_buf_get_name(buf),
    }

    -- Isolate the Linux subsystem from profile persistence.
    package.loaded["systems.context"] = {
        resolve = function(id)
            assert(id == buf)

            return ctx
        end,
    }

    local collect = require("systems.linux.context").collect

    -- Source-only context.
    assert(not collect(buf).build)

    -- Invalid or stale profile state must be surfaced.
    ctx.profile_error = "stale"

    assert(not collect(buf))

    ctx.profile_error = nil

    -- Select a host build.
    ctx.active_profile = {
        id = "host",
        build_dir = host,
    }

    ctx.profile_selection = "saved"

    local d = assert(collect(buf))

    assert(d.identity.arch == "arm64")
    assert(d.identity.machine == "aarch64")

    -- Open the interactive report.
    require("systems.linux").open()

    assert(not vim.bo.modifiable)

    -- Binary objects must not open as text.
    assert(vim.fn.search("virtio\\.o$") > 0)

    vim.cmd("normal s")

    assert(vim.bo.buftype == "nofile")

    -- Verify navigation to recorded compilation metadata.
    assert(vim.fn.search("virtio.o.cmd") > 0)

    vim.cmd("normal v")

    assert(
        vim.api.nvim_buf_get_name(0)
        == host .. "/drivers/.virtio.o.cmd"
    )

    assert(vim.bo.readonly)

    vim.cmd.close()

    -- Switch the profile while the report remains open.
    ctx.active_profile = {
        id = "guest",
        build_dir = root .. "/guest",
    }

    vim.cmd("normal r")

    assert(vim.fn.search("Profile: guest") > 0)

    -- Closing the report returns to the original source.
    vim.cmd("normal q")

    assert(vim.api.nvim_get_current_buf() == buf)
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux context and navigation")
