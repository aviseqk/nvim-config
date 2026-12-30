-- nvim --clean --headless -l tests/artifact_ui.lua

vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local inspector = require("systems.artifacts")
local readers = require("systems.artifacts.tools").readers({})

assert(#readers > 0)

local function key(lhs)
	api.nvim_feedkeys(
		vim.keycode(lhs),
		"mx",
		false
	)
end

local function report()
	return table.concat(
		api.nvim_buf_get_lines(0, 0, -1, false),
		"\n"
	)
end

local function ready()
	assert(vim.wait(5000, function()
		return report():find("Exit: 0", 1, true)
	end, 10))
end

local function open()
	vim.cmd("ArtifactInspect /usr/bin/ls")

	ready()

	assert(vim.bo.filetype == "artifactinspect")
	assert(#api.nvim_tabpage_list_wins(0) == 2)

	return api.nvim_get_current_tabpage()
end

-- Create a source workspace with unsaved changes.
api.nvim_buf_set_lines(0, 0, -1, false, {
	"unsaved source",
	"second line",
})

api.nvim_win_set_cursor(0, { 2, 3 })

vim.cmd("vnew")

local original_tab = api.nvim_get_current_tabpage()
local original_win = api.nvim_get_current_win()
local original_layout = vim.fn.winlayout()

local original = {}

for _, win in ipairs(
	api.nvim_tabpage_list_wins(original_tab)
) do
	original[win] = {
		buf = api.nvim_win_get_buf(win),
		cursor = api.nvim_win_get_cursor(win),
		width = api.nvim_win_get_width(win),
		height = api.nvim_win_get_height(win),
	}
end

inspector.setup({
	readelf = readers[1],
})

-- Open the first independent inspector.
local first = open()

assert(first ~= original_tab)

local report_buf = api.nvim_get_current_buf()

-- Select section headers.
key("a")

assert(vim.bo.filetype == "artifactnav")

local row

for nr, line in ipairs(
	api.nvim_buf_get_lines(0, 0, -1, false)
) do
	if line:match("^%s*>?%s*(.-)%s*$") == "Section headers" then
		row = nr
		break
	end
end

assert(row, "Section headers action not found")

api.nvim_win_set_cursor(0, { row, 0 })

key("<CR>")

ready()

assert(api.nvim_get_current_buf() == report_buf)

assert(
	report():find("Action: Section headers", 1, true)
)

-- Cancel reader selection.
key("t")

assert(vim.bo.filetype == "artifactpicker")

key("<Esc>")

assert(api.nvim_get_current_buf() == report_buf)

-- Change the reader.
key("t")

assert(vim.bo.filetype == "artifactpicker")

local selected = math.min(2, #readers)

api.nvim_win_set_cursor(0, { selected, 0 })

key("<CR>")

ready()

assert(
	report():find(
		"Reader: " .. readers[selected],
		1,
		true
	)
)

assert(
	report():find("Action: Section headers", 1, true)
)

-- Open another independent inspector.
local second = open()

key("q")

assert(not api.nvim_tabpage_is_valid(second))
assert(api.nvim_tabpage_is_valid(first))

-- Manually closing an inspector panel must
-- also clean up the corresponding inspector.
api.nvim_set_current_tabpage(first)

vim.cmd("close")

assert(vim.wait(1000, function()
	return not api.nvim_tabpage_is_valid(first)
end, 10))

-- Verify that the original editing workspace is intact.
assert(api.nvim_get_current_tabpage() == original_tab)
assert(api.nvim_get_current_win() == original_win)

assert(
	vim.deep_equal(vim.fn.winlayout(), original_layout)
)

for win, saved in pairs(original) do
	assert(api.nvim_win_get_buf(win) == saved.buf)

	assert(
		vim.deep_equal(
			api.nvim_win_get_cursor(win),
			saved.cursor
		)
	)

	assert(api.nvim_win_get_width(win) == saved.width)
	assert(api.nvim_win_get_height(win) == saved.height)
end

assert(vim.v.errmsg == "", vim.v.errmsg)

print("Artifact UI tests passed")
