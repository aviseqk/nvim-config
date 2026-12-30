vim.opt.runtimepath:prepend(vim.fn.getcwd())

local workspace = require("systems.workspace")
local inventory = require("systems.inventory")

local uv = vim.uv
local join = vim.fs.joinpath
local tmp = vim.fn.tempname()

vim.fn.mkdir(tmp, "p")

local function mkdir(path)
    vim.fn.mkdir(path, "p")
    return path
end

local function fixture(root, files, dirs)
    mkdir(root)

    for _, dir in ipairs(dirs) do
        mkdir(join(root, dir))
    end

    for _, file in ipairs(files) do
        assert(vim.fn.writefile({}, join(root, file)) == 0)
    end

    return root
end

local function manifest(root, options)
    local data = vim.tbl_extend("force", {
        version = 1,
        name = "test",
    }, options)

    assert(vim.fn.writefile(
        { vim.json.encode(data) },
        join(root, ".nvim-systems.json")
    ) == 0)
end

local function list(root)
    return assert(inventory.list(assert(workspace.load(root))))
end

local function index(entries)
    local result = {}

    for _, entry in ipairs(entries) do
        result[entry.id] = entry
    end

    return result
end

local function expect_error(fragment, result, err)
    assert(
        result == nil
        and type(err) == "string"
        and err:find(fragment, 1, true),
        tostring(err)
    )
end

local function linux(root)
    return fixture(
        root,
        { "Makefile", "Kconfig" },
        { "arch", "kernel", "drivers", "init", "scripts" }
    )
end

