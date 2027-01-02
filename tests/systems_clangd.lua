vim.opt.rtp:prepend(vim.fn.getcwd())

local api = vim.api
local lsp = vim.lsp

-- Use the current Mason installation by default.
-- Allow another executable for independent testing.
local exe = vim.env.TEST_CLANGD
    or (vim.fn.stdpath("data") .. "/mason/bin/clangd")

if vim.fn.executable(exe) ~= 1 then
    print("SKIP: set TEST_CLANGD to a clangd executable")
    return
end

local root = vim.fn.tempname() .. " kernel"

local files = {
    root .. "/one.c",
    root .. "/two.c",
}

-- Isolated systems context.
-- No dependency on a real workspace or saved profiles.
local ctx = {
    workspace = {
        root = root,
    },

    project = {
        id = "linux",
        kind = "linux",
    },

    profile_selection = "saved",
}

package.loaded["systems.context"] = {
    resolve = function()
        return ctx
    end,
}

-- Simulate the event published by systems.profiles.
local function select_build(name)
    ctx.active_profile = {
        id = name,
        project_root = root,
        build_dir = root .. "/" .. name,
    }

    api.nvim_exec_autocmds("User", {
        pattern = "SystemsProfileChanged",
        data = ctx,
    })
end

local function run()
    vim.fn.mkdir(root, "p")

    -- Two source files shared by both build profiles.
    for _, file in ipairs(files) do
        vim.fn.writefile({
            "#if BUILD == 1",
            "#error PROFILE_RED",
            "#elif BUILD == 2",
            "#error PROFILE_BLUE",
            "#else",
            "#error WRONG_DATABASE",
            "#endif",
        }, file)
    end

    -- Generate independent compilation databases.
    for i, name in ipairs({ "red", "blue" }) do
        local dir = root .. "/" .. name

        vim.fn.mkdir(dir, "p")

        local db = {}

        for _, file in ipairs(files) do
            db[#db + 1] = {
                directory = dir,
                file = file,

                arguments = {
                    "clang",
                    "-DBUILD=" .. i,
                    "-c",
                    file,
                },
            }
        end

        -- Additional translation units used by rename tests.
        for _, path in ipairs({
            root .. "/renamed.c",
            root .. "/other/one.c",
        }) do
            db[#db + 1] = {
                directory = dir,
                file = path,

                arguments = {
                    "clang",
                    "-DBUILD=" .. i,
                    "-c",
                    path,
                },
            }
        end

        vim.fn.writefile({
            vim.json.encode(db),
        }, dir .. "/compile_commands.json")
    end

    -- Independent clangd configuration for this test.
    lsp.config("clangd", {
        cmd = {
            exe,
            "--enable-config=false",
            "--background-index=false",
        },

        filetypes = { "c" },
    })

    require("systems.clangd").setup()

    lsp.enable("clangd")

    select_build("red")

    local buffers = {}

    for _, file in ipairs(files) do
        vim.cmd.edit(vim.fn.fnameescape(file))

        vim.bo.filetype = "c"

        buffers[#buffers + 1] =
            api.nvim_get_current_buf()
    end

    -- Wait for the expected diagnostic from the current
    -- client in every managed buffer.
    local function expect(name)
        local id

        local ready = vim.wait(10000, function()
            id = nil

            for _, b in ipairs(buffers) do
                local clients = lsp.get_clients({
                    bufnr = b,
                    name = "clangd",
                })

                if #clients ~= 1 then
                    return false
                end

                if id and clients[1].id ~= id then
                    return false
                end

                id = clients[1].id

                local ns =
                    lsp.diagnostic.get_namespace(
                        id,
                        false
                    )

                local found = false

                local diagnostics = vim.diagnostic.get(
                    b,
                    { namespace = ns }
                )

                for _, diagnostic in ipairs(diagnostics) do
                    if diagnostic.message:find(
                            "PROFILE_" .. name,
                            1,
                            true
                        ) then
                        found = true
                    end
                end

                if not found then
                    return false
                end
            end

            return true
        end, 25)

        assert(
            ready,
            "Expected " .. name .. " in both buffers"
        )

        return id
    end

    -- Test 1: initial RED database.
    local red = expect("RED")

    -- Test 2: reselecting RED preserves the client.
    select_build("red")

    assert(expect("RED") == red)

    -- Test 3: switch to another valid database.
    select_build("blue")

    local blue = expect("BLUE")

    assert(blue ~= red)

    -- Test 4: rapid profile changes.
    select_build("red")
    select_build("blue")
    select_build("red")

    assert(expect("RED") ~= blue)

    -- Test 5: selecting a missing database.
    select_build("missing")

    for _, b in ipairs(buffers) do
        assert(#lsp.get_clients({
            bufnr = b,
            name = "clangd",
        }) == 0)
    end

    -- Test 6: restore the managed session.
    select_build("red")

    local original = expect("RED")

    -- Test 7: hiding buffers must preserve the client.
    vim.cmd.enew()

    vim.wait(80)

    assert(
        expect("RED") == original,
        "Hidden buffer lost its client"
    )

    api.nvim_set_current_buf(buffers[1])

    -- Test 8: incompatible filetype releases attachment.
    vim.bo.filetype = "text"

    assert(
        not lsp.buf_is_attached(buffers[1], original)
    )

    -- Restoring C should reuse the existing project client.
    vim.bo.filetype = "c"

    assert(expect("RED") == original)

    -- Test 9: rename inside the same managed project.
    api.nvim_buf_set_name(
        buffers[1],
        root .. "/renamed.c"
    )

    assert(expect("RED") == original)

    -- Test 10: move into another managed project.
    local other = root .. "/other"

    vim.fn.mkdir(other, "p")

    local other_ctx = {
        workspace = {
            root = other,
        },

        project = {
            id = "linux",
            kind = "linux",
        },

        profile_selection = "saved",

        active_profile = {
            id = "blue",
            project_root = other,
            build_dir = root .. "/blue",
        },
    }

    package.loaded["systems.context"].resolve = function(b)
        local path = api.nvim_buf_get_name(b)

        if vim.fs.dirname(path) == other then
            return other_ctx
        end

        return ctx
    end

    local both = buffers

    buffers = { both[1] }

    api.nvim_buf_set_name(
        both[1],
        other .. "/one.c"
    )

    local other_id = expect("BLUE")

    assert(other_id ~= original)

    assert(
        lsp.buf_is_attached(both[2], original),
        "First project's remaining buffer lost its client"
    )

    -- Test 11: return to the original project.
    buffers = both

    api.nvim_buf_set_name(buffers[1], files[1])

    assert(expect("RED") == original)

    assert(vim.wait(5000, function()
        return not lsp.get_client_by_id(other_id)
    end), "Empty secondary session was not retired")

    -- Test 12: explicit restart.
    vim.cmd("SystemsClangdRestart")

    local restarted = expect("RED")

    assert(
        restarted ~= original,
        "Explicit restart reused the old client"
    )

    -- Test 13: unloading one buffer preserves the client.
    api.nvim_buf_delete(buffers[2], {
        unload = true,
    })

    assert(
        lsp.buf_is_attached(buffers[1], restarted)
    )

    -- Test 14: unloading the last buffer retires the client.
    api.nvim_buf_delete(buffers[1], {
        unload = true,
    })

    assert(vim.wait(5000, function()
        return not lsp.get_client_by_id(restarted)
    end), "Last unload did not retire client")

    -- Test 15: reopening starts a fresh session.
    buffers = {}

    for _, file in ipairs(files) do
        vim.cmd.edit(vim.fn.fnameescape(file))

        vim.bo.filetype = "c"

        buffers[#buffers + 1] =
            api.nvim_get_current_buf()
    end

    assert(
        expect("RED") ~= restarted,
        "Reopened project reused a retired client"
    )
end

local ok, err = xpcall(run, debug.traceback)

lsp.enable("clangd", false)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: clangd profile switching and lifecycle")
