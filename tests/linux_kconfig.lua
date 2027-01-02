vim.opt.rtp:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " kernel"

local d = {
    root = root,
    rows = {},
    source = "test.c",
    selection = "unselected",
}

package.loaded["systems.linux.context"] = {
    collect = function()
        return d
    end,
}

package.loaded["systems.artifacts"] = {
    setup = function() end,
}

local function run()
    vim.fn.mkdir(root .. "/drivers", "p")

    local function write(name, lines)
        vim.fn.writefile(
            lines,
            root .. "/" .. name
        )
    end

    write("Kconfig", {
        "config TEST_EXTRA",
        "menuconfig TEST",
        "    depends on BUS",
    })

    write("drivers/Kconfig.bus", {
        "config BUS",
    })

    write("drivers/Makefile", {
        "# CONFIG_TEST",
        "obj-$(CONFIG_TEST) += test.o",
    })

    write("drivers/Kbuild", {
        "obj-$(CONFIG_TEST_EXTRA) += other.o",
    })

    write(".config", {
        "CONFIG_BUS=y",
    })

    require("systems").setup()

    vim.api.nvim_set_current_line("CONFIG_TEST")

    local function expect(file, num)
        assert(vim.wait(3000, function()
            return vim.api.nvim_buf_get_name(0)
                == root .. "/" .. file
        end), file)

        assert(vim.fn.line(".") == num)
    end

    -- Locate an exact menuconfig declaration.
    -- CONFIG_TEST_EXTRA must not match.
    vim.cmd("LinuxKconfig")

    expect("Kconfig", 2)

    -- Navigate a bare dependency from inside Kconfig.
    vim.cmd("normal! 3G$")

    vim.cmd("LinuxKconfig")

    expect("drivers/Kconfig.bus", 1)

    vim.cmd("close")
    vim.cmd("close")

    -- Locate a Makefile reference.
    -- Ignore the commented occurrence.
    vim.cmd("LinuxKbuild")

    expect("drivers/Makefile", 2)

    vim.cmd("close")

    -- Enable a build context.
    d.build = root
    d.profile = "test"
    d.selection = "saved"

    -- The requested symbol is absent from .config.
    vim.cmd("LinuxConfig CONFIG_TEST")

    assert(vim.fn.getline("."):find("absent"))

    -- Its source declaration must still be navigable.
    vim.cmd("normal K")

    expect("Kconfig", 2)

    vim.cmd("close")

    -- Its build reference must also be navigable.
    vim.cmd("normal M")

    expect("drivers/Makefile", 2)

    vim.cmd("close")
    vim.cmd("normal q")

    -- Introduce a second definition.
    write("drivers/Kconfig", {
        "config TEST",
    })

    vim.ui.select = function(items, _, cb)
        assert(#items == 2)

        cb(items[2])
    end

    vim.cmd("LinuxKconfig CONFIG_TEST")

    expect("drivers/Kconfig", 1)

    vim.cmd("close")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux Kconfig and Kbuild navigation")
