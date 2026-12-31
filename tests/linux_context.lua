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
    local origin = vim.api.nvim_get_current_win()
    local tab = vim.api.nvim_get_current_tabpage()

    require("systems.linux").open()

    -- Verify that the inspector owns a dedicated tab.
    assert(vim.api.nvim_get_current_tabpage() ~= tab)

    assert(#vim.api.nvim_tabpage_list_wins(0) == 1)

    assert(not vim.bo.modifiable)

    -- Verify the persistent navigation bar.
    assert(vim.wo.winbar:find("Home (H)", 1, true))

    local inspector = vim.api.nvim_get_current_buf()

    -- Verify the named inspector buffer.
    assert(
        vim.api.nvim_buf_get_name(0):find(
            "Linux Inspector [host]",
            1,
            true
        )
    )

    -- End-of-buffer markers should be hidden.
    assert(vim.opt_local.fillchars:get().eob == " ")

    -- Verify the structured Home page.
    assert(vim.fn.search("BUILD OUTPUTS") > 0)

    -- This fixture deliberately lacks Module.symvers.
    assert(vim.fn.search("✗  Module.symvers") > 0)

    -- Source page.
    vim.cmd("normal S")

    assert(vim.fn.search("Makefile") > 0)

    -- Generated files page.
    vim.cmd("normal G")

    assert(vim.fn.search("generated/compile.h") > 0)

    assert(vim.fn.search("vmlinux") == 0)

    -- Help page.
    vim.cmd("normal ?")

    assert(vim.fn.search("copy path") > 0)

    -- Home page.
    vim.cmd("normal H")

    assert(vim.fn.search("Architecture: arm64") > 0)

    -- Return to the build page for existing navigation tests.
    vim.cmd("normal B")

    -- Binary objects must not open as text.
    assert(vim.fn.search("virtio\\.o$") > 0)

    vim.cmd("normal s")

    assert(vim.bo.buftype == "nofile")

    -- Verify navigation to recorded compilation metadata.
    assert(vim.fn.search("virtio.o.cmd") > 0)

    -- Remember the selected build entry.
    local pos = vim.api.nvim_win_get_cursor(0)

    -- Visit another inspector page.
    vim.cmd("normal H")

    -- Return to the build listing.
    vim.cmd("normal B")

    -- The previous cursor position should be restored.
    assert(
        vim.deep_equal(
            pos,
            vim.api.nvim_win_get_cursor(0)
        )
    )

    -- Verify the availability indicator and selected entry.
    assert(
        vim.fn.getline("."):find(
            "✓  drivers/.virtio.o.cmd",
            1,
            true
        )
    )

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

    -- Refresh should update the inspector's buffer identity.
    assert(
        vim.api.nvim_buf_get_name(0):find(
            "[guest]",
            1,
            true
        )
    )

    vim.cmd("normal q")

    -- Closing the inspector should wipe its scratch buffer.
    assert(not vim.api.nvim_buf_is_valid(inspector))

    assert(vim.api.nvim_get_current_win() == origin)

    assert(vim.api.nvim_get_current_buf() == buf)
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux context and navigation")
