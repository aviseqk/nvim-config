vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local A = require("systems.artifacts.analysis")
local memory = require("systems.artifacts.memory")
local artifact = require("systems.artifacts.artifact")
local index = require("systems.artifacts.index")
local inspector = require("systems.artifacts")

local dir = vim.fn.tempname()

vim.fn.mkdir(dir, "p")

local function load(item, kind, reader)
    local done, rows, err

    index.load(item, kind, reader, function(r, e)
        rows, err, done = r, e, true
    end)

    assert(vim.wait(30000, function()
        return done
    end))

    return assert(rows, err)
end

local function find(rows, field, value)
    for _, row in ipairs(rows) do
        if row[field] == value then
            return row
        end
    end

    error("Missing " .. field .. ": " .. value)
end

local function text()
    return table.concat(
        api.nvim_buf_get_lines(
            0, 0, -1, false
        ),
        "\n"
    )
end

local function key(k)
    api.nvim_feedkeys(
        vim.keycode(k),
        "mx",
        false
    )
end

local function ready(name)
    assert(vim.wait(15000, function()
        return text():find(
                "Action: " .. name .. "\n",
                1,
                true
            )
            and text():find("Exit: 0", 1, true)
    end), text())
end

local function select_line(value)
    for i, line in ipairs(
        api.nvim_buf_get_lines(0, 0, -1, false)
    ) do
        if line:find(value, 1, true) then
            api.nvim_win_set_cursor(0, { i, 0 })
            key("<CR>")
            return
        end
    end

    error("Missing: " .. value .. "\n" .. text())
end

local function choose(name, input)
    key("a")

    local old = vim.ui.input

    vim.ui.input = function(_, cb)
        cb(input)
    end

    select_line(name)

    vim.ui.input = old

    ready(name)
end

