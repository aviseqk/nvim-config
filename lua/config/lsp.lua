-- mason/mason-lspconfig/nvim-lspconfig

-- clangd executable selection.
--
-- Supported choices:
--   "system"                 development system's default installation (ArchLinux's in this case)
--   "mason"                  Mason installation
--   "/absolute/path/clangd"  Custom installation
--
-- NVIM_CLANGD overrides the default for this Neovim session.

local choice = vim.env.NVIM_CLANGD or "system"

local clangd = ({
	system = "/usr/bin/clangd",

	mason = vim.fs.joinpath(
		vim.fn.stdpath("data"),
		"mason",
		"bin",
		"clangd"
	),
})[choice] or choice


-- Language servers configured by Neovim
local servers = {
	"clangd",
	"lua_ls",
	"basedpyright",
	"ruff",
	"asm_lsp",
}

-- Capabilities required by nvim-cmp
local capabilities = require("cmp_nvim_lsp").default_capabilities()

-- Server-specific configuration
local server_opts = {
	clangd = {
		cmd = {
			clangd,
			"--log=error",

			"--header-insertion=never",
			"--completion-style=detailed",
			"--function-arg-placeholders=true",
			"--rename-file-limit=0",
			"--background-index",
			"--background-index-priority=normal",
		},
	},

	lua_ls = {
		settings = {
			Lua = {
				runtime = {
					-- Tell the language server which version of Lua you're using
					-- (most likely LuaJIT in the case of Neovim)
					version = "LuaJIT",
				},
				-- Make the server aware of Neovim runtime files
				workspace = {
					checkThirdParty = false,
					library = {
						vim.env.VIMRUNTIME,
						vim.fn.stdpath("data") .. "/lazy/",
						"${3rd}/luv/library"
						-- "${3rd}/busted/library",
					},
					-- or pull in all of 'runtimepath'. NOTE: this is a lot slower
					-- library = vim.api.nvim_get_runtime_file("", true)
				},
			},
		},
	},

	basedpyright = {
		settings = {
			basedpyright = {
				analysis = {
					typeCheckingMode = "basic",
					autoSearchPaths = true,
					useLibraryCodeForTypes = true,
				},
			},
		},
	},

	-- Ruff and asm_lsp use upstream defaults
	--ruff = {filetypes = { "python" },},
	--asm_lsp = {filetypes = { "asm" },},

}

-- Extend the upstream server configurations with our above-defined settings
for _, server_name in ipairs(servers) do
	local opts = vim.tbl_deep_extend("force", {
		capabilities = vim.deepcopy(capabilities),
	}, server_opts[server_name] or {})

	vim.lsp.config(server_name, opts)
end

-- Install build-aware clangd activation before mason-lspconfig enables the configured servers
require("systems.clangd").setup()

-- Mason manages clangd only when explicitly selected.
-- All other configured language servers retain their existing Mason installation and activation behaviour.
local mason_servers = vim.tbl_filter(function(name)
	return name ~= "clangd" or choice == "mason"
end, servers)

require("mason-lspconfig").setup({
	ensure_installed = mason_servers,
	automatic_enable = mason_servers,
})

-- System and custom clangd installations are enabled independently of Mason.
if choice ~= "mason" then
	if clangd:sub(1, 1) == "/"
	    and vim.fn.executable(clangd) == 1
	then
		vim.lsp.enable("clangd")
	else
		vim.notify(
			"clangd disabled. Check NVIM_CLANGD or lua/config/lsp.lua: "
			.. vim.inspect(choice),
			vim.log.levels.ERROR
		)
	end
end

-- Buffer-local LSP mappings
local lsp_attach_group = vim.api.nvim_create_augroup(
	"user_lsp_attach",
	{ clear = true }
)

-- Preferred formatting server for each filetype
local formatters_by_filetype = {
	c = "clangd",
	cpp = "clangd",
	["c.doxygen"] = "clangd",
	["cpp.doxygen"] = "clangd",
	python = "ruff",
	lua = "lua_ls",
}

