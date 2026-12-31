vim.opt.rtp:prepend(vim.fn.getcwd())

local root = vim.fn.tempname() .. " kernel"

local d = {
    root = root,
    build = root .. "/out",
    identity = {},
    source = "test.c",
    profile = "guest",
    selection = "saved",
    rows = {},
}

local function git(...)
    local r = vim.system({
        "git",
        "-C",
        root,
        "-c",
        "user.name=Test",
        "-c",
        "user.email=test@example.org",
        "-c",
        "commit.gpgSign=false",
        "-c",
        "core.hooksPath=/dev/null",
        ...,
    }, {
        text = true,
    }):wait()

    assert(r.code == 0, r.stderr)

    return vim.trim(r.stdout)
end

local function probe()
    local result

    require("systems.linux.provenance").inspect(
        d,
        function(p)
            result = p
        end
    )

    assert(vim.wait(10000, function()
        return result ~= nil
    end))

    return result
end

local function run()
    vim.fn.mkdir(d.build, "p")

    git("init", "-b", "guest")

    vim.fn.writefile({
        "int a;",
    }, root .. "/test.c")

    git("add", "test.c")
    git("commit", "-m", "original")

    local id = git("rev-parse", "HEAD")

    d.identity.release =
        "7.3-guest-g" .. id:sub(1, 12) .. "-dirty"

    -- Matching committed revision with a recorded dirty suffix.
    local p = probe()

    assert(p.commit == id)
    assert(p.result == "Same commit")
    assert(p.dirty)
    assert(not p.modified)

    -- Preserve a branch at the original build revision.
    git("branch", "snapshot")

    -- Advance the original guest branch.
    git("commit", "--allow-empty", "-m", "advance guest")

    -- Create another development branch.
    git("switch", "-c", "host")

    git("commit", "--allow-empty", "-m", "host changes")

    vim.fn.writefile({
        "int b;",
    }, root .. "/test.c")

    p = probe()

    assert(p.branch == "host")
    assert(p.modified)
    assert(p.result == "Different commits")

    assert(vim.deep_equal(p.tips, {
        "snapshot",
    }))

    assert(vim.deep_equal(p.contains, {
        "guest",
        "host",
    }))

    -- Detached checkout.
    git("switch", "--detach", id)

    assert(probe().branch == "(detached)")

    -- Conflicting generated release metadata.
    d.identity.uts = "other"

    assert(probe().result:find("disagree"))

    -- A kernel release without revision metadata.
    d.identity = {
        release = "7.3",
    }

    assert(not probe().commit)

    -- Exercise inspector navigation independently.
    package.loaded["systems.linux.context"] = {
        collect = function()
            return d
        end,
    }

    require("systems.linux.ui").open()

    vim.cmd("normal P")

    assert(vim.wait(10000, function()
        return vim.fn.search(
            "REVISION COMPARISON",
            "nw"
        ) > 0
    end))

    -- An obsolete request must not overwrite Home.
    vim.cmd("normal PH")

    vim.wait(250)

    assert(vim.fn.search("BUILD IDENTITY", "nw") > 0)

    vim.cmd("normal q")
end

local ok, err = xpcall(run, debug.traceback)

vim.fn.delete(root, "rf")

assert(ok, err)

print("PASS: Linux provenance")