local function inspect(item, reader)
    local data = {
        sections = load(item, "sections", reader),
        segments = load(item, "segments", reader),
        symbols = load(item, "symbols", reader),
    }

    local bss = find(
        data.sections,
        "name",
        ".bss"
    )

    local fn = find(
        data.symbols,
        "name",
        "fixture_probe"
    )

    local section = find(
        data.sections,
        "number",
        fn.section
    )

    assert(memory.inside(
        fn.address,
        section.address,
        section.size
    ))

    local result = assert(memory.describe(
        item,
        "mem_address",
        fn.address,
        data
    ))

    local report =
        table.concat(result.lines, "\n")

    assert(
        report:find(
            "Nearest symbol: fixture_probe",
            1,
            true
        ),
        report
    )

    -- Forward/reverse translation must agree.
    local off

    for _, p in ipairs(data.segments) do
        if memory.contains_segment(p, section) then
            off = assert(
                memory.va_to_file(p, fn.address)
            )

            assert(A.compare(
                memory.file_to_va(p, off),
                fn.address
            ) == 0)
        end
    end

    assert(off)

    -- Read actual artifact bytes.
    local raw = assert(memory.describe(
        item,
        "mem_bytes",
        off .. " " .. A.add(off, "10"),
        {}
    ))

    assert(#raw.lines == 2)

    -- The large .bss variable should have no file backing.
    local z = find(
        data.symbols,
        "name",
        "zero_buffer"
    )

    local zeros = assert(memory.describe(
        item,
        "mem_address",
        z.address,
        data
    ))

    assert(
        table.concat(zeros.lines, "\n"):find(
            "Zero-fill tail",
            1,
            true
        )
    )

    local br = assert(memory.describe(
        item,
        "mem_section",
        bss.number,
        data
    ))

    assert(
        table.concat(br.lines, "\n"):find(
            "NOBITS: no stored",
            1,
            true
        )
    )

    for _, link in pairs(br.links) do
        assert(link.id ~= "mem_bytes")
    end

    -- Byte windows must be bounded.
    assert(not memory.describe(
        item,
        "mem_bytes",
        "0x0 0x101",
        {}
    ))

    return fn.address
end

local function test()
    -- Exact arithmetic at kernel virtual addresses.

    assert(
        A.subtract(
            "ffff800081139108",
            "ffff800081139100"
        ) == "0x0000000000000008"
    )

    assert(not A.subtract("0", "1"))

    local p = {
        type = "LOAD",

        address = "0xffff800080000000",
        offset = "0x10000",

        filesz = "0x1000",
        memsz = "0x2000",
    }

    assert(
        memory.va_to_file(
            p,
            "ffff800080000004"
        ) == "0x0000000000010004"
    )

    assert(
        memory.file_to_va(
            p,
            "10004"
        ) == "0xffff800080000004"
    )

    local off, status = memory.va_to_file(
        p,
        "ffff800080001000"
    )

    assert(not off and status == "zero-fill")

    assert(not memory.inside(
        "ffff800080002000",
        p.address,
        p.memsz
    ))

    assert(memory.inside(
        "ffffffffffffffff",
        "ffffffffffffffff",
        "1"
    ))

    -- Build a disposable test executable.

    local source = dir .. "/fixture.c"
    local elf = dir .. "/fixture"

    vim.fn.writefile({
        "volatile int zero_buffer[4096];",
        "int fixture_probe(void) { return zero_buffer[0]; }",
        "int main(void) { return fixture_probe(); }",
    }, source)

    local built = vim.system({
        "cc",
        "-g",
        "-O0",
        "-o",
        elf,
        source,
    }):wait()

    assert(built.code == 0, built.stderr)

    local item = assert(artifact.identify(elf))
    local reader = vim.fn.exepath("readelf")

    local va = inspect(item, reader)

    local llvm = vim.fn.exepath("llvm-readelf")

    if llvm ~= "" then
        assert(
            A.compare(
                inspect(item, llvm),
                va
            ) == 0
        )
    end

    -- Test high-address AArch64 program headers when
    -- the corresponding cross tools are available.

    local as = vim.fn.exepath(
        "aarch64-linux-gnu-as"
    )

    local ld = vim.fn.exepath(
        "aarch64-linux-gnu-ld"
    )

    if as ~= "" and ld ~= "" then
        local asm = dir .. "/high.S"
        local obj = dir .. "/high.o"
        local high = dir .. "/high.elf"

        vim.fn.writefile({
            ".global entry",
            ".text",
            "entry:",
            "ret",
            ".bss",
            ".space 32",
        }, asm)

        assert(vim.system({
            as,
            "-o",
            obj,
            asm,
        }):wait().code == 0)

        assert(vim.system({
            ld,
            "-Ttext=0xffff800080001000",
            "-e",
            "entry",
            "-o",
            high,
            obj,
        }):wait().code == 0)

        local high_item =
            assert(artifact.identify(high))

        for _, r in ipairs(
            llvm ~= ""
            and { reader, llvm }
            or { reader }
        ) do
            local ph = load(
                high_item,
                "segments",
                r
            )

            local found

            for _, seg in ipairs(ph) do
                local offset = memory.va_to_file(
                    seg,
                    "ffff800080001000"
                )

                if offset then
                    assert(A.compare(
                        memory.file_to_va(seg, offset),
                        "ffff800080001000"
                    ) == 0)

                    found = true
                end
            end

            assert(found)
        end

        print(
            "AArch64 high-address memory translation passed"
        )
    end

    -- Cancelled requests must not deliver results.

    local called = false

    local cancel = memory.run(
        item,
        reader,
        "mem_address",
        va,
        {},
        function()
            called = true
        end
    )

    cancel()

    vim.wait(50)

    assert(not called)

    -- ET_REL is not an ordinary linked image.

    local obj = dir .. "/fixture.o"

    assert(vim.system({
        "cc",
        "-c",
        "-g",
        "-o",
        obj,
        source,
    }):wait().code == 0)

    local rel = assert(artifact.identify(obj))

    assert(not memory.describe(
        rel,
        "mem_address",
        "0x0",
        {}
    ))

    -- Validate UI links and history integration.

    inspector.setup({
        readelf = reader,
    })

    vim.cmd("ArtifactInspect " .. elf)

    ready("ELF header")

    choose("Linked address lookup", va)

    assert(text():find(
        "Nearest symbol: fixture_probe",
        1,
        true
    ))

    select_line("Mapped file offset:")
    ready("File offset lookup")

    select_line("Inspect file bytes:")
    ready("File byte window")

    key("[h")
    ready("File offset lookup")

    key("[h")
    ready("Linked address lookup")

    select_line("Disassemble address window")
    ready("Disassemble address range")

    assert(text():find(
        "fixture_probe",
        1,
        true
    ))

    key("[h")
    ready("Linked address lookup")

    select_line("Section [")
    ready("Section details")

    select_line("List symbols in section")
    ready("Symbols in section")

    assert(text():find(
        "fixture_probe",
        1,
        true
    ))

    -- Section-scoped interactive search.

    key("gL")

    assert(vim.wait(15000, function()
        return vim.bo.filetype == "artifactsearch"
    end))

    local query = api.nvim_get_current_buf()

    api.nvim_buf_set_lines(
        query,
        0, -1, false,
        { "fixture_probe" }
    )

    api.nvim_exec_autocmds("TextChanged", {
        buffer = query,
    })

    assert(vim.wait(15000, function()
        for _, win in ipairs(
            api.nvim_tabpage_list_wins(0)
        ) do
            local b = api.nvim_win_get_buf(win)

            if vim.bo[b].filetype
                == "artifactsearchresults" then
                return table.concat(
                    api.nvim_buf_get_lines(
                        b, 0, -1, false
                    ),
                    "\n"
                ):find("fixture_probe", 1, true)
            end
        end
    end))

    key("<Esc>")

    ready("Symbols in section")

    key("q")
end

local ok, err = xpcall(
    test,
    debug.traceback
)

vim.fn.delete(dir, "rf")

assert(ok, err)

print("Artifact memory tests passed")
