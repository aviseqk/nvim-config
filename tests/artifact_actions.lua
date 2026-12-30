-- From the configuration root:
-- nvim --clean --headless -l tests/artifact_actions.lua

vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local inspector = require("systems.artifacts")
local runner = require("systems.artifacts.runner")

local readers =
    require("systems.artifacts.tools").readers({})

local function report()
    return table.concat(
        api.nvim_buf_get_lines(0, 0, -1, false),
        "\n"
    )
end

local function wait_for(pattern)
    assert(vim.wait(12000, function()
        return report():find(pattern, 1, true) ~= nil
    end, 10), report())
end

local function choose(id)
	vim.cmd("normal a")

	assert(vim.bo.filetype == "artifactnav")

	local list = actions.list({ format = "elf" })

	for _, action in ipairs(list) do
		if action.id == id then
			local label = action.label or action.name
			local row

			for nr, line in ipairs(
				api.nvim_buf_get_lines(0, 0, -1, false)
			) do
				if line:match("^%s*>?%s*(.-)%s*$") == label then
					row = nr
					break
				end
			end

			assert(row, "Missing navigation row: " .. label)

			api.nvim_win_set_cursor(0, { row, 0 })

			api.nvim_feedkeys(
				vim.keycode("<CR>"),
				"mx",
				false
			)

			assert(vim.bo.filetype == "artifactinspect")

			return
		end
	end

	error("Unknown action " .. id)
end

local path = "/usr/bin/ls"

local item = assert(artifact.identify(path))

local available = vim.tbl_filter(
	function(action)
		return action.tool == "readelf"
			and not action.input
                        and not action.structured
	end,
	actions.list(item)
)

assert(#available == 9)
assert(available[1].id == "header")

assert(#actions.list({
    format = "unknown",
}) == 0)

assert(#readers > 0)

-- Test every operation against every discovered reader.
for _, reader in ipairs(readers) do

    inspector.setup({
        readelf = reader,
    })

    vim.cmd("ArtifactInspect " .. path)

    local buf = api.nvim_get_current_buf()

    for _, action in ipairs(available) do

        choose(action.id)

        wait_for("Exit: 0")

        assert(api.nvim_get_current_buf() == buf)

        assert(report():find(
            "Action: " .. action.name .. "\n",
            1,
            true
        ))

        assert(report():find(
            "Arguments: "
                .. table.concat(action.args, " ")
                .. "\n",
            1,
            true
        ))

        assert(report():find(
            "Reader: " .. reader,
            1,
            true
        ))

        assert(not report():find(
            "Reading " .. action.name .. "...",
            1,
            true
        ))

        assert(not vim.bo[buf].modifiable)
    end

    -- Refresh must retain the selected action.
    choose("sections")

    wait_for("Exit: 0")

    vim.cmd("normal r")

    wait_for("Exit: 0")

    assert(report():find(
        "Action: Section headers",
        1,
        true
    ))

    -- Cancelling the action picker must preserve the report.
    local previous = report()

    vim.cmd("normal a")

    api.nvim_feedkeys(
	vim.keycode("<Tab>"),
	"mx",
	false
    )

    assert(report() == previous)
end

-- Test the runner independently with intentionally small limits.
local function execute(argv, opts)
    local result

    local job, err = runner.run(
        argv,
        function(res)
            result = res
        end,
        opts
    )

    assert(job, err)

    assert(vim.wait(5000, function()
        return result ~= nil
    end, 10))

    return result
end

local result = execute({
    "/bin/sh",
    "-c",
    "printf '1234567890'; printf 'abcdefghij' >&2",
}, {
    stdout_bytes = 5,
    stderr_bytes = 4,
})

assert(result.code == 0)

assert(
    result.stdout == "12345"
    and result.stdout_truncated
)

assert(
    result.stderr == "abcd"
    and result.stderr_truncated
)

-- Line limit.
result = execute({
    "/bin/sh",
    "-c",
    "printf 'one\\ntwo\\nthree\\n'",
}, {
    stdout_lines = 2,
})

assert(
    result.stdout == "one\ntwo\n"
    and result.stdout_truncated
)

-- Exactly reaching a limit should not imply truncation.
result = execute({
    "/bin/sh",
    "-c",
    "printf 'one\\ntwo\\n'",
}, {
    stdout_lines = 2,
})

assert(
    result.stdout == "one\ntwo\n"
    and not result.stdout_truncated
)

-- Verify timeout handling.
result = execute({
    "/bin/sleep",
    "5",
}, {
    timeout = 100,
})

assert(result.code == 124, vim.inspect(result))

-- Ensure a superseded process cannot overwrite a newer report.
local helper = vim.fn.tempname()

vim.fn.writefile({
    "#!/bin/sh",
    'if [ "$1" = "-sW" ]; then exec sleep 2; fi',
    'printf "%s\\n" "$1"',
}, helper)

assert(vim.uv.fs_chmod(helper, 448))

local ok, err = xpcall(function()

    inspector.setup({
        readelf = helper,
    })

    vim.cmd("ArtifactInspect " .. path)

    wait_for("Exit: 0")

    choose("symbols")

    assert(report():find(
        "Reading Symbol table...",
        1,
        true
    ))

    choose("sections")

    wait_for("Exit: 0")

    vim.wait(100)

    assert(report():find(
        "Action: Section headers",
        1,
        true
    ))

    vim.cmd("normal q")

end, debug.traceback)

vim.fn.delete(helper)

assert(ok, err)

print((
    "Artifact action tests passed (%d readers, %d actions)"
):format(
    #readers,
    #available
))