local function run()
    local root = mkdir(join(tmp, "workspace space"))

    -- Build representative source project fixtures.
    local l = linux(join(root, "linux"))

    fixture(join(root, "hafnium"), {},
        { "project", "src", "inc", "vmlib" })

    fixture(join(root, "tf-a"), { "Makefile" },
        { "bl31", "plat", "make_helpers", "fdts" })

    fixture(join(root, "u-boot"), { "Makefile", "Kconfig" },
        { "arch", "board", "boot", "cmd", "configs" })

    fixture(join(root, "optee_os"), { "Makefile" },
        { "core", "ta", "ldelf", "mk" })

    fixture(join(root, "buildroot"), { "Makefile", "Config.in" },
        { "package", "toolchain", "fs", "system" })

    fixture(
        join(root, "third_party", "qemu-11.1.2"),
        { "meson.build", "qemu-options.hx" },
        { "include/qemu", "target" }
    )

    -- These directories must not be automatically inventoried.
    linux(join(root, "out", "fake"))
    linux(join(root, ".hidden", "fake"))
    linux(join(root, "linux", "embedded"))
    linux(join(root, "too", "deep", "linux"))

    local nested = linux(join(root, "nested-workspace"))

    assert(workspace.register(nested))

    local sp = mkdir(join(root, "guest", "reference-sp"))
    local other = mkdir(join(tmp, "outside"))

    assert(uv.fs_symlink(other, join(root, "external")))

    -- Automatic discovery.
    assert(workspace.register(root))

    local entries = list(root)

    assert(#entries == 7, vim.inspect(entries))

    local expected = {
        linux = "linux",
        hafnium = "hafnium",
        ["tf-a"] = "tfa",
        ["u-boot"] = "uboot",
        optee_os = "optee",
        buildroot = "buildroot",
        ["third_party/qemu-11.1.2"] = "qemu",
    }

    local by_id = index(entries)

    for id, kind in pairs(expected) do
        assert(by_id[id].kind == kind)
        assert(by_id[id].origin == "discovered")
    end

    -- Explicit declarations and overrides.
    manifest(root, {
        projects = {
            {
                path = "linux",
                id = "kernel",
            },
            {
                path = "guest/reference-sp",
                id = "reference-sp",
                kind = "freestanding",
            },
            {
                path = "linux/embedded",
                id = "embedded",
            },
        },
    })

    entries = list(root)
    by_id = index(entries)

    assert(#entries == 9)
    assert(not by_id.linux)

    assert(by_id.kernel.root == l)
    assert(by_id.kernel.kind == "linux")

    assert(by_id["reference-sp"].root == sp)
    assert(by_id["reference-sp"].kind == "freestanding")

    -- Most-specific containing project.
    assert(inventory.find(
        entries,
        join(l, "drivers", "virtio.c")
    ).id == "kernel")

    assert(inventory.find(
        entries,
        join(l, "embedded", "init", "main.c")
    ).id == "embedded")

    -- Prevent false matches based on string prefixes.
    assert(not inventory.find(
        entries,
        join(root, "linux-other", "main.c")
    ))

    -- Explicit-only inventory.
    manifest(root, {
        projects = { { path = "linux" } },
        auto_discover = false,
    })

    assert(#list(root) == 1)

    -- Collisions between declared and discovered project IDs.
    manifest(root, {
        projects = {
            {
                path = "guest/reference-sp",
                id = "linux",
            },
        },
    })

    expect_error(
        "Duplicate project ID",
        inventory.list(assert(workspace.load(root)))
    )

    -- Invalid or unresolved project paths.
    manifest(root, {
        projects = { { path = "../outside" } },
    })

    expect_error("path must not contain", workspace.load(root))

    manifest(root, {
        projects = { { path = "external" } },
    })

    expect_error(
        "symlink",
        inventory.list(assert(workspace.load(root)))
    )

    manifest(root, {
        projects = { { path = "missing" } },
    })

    expect_error(
        "missing or invalid",
        inventory.list(assert(workspace.load(root)))
    )

    manifest(root, {
        projects = { { path = "nested-workspace" } },
    })

    expect_error(
        "nested workspace",
        inventory.list(assert(workspace.load(root)))
    )

    -- Invalid manifest declarations.
    manifest(root, {
        projects = {
            { path = "linux" },
            { path = "linux", id = "other" },
        },
    })

    expect_error("duplicate project path", workspace.load(root))

    manifest(root, {
        projects = {
            { path = "linux",   id = "same" },
            { path = "hafnium", id = "same" },
        },
    })

    expect_error("duplicate project ID", workspace.load(root))

    manifest(root, {
        auto_discover = "false",
    })

    expect_error("must be a boolean", workspace.load(root))

    manifest(root, {
        projects = vim.empty_dict(),
    })

    expect_error("must be a JSON array", workspace.load(root))

    manifest(root, {
        projects = {},
    })

    assert(#list(root) == 7)

    -- Standalone recognized project.
    local standalone = linux(join(tmp, "standalone"))

    assert(workspace.register(standalone))
    assert(list(standalone)[1].id == ".")

    -- Standalone arbitrary project.
    local generic = mkdir(join(tmp, "axiom"))

    manifest(generic, {
        projects = {
            { path = ".", id = "axiom" },
        },
    })

    assert(list(generic)[1].kind == "generic")

    -- Verify the discovery budget and explicit-only mode.
    local large = mkdir(join(tmp, "large"))

    assert(workspace.register(large))

    for i = 1, 512 do
        mkdir(join(large, tostring(i)))
    end

    expect_error(
        "exceeds 512 directories",
        inventory.list(assert(workspace.load(large)))
    )

    manifest(large, {
        auto_discover = false,
    })

    assert(#list(large) == 0)

    -- Verify command wiring without initializing the Artifact Inspector.
    package.preload["systems.artifacts"] = function()
        return {
            setup = function() end,
        }
    end

    require("systems").setup()

    local old_print = vim.print
    local report

    vim.print = function(value)
        report = value
    end

    local cwd = vim.fn.getcwd()

    vim.cmd("SystemsProjects " .. vim.fn.fnameescape(root))

    assert(report and #report.projects == 7)

    vim.cmd.edit(
        vim.fn.fnameescape(join(l, "drivers", "test.c"))
    )

    report = nil

    vim.cmd("SystemsProjects")

    assert(report and #report.projects == 7)
    assert(report.active_project.id == "linux")
    assert(vim.fn.getcwd() == cwd)

    vim.print = old_print
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(tmp, "rf")

if not ok then
    error(err)
end

print("PASS: systems project inventory")
