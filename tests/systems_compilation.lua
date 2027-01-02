vim.opt.rtp:prepend(vim.fn.getcwd())

local compilation = require("systems.compilation")

local root = vim.fn.tempname() .. " kernel"

local function run()
    local host = root .. "/host"
    local guest = root .. "/guest"

    vim.fn.mkdir(host, "p")
    vim.fn.mkdir(guest, "p")

    local host_db = host .. "/compile_commands.json"
    local guest_db = guest .. "/compile_commands.json"

    vim.fn.writefile({ "[]" }, host_db)

    local host_profile = {
        id = "host",
        build_dir = host,
    }

    local guest_profile = {
        id = "guest",
        build_dir = guest,
    }

    local function report(profile, output)
        return table.concat(
            compilation.summary(profile, output),
            "\n"
        )
    end

    local function contains(text, expected)
        assert(
            text:find(expected, 1, true),
            "Expected: " .. expected .. "\n" .. text
        )
    end

    local output = table.concat({
        "I[10:00:00] Loaded compilation database from "
            .. host_db,

        "I[10:00:00] Compile command from CDB is: ["
            .. host .. "] gcc -c test.c",

        "E[10:00:01] Example diagnostic",
    }, "\n")

    -- Matching selected and loaded database.
    local result = report(host_profile, output)

    contains(result, "Profile at launch: host")
    contains(result, "Database path matches")
    contains(result, "Command: database command")
    contains(result, "Compile directory: " .. host)
    contains(result, "Error log lines: 1")

    -- Selected database is missing.
    result = report(guest_profile, output)

    contains(
        result,
        "WARNING: selected database unavailable"
    )

    -- Both databases exist but clangd loaded the other one.
    vim.fn.writefile({ "[]" }, guest_db)

    result = report(guest_profile, output)

    contains(
        result,
        "WARNING: different database loaded"
    )

    -- A symlink resolves to the same database.
    local alias = root .. "/alias.json"

    assert(vim.uv.fs_symlink(host_db, alias))

    result = report(
        host_profile,
        "I[10:00:00] Loaded compilation database from "
            .. alias
    )

    contains(result, "Database path matches")

    -- Inferred compilation command.
    result = report(
        host_profile,
        "I[10:00:00] Compile command inferred from "
            .. "driver.c is: [/tmp] gcc test.h"
    )

    contains(result, "Command: inferred")

    -- Generic fallback.
    result = report(
        nil,
        "I[10:00:00] Generic fallback command is: "
            .. "[/tmp] clang test.c"
    )

    contains(result, "Command: fallback")
    contains(result, "Profile at launch: none")

    -- No confirmed database information.
    result = report(host_profile, "")

    contains(
        result,
        "UNKNOWN: no confirmed database path"
    )

    -- Bound diagnostics in compact output.
    local errors = {}

    for i = 1, 20 do
        errors[i] = "E[10:00:00] Error number " .. i
    end

    result = report(
        nil,
        table.concat(errors, "\n")
    )

    contains(result, "Error log lines: 20")

    assert(
        not result:find("Error number 20", 1, true)
    )
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: systems compilation context")