vim.api.nvim_create_autocmd("LspAttach", {
	group = lsp_attach_group,
	desc = "Configure LSP buffer mappings",

	callback = function(event)
		local bufnr = event.buf
		local client = vim.lsp.get_client_by_id(event.data.client_id)

		if not client then
			return
		end

		local function map_if_supported(method, lhs, rhs, desc)
			if client:supports_method(method, bufnr) then
				vim.keymap.set("n", lhs, rhs, {
					buffer = bufnr,
					silent = true,
					desc = desc,
				})
			end
		end

		-- Goto definition
		map_if_supported(
			"textDocument/definition",
			"<C-]>",
			function()
				vim.lsp.buf.definition()
			end,
			"LSP: Go to definition"
		)

		-- Hover documentation
		map_if_supported(
			"textDocument/hover",
			"K",
			function()
				vim.lsp.buf.hover({ border = "rounded", })
			end,
			"LSP: Hover documentation"
		)

		-- Function signature information
		map_if_supported(
			"textDocument/signatureHelp",
			"<C-k>",
			function()
				vim.lsp.buf.signature_help({ border = "rounded", })
			end,
			"LSP: Signature help"
		)

		-- Register formatting only for the designated formatter
		local formatter_name = formatters_by_filetype[vim.bo[bufnr].filetype]

		if formatter_name == client.name
		    and client:supports_method("textDocument/formatting", bufnr)
		then
			vim.keymap.set("n", "<leader>lf", function()
				vim.lsp.buf.format({
					bufnr = bufnr,
					async = false,

					-- only invoke the designated formatting client
					filter = function(format_client)
						return format_client.id == client.id
					end,
				})
			end, {
				buffer = bufnr,
				desc = "LSP: Format buffer",
			})
		end
	end
})

-- Diagnostics configuration
vim.diagnostic.config({
	float = {
		source = true,
		border = "rounded",
	},

	virtual_text = false,
	underline = false,
	signs = true,
	severity_sort = true,
	update_in_insert = true,
})

-- Track only the diagnostic float created by our mapping
local diagnostic_float = {
	bufnr = nil,
	lnum = nil,
	winid = nil,
}

local function close_diagnostic_float()
	if diagnostic_float.winid
	    and vim.api.nvim_win_is_valid(diagnostic_float.winid)
	then
		pcall(vim.api.nvim_win_close, diagnostic_float.winid, true)
	end

	diagnostic_float = {
		bufnr = nil,
		lnum = nil,
		winid = nil,
	}
end

-- Toggle Diagnostics for the current line
vim.keymap.set("n", "<C-E>", function()
	local bufnr = vim.api.nvim_get_current_buf()
	local lnum = vim.api.nvim_win_get_cursor(0)[1] - 1

	-- if our diagnostic float is already open on this line, close it
	if diagnostic_float.winid
	    and vim.api.nvim_win_is_valid(diagnostic_float.winid)
	    and diagnostic_float.bufnr == bufnr
	    and diagnostic_float.lnum == lnum
	then
		close_diagnostic_float()
		return
	end

	-- Close our previously tracked diagnostic float, if any
	close_diagnostic_float()

	-- Now, Open diagnostic for the current line
	local _, winid = vim.diagnostic.open_float({
		bufnr = bufnr,
		pos = lnum,
		scope = "line",
		focus = false,
		border = "rounded",
		source = true,
	})

	if not winid then
		return
	end

	diagnostic_float = {
		bufnr = bufnr,
		lnum = lnum,
		winid = winid,
	}
end, {
	desc = "Toggle current-line diagnostics",
})


-- Close an open floating window, or show diagnostics when none is open
--vim.keymap.set("n", "<C-E>", function()
--	for _, win in ipairs(vim.api.nvim_list_wins()) do
--		local config = vim.api.nvim_win_get_config(win)
--
--		if config.relative ~= "" then
--			vim.api.nvim_win_close(win, true)
--			return
--		end
--	end
--
--	vim.diagnostic.open_float({})
--end, {
--	desc = "Close floating window or show diagnostics",
--})
