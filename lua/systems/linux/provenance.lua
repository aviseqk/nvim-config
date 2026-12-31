-- This module a basic read-only revision discovery of the build using the information
-- already available from the Git checkout and the kernel build directory for a specific linux build

local M = {}

function M.inspect(d, done)
	local m = d.identity or {}
	local release = m.release or m.uts or ""

	local clean, count = release:gsub("%-dirty$", "")
	local prefix = clean:match("%-g(%x+)$")

	local p = {
		release = release,
		dirty = count > 0,
		prefix = prefix,
	}

	local function finish(message)
		p.result = message
		done(p)
	end

	local function git(args)
		local co = coroutine.running()

		local cmd = {
			"git",
			"--no-optional-locks",
			"-C",
			d.root,
		}

		vim.list_extend(cmd, args)

		local ok = pcall(vim.system, cmd, {
			text = true,
			timeout = 8000,
			env = {
				GIT_NO_LAZY_FETCH = "1",
				GIT_TERMINAL_PROMPT = "0",
			},
		}, vim.schedule_wrap(function(r)
			local resumed, err = coroutine.resume(co, r)

			if not resumed then
				vim.notify(tostring(err), vim.log.levels.ERROR)
			end
		end))

		if not ok then
			return nil
		end

		local r = coroutine.yield()

		if r.code == 0 then
			return vim.trim(r.stdout or "")
		end
	end

	coroutine.wrap(function()
		local root = git({
			"rev-parse", "--show-toplevel",
		})

		if not root
			or vim.uv.fs_realpath(root) ~= vim.uv.fs_realpath(d.root)
		then
			return finish("Unknown: no Git checkout rooted at this source")
		end

		local status = git({
			"status",
			"--porcelain=v2",
			"--branch",
			"--no-ahead-behind",
			"--untracked-files=no",
		})

		if not status then
			return finish("Unknown: Git status failed or timed out")
		end

		p.branch = status:match("# branch%.head ([^\n]+)")
		p.head = status:match("# branch%.oid (%x+)")
		p.modified = status:find("\n[12u] ") ~= nil

		if not p.head then
			return finish("Unknown: no HEAD commit")
		end

		if not d.build then
			return finish("No active build")
		end

		if m.release and m.uts and m.release ~= m.uts then
			return finish("Unknown: kernel.release and UTS_RELEASE disagree")
		end

		if not prefix or #prefix < 7 or #prefix > #p.head then
			return finish("Unknown: no usable Git suffix")
		end

		local oid = git({
			"rev-parse",
			"--disambiguate=" .. prefix,
		})

		if not oid or oid == "" then
			return finish("Unknown: object unavailable locally")
		end

	        if oid:find("\n") then
			return finish("Unknown: ambiguous prefix")
		end

		if git({ "cat-file", "-t", oid }) ~= "commit" then
			return finish("Unknown: cannot verify commit")
		end

		p.commit = oid

		local refs = git({
			"for-each-ref",
			"--contains=" .. oid,
			"--format=%(objectname) %(refname:strip=2)",
			"refs/heads",
		})

		if refs then
			p.tips = {}
			p.contains = {}

			for id, name in refs:gmatch("(%x+) ([^\n]+)") do
				table.insert(id == oid and p.tips or p.contains, name)

			end
		end

		finish(oid == p.head and "Same commit" or "Different commits")
	end)()
end

return M
