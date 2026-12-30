vim.opt.runtimepath:prepend(vim.fn.getcwd())

local workspace = require("systems.workspace")

local root = vim.fn.tempname()

local function join(...)
    return vim.fs.joinpath(...)
end

local function mkdir(path)
    vim.fn.mkdir(path, "p")
end

local function write(path, lines)
    assert(vim.fn.writefile(lines, path) == 0)
end

local function run()
    mkdir(root)

    root = assert(vim.uv.fs_realpath(root))

    local linux = join(root, "linux")
    local hafnium = join(root, "hafnium")

    mkdir(join(linux, ".git"))
    mkdir(join(linux, "drivers", "virtio"))

    mkdir(join(hafnium, ".git"))
    mkdir(join(hafnium, "src"))

    local linux_file = join(
        linux,
        "drivers",
        "virtio",
        "virtio.c"
    )

    local hafnium_file = join(
        hafnium,
        "src",
        "main.c"
    )

    write(linux_file, { "int virtio_test;" })
    write(hafnium_file, { "int hafnium_test;" })

    -- No enclosing workspace yet.
    local missing, missing_err =
        workspace.discover(linux_file)

    assert(missing == nil)
    assert(missing_err == nil)

    -- Explicit registration.
    local registered, err = workspace.register(root)

    assert(registered, err)
    assert(registered.root == root)
    assert(registered.version == 1)

    local manifest = join(root, ".nvim-systems.json")

    assert(vim.fn.filereadable(manifest) == 1)

    -- Verify persistent loading.
    local loaded, load_err = workspace.load(root)

    assert(loaded, load_err)
    assert(loaded.name == registered.name)

    -- Multiple nested Git repositories.
    local linux_workspace = assert(
        workspace.discover(linux_file)
    )

    local hafnium_workspace = assert(
        workspace.discover(hafnium_file)
    )

    assert(linux_workspace.root == root)
    assert(hafnium_workspace.root == root)

    -- Duplicate registration must preserve the manifest.
    local before = vim.fn.readfile(manifest)

    local duplicate, duplicate_err =
        workspace.register(root)

    assert(duplicate == nil)
    assert(duplicate_err ~= nil)

    assert(vim.deep_equal(
        before,
        vim.fn.readfile(manifest)
    ))

    -- Nested standalone workspace.
    local nested = assert(workspace.register(linux))

    assert(nested.root == linux)

    local nearest = assert(
        workspace.discover(linux_file)
    )

    assert(nearest.root == linux)

    -- A malformed nested manifest must not silently
    -- fall back to the outer workspace.
    local nested_manifest = join(
        linux,
        ".nvim-systems.json"
    )

    write(nested_manifest, { "{ invalid JSON" })

    local invalid, invalid_err =
        workspace.discover(linux_file)

    assert(invalid == nil)
    assert(invalid_err ~= nil)

    -- Unsupported manifest version.
    write(nested_manifest, {
        '{"version":999,"name":"test"}',
    })

    local unsupported, version_err =
        workspace.load(linux)

    assert(unsupported == nil)
    assert(version_err ~= nil)

    -- Blank workspace name.
    write(nested_manifest, {
        '{"version":1,"name":"   "}',
    })

    local blank, name_err = workspace.load(linux)

    assert(blank == nil)
    assert(name_err ~= nil)

    -- Unrecognized freestanding project.
    local firmware = join(root, "firmware")

    mkdir(join(firmware, "src"))

    local firmware_file = join(
        firmware,
        "src",
        "entry.c"
    )

    write(firmware_file, { "void entry(void) {}" })

    local firmware_workspace = assert(
        workspace.discover(firmware_file)
    )

    assert(firmware_workspace.root == root)

    -- Non-existent registration target.
    local nonexistent, path_err =
        workspace.register(join(root, "missing"))

    assert(nonexistent == nil)
    assert(path_err ~= nil)

    print("PASS: systems workspace registration and discovery")
end

local ok, failure = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

if not ok then
    error(failure)
end
