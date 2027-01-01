vim.opt.rtp:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " test"

local a = root .. "/vendor"
local b = root .. "/board"

local function run()
    vim.fn.mkdir(a, "p")
    vim.fn.mkdir(b, "p")

    local lines = {}

    -- Construct a long comparison report.
    for i = 1, 1200 do
        lines[i] = "CONFIG_TEST_" .. i .. "=y"
    end

    vim.fn.writefile(lines, a .. "/.config")

    vim.fn.writefile({
        "CONFIG_TEST_1=m",
    }, b .. "/.config")

    package.loaded["systems.artifacts"] = {
        setup = function() end,
    }

    -- External comparison must not require source discovery.
    package.loaded["systems.context"] = {
        get = function()
            error("Unexpected discovery")
        end,
    }

    require("systems").setup()

    vim.cmd(
        "LinuxConfigDiff "
        .. vim.fn.fnameescape(a)
        .. " "
        .. vim.fn.fnameescape(b .. "/.config")
    )

    assert(vim.bo.filetype == "linuxconfigdiff")

    -- Simulate scrolling to the middle of a large report.
    vim.cmd("normal! 577G")

    local symbol = vim.fn.getline("."):match(
        "CONFIG_%w+_%d+"
    )

    assert(symbol)

    assert(
        vim.wo.winbar:find("A: vendor    B: board")
    )

    -- Swap sides without losing the investigated symbol.
    vim.cmd("normal x")

    assert(
        vim.wo.winbar:find("A: board    B: vendor")
    )

    assert(
        vim.fn.getline("."):find(symbol, 1, true)
    )

    vim.cmd("normal q")

    -- Test an external filename containing a percent character.
    vim.fn.rename(
        b .. "/.config",
        b .. "/reference%1"
    )

    package.loaded["systems.context"].get = function()
        return {
            workspace = {},
            file = "test.c",
        }
    end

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

    -- A single registered profile is sufficient for mixed inputs.
    package.loaded["systems.profiles"] = {
        list = function()
            return {
                {
                    id = "debug",
                    project_id = "kernel",
                    build_dir = a,
                },
            }
        end,
    }

    local ref = b .. "/reference%1"

    require("systems.linux.compare").run({
        "debug",
        ref,
    })

    assert(
        vim.wo.winbar:find(
            "reference%%1",
            1,
            true
        )
    )

    vim.cmd("normal q")

    -- Exercise integration with the Linux Inspector.
    package.loaded["systems.linux.context"] = {
        collect = function()
            return {
                root = root,
                build = a,
                profile = "debug",
                selection = "saved",
                rows = {},
            }
        end,
    }

    vim.ui.select = function(opts, _, cb)
        cb(opts[#opts])
    end

    vim.ui.input = function(_, cb)
        cb(ref)
    end

    -- Also exercises LinuxConfig on an empty line.
    vim.cmd("LinuxConfig")

    vim.cmd("normal D")

    assert(vim.bo.filetype == "linuxconfigdiff")

    vim.cmd("normal q")

    assert(vim.bo.filetype == "linuxinspect")

    vim.cmd("normal q")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: external configs and inspector")
