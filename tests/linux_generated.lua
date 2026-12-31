vim.opt.runtimepath:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " builds"

local function write(path)
    vim.fn.mkdir(
        vim.fs.dirname(path),
        "p"
    )

    assert(
        vim.fn.writefile({
            "/* test */",
        }, path) == 0
    )
end

local function run()
    local host = root .. "/host"
    local guest = root .. "/guest"

    local file = root .. "/linux/main.c"

    local hdr =
        "/arch/arm64/include/generated/uapi/asm/types.h"

    -- Host build.
    write(file)

    write(host .. hdr)

    write(
        host .. "/include/generated/compile.h"
    )

    write(
        host .. "/include/generated/uapi/linux/version.h"
    )

    -- Non-header output should be excluded.
    write(
        host .. "/include/generated/noise.o"
    )

    -- Independent guest fixture with another architecture.
    write(
        guest .. "/arch/x86/include/generated/asm/guest.h"
    )

    vim.cmd.edit(
        vim.fn.fnameescape(file)
    )

    local ctx = {
        project = {
            root = root .. "/linux",
            kind = "linux",
        },

        file = file,
    }

    package.loaded["systems.context"] = {
        resolve = function()
            return ctx
        end,
    }

    local function has(text)
        return vim.fn.search(text, "nw") > 0
    end

    require("systems.linux").open()

    -- No active build.
    vim.cmd("normal G")

    assert(has("No build entries"))

    -- Select host.
    ctx.active_profile = {
        id = "host",
        build_dir = host,
    }

    vim.cmd("normal r")

    -- Generic and architecture-specific discovery.
    assert(has("arm64 / UAPI"))
    assert(has("version.h"))

    -- Reject unrelated build outputs.
    assert(not has("noise.o"))
    assert(not has("guest.h"))

    -- Navigate to a discovered generated header.
    assert(vim.fn.search("types.h") > 0)

    vim.cmd("normal v")

    assert(
        vim.api.nvim_buf_get_name(0) == host .. hdr
    )

    assert(vim.bo.readonly)

    vim.cmd.close()

    -- Simulate a generated header disappearing during a rebuild.
    vim.fn.delete(host .. hdr)

    vim.cmd("normal s")

    assert(vim.bo.filetype == "linuxinspect")
    assert(not has("types.h"))

    -- Simulate a newly generated header.
    write(
        host .. "/include/generated/late.h"
    )

    vim.cmd("normal r")

    assert(has("late.h"))

    -- Switch to a different build profile and architecture.
    ctx.active_profile = {
        id = "guest",
        build_dir = guest,
    }

    vim.cmd("normal r")

    assert(has("guest.h"))
    assert(not has("late.h"))

    vim.cmd("normal q")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: generated files")
