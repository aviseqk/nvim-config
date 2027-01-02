-- to render multiple Linux kernel inspector pages

local M = {}

local api = vim.api

local base = require("systems.inspector")

local ns = api.nvim_create_namespace("LinuxInspector")

-- theme-aware file-availability indicators
local states = {
	file = { "✓",
		"DiagnosticOk", },
	binary = { "◆",
		"Special", },
	missing = { "✗",
		"DiagnosticWarn", },
	unavailable = { "!",
		"DiagnosticError", },
}

-- Frequently inspected build outputs displayed on Home.
local summary = {
	[".config"] = true,
	["include/generated/autoconf.h"] = true,
	["compile_commands.json"] = true,
	["vmlinux"] = true,
	["System.map"] = true,
	["Module.symvers"] = true,
}

function M.draw(buf, d, page, generated, warning, p, config, target)
	local lines = {}
	local marks = {}
	local links = {}

	local first

	-- Append a line and optionally highlight its prefix.
	local function line(text, group, length)
		lines[#lines + 1] = text

		if group then
			marks[#marks + 1] = {
				#lines - 1,
				length or #text,
				group,
			}
		end
	end

	-- Section headings.
	local function heading(title)
		line("")
		line("  " .. title, "Title")
		line("")
	end

	-- Aligned metadata fields.
	local function field(label, value)
		if not value then
			return
		end

		local prefix = ("  %16s: "):format(label)

		line(
			prefix .. value,
			"Identifier",
			#prefix
		)
	end

	-- Long metadata values such as compiler information.
	local function block(label, value)
		if value then
			line("    " .. label, "Identifier")
			line("      " .. value)
		end
	end

	-- Render a navigable filesystem entry.
	local function entry(row)
		local state = row.state == "file"
		    and row.binary
		    and "binary"
		    or row.state

		local icon = states[state] or states.unavailable

		local prefix = "    " .. icon[1]

		line(
			prefix .. "  " .. row.name,
			icon[2],
			#prefix
		)

		links[#lines] = row

		first = first or #lines
	end

	-- Common header.
	line("  Linux Kernel Inspector", "Title")

	field(
		"Profile",
		(d.profile or "-") .. " (" .. d.selection .. ")"
	)

	field("File", d.source)

	-- Home page.
	if page == "H" then
		local m = d.identity or {}

		if d.build then
			heading("BUILD IDENTITY")

			field("Architecture", m.arch or "unknown")
			field("Machine", m.machine)

			field(
				"Kernel release",
				m.release or m.uts or "unknown"
			)

			-- Surface inconsistent generated release metadata.
			if m.uts and m.release and m.uts ~= m.release then
				line(
					"    UTS_RELEASE differs: " .. m.uts,
					"DiagnosticWarn"
				)
			end
		end

		heading("SOURCE AND BUILD")

		field("Source root", d.root)

		field(
			"Build root",
			d.build or "No active build"
		)

		if m.compiler_at_config_time or m.compiler then
			heading("TOOLCHAIN")

			block(
				"Configured compiler",
				m.compiler_at_config_time
			)

			block(
				"Recorded toolchain",
				m.compiler
			)
		end

		if d.build then
			heading("BUILD OUTPUTS")
		end

	elseif page == "C" then
		heading("KERNEL CONFIGURATION")

		line(
			"    D compare configurations    K definition    M build references    (current source)",
			"Comment"
		)

		if not config then
			line("    " .. warning, "DiagnosticWarn")
		else
			field("On disk", config.path)

			local n = config.counts

			line(
				("    %d symbols    y %d    m %d    n %d    other %d")
				:format(
					#config.rows,
					n.y, n.m, n.n, n.value
				)
			)

			line(
				"    Ctrl-f find    Enter/v view    y copy path    r reload",
				"Comment"
			)

			if target and not config.by_name[target] then
				line(
					"    " .. target .. " absent from this .config",
					"DiagnosticWarn"
				)

				links[#lines] = {
					name = target,
					state = "missing",
					path = config.path,
				}

				first = #lines
			end

			line("")

			for _, row in ipairs(config.rows) do
				line(
					("    %5d  %-44s  %s"):format(row.lnum, row.name, row.value)
				)

				links[#lines] = row

				if not first or row.name == target then
					first = #lines
				end
			end
		end

	elseif page == "P" then
		heading("SOURCE CHECKOUT")

		field("Source root", d.root)
		field("Current branch", p.branch or "unknown")
		field("HEAD", p.head)

		if p.modified ~= nil then
			field("Tracked files", p.modified and "modified" or "clean")
		end

		heading("SELECTED BUILD")

		field("Build root", d.build)

		field("Kernel release", p.release ~= "" and p.release or "unknown")

		field("Git suffix", p.prefix)
		field("Resolved commit", p.commit)

		field("Dirty suffix", p.dirty and "present" or "not observed")

		field("Build branch", "not recorded in release")

		heading("REVISION COMPARISON")

		local comparable = p.head ~= nil and p.commit ~= nil
		local same_commit = comparable and p.head == p.commit

		if same_commit then
			line(
				"    ✓ Current HEAD matches the build revision.",
				"DiagnosticOk"
			)
		elseif comparable then
			line(
				"    ! Current HEAD differs from the build revision.",
				"DiagnosticWarn"
			)
		else
			line(
				"    ! " .. p.result,
				"DiagnosticWarn"
			)
		end

		if p.dirty or p.modified then
			line("")
		end

		if p.dirty then
			line(
				"    ! Build release contains a dirty marker.",
				"DiagnosticWarn"
			)
		end

		if p.modified then
			line(
				"    ! Current checkout has modified tracked files.",
				"DiagnosticWarn"
			)
		end

		if same_commit and (p.dirty or p.modified) then
			line("")

			line(
				"    Exact source equivalence cannot be established.",
				"Comment"
			)
		end
		if p.commit then
			heading("LOCAL BRANCHES")

			if p.tips then
				local function branch_group(title, branches)
					line("    " .. title, "Identifier")
					line("")

					if #branches == 0 then
						line("      none", "Comment")
					else
						for _, branch in ipairs(branches) do
							local current = branch == p.branch

							local marker = current and "  (current)" or ""

							line(
								"      " .. branch .. marker,
								current and "Special" or "Normal"
							)
						end
					end

					line("")
				end

				branch_group(
					"Exact matches (branch tip equals build revision commit ID)",
					p.tips
				)

				branch_group(
					"Other matches (build revision exists in branch history)",
					p.contains
				)

				line(
					"    Branch relationships reflect the current repository.",
					"Comment"
				)

				line(
					"    The original build branch remains unknown.",
					"Comment"
				)
			else
				line(
					"    Branch lookup failed or timed out.",
					"DiagnosticWarn"
				)
			end
		end

		line("")

		line(
			"    Snapshot only. Press r after a checkout or rebuild.",
			"Comment"
		)

		-- Generated kernel files
	elseif page == "G" then
		line(
			"    Ctrl-f fuzzy search    / search    r rescan",
			"Comment"
		)

		if warning then
			line(
				"    " .. warning,
				"DiagnosticWarn"
			)
		end

		local group

		for _, row in ipairs(generated or {}) do
			if group ~= row.group then
				group = row.group

				heading(group)
			end

			entry(row)
		end

		-- Help page.
	elseif page == "?" then
		heading("NAVIGATION")

		line("    C Config    y enabled    m module    n explicitly disabled")

		line("    D Compare configurations from the Config page")

		line("    K Find Kconfig definitions from Config")

		line("    M Find Makefile and Kbuild references from Config")

		line("    P source and build revisions")

		line(
			"    H Home    S Source    B Build    G Generated    ? Help"
		)

		line(
			"    Enter/s horizontal view    v vertical view    y copy path"
		)

		line(
			"    Ctrl-f fuzzy search    / search    n/N repeat    r refresh    q close"
		)

		heading("AVAILABILITY")

		line(
			"    ✓ file    ◆ binary    ✗ missing    ! unavailable or unexpected type"
		)

		-- File investigation pages.
	else
		heading(({
			S = "SOURCE FILES",
			B = "BUILD FILES",
		})[page])
	end

	-- Select entries belonging to the current page.
	for _, row in ipairs(d.rows) do
		local build = row.section == "BUILD CANDIDATES"

		local visible =
		    (page == "H" and build and summary[row.name])
		    or (page == "S" and not build)
		    or (page == "B" and build)

		if visible then
			entry(row)
		end
	end

	if not first and (page == "B" or page == "G") then
		line(
			"    No build entries. Check :SystemsProfiles from the source buffer.",
			"Comment"
		)
	end

	-- Remove highlights left by the previously displayed page.
	api.nvim_buf_clear_namespace(buf, ns, 0, -1)

	-- Populate the read-only inspection buffer.
	base.write(buf, lines)

	-- Apply highlights after inserting the buffer contents.
	for _, mark in ipairs(marks) do
		api.nvim_buf_set_extmark(buf, ns, mark[1], 0, {
			end_col = mark[2],
			hl_group = mark[3],
		})
	end

	-- Home begins at the title. File pages begin at their first entry.
	return links, page == "H" and 1 or first or 1
end

return M
