local now, add, later = Config.now, Config.pack_add, Config.later
local now_if_args = _G.Config.now_if_args
local valid_log_levels = {}

for _, level in pairs(vim.log.levels) do
	valid_log_levels[level] = true
end

Config.new_autocmd("PackChanged", nil, function(ev)
	local name = ev.data.spec.name
	local kind = ev.data.kind

	if name == "nvim-treesitter" and (kind == "install" or kind == "update") then
		if not ev.data.active then
			vim.cmd.packadd("nvim-treesitter")
		end
		vim.cmd("TSUpdate")
	end

	if name == "gitlab.nvim" and (kind == "install" or kind == "update") then
		if not ev.data.active then
			vim.cmd.packadd("gitlab.nvim")
		end
		require("gitlab.server").build(true)
	end
end, "Run vim.pack post-change hooks")

now_if_args(function()
	add({
		src = "nvim-treesitter/nvim-treesitter",
		-- Use `main` branch since `master` branch is frozen, yet still default
		version = "main",
	})
	add({
		src = "nvim-treesitter/nvim-treesitter-textobjects",
		-- Same logic as for 'nvim-treesitter'
		version = "main",
	})

	local languages = {
		"lua",
		"vimdoc",
		"markdown",
		"python",
		"bash",
		"c",
		"diff",
		"html",
		"luadoc",
		"markdown",
		"markdown_inline",
		"python",
		"query",
		"vim",
		"vimdoc",
		"zig",
	}
	local isnt_installed = function(lang)
		return #vim.api.nvim_get_runtime_file("parser/" .. lang .. ".*", false) == 0
	end
	local to_install = vim.tbl_filter(isnt_installed, languages)
	if #to_install > 0 then
		require("nvim-treesitter").install(to_install)
	end

	-- Enable tree-sitter after opening a file for a target language
	local filetypes = {}
	for _, lang in ipairs(languages) do
		for _, ft in ipairs(vim.treesitter.language.get_filetypes(lang)) do
			table.insert(filetypes, ft)
		end
	end
	local ts_start = function(ev)
		vim.treesitter.start(ev.buf)
	end
	_G.Config.new_autocmd("FileType", filetypes, ts_start, "Start tree-sitter")
end)

now_if_args(function()
	add("neovim/nvim-lspconfig")

	-- Use `:h vim.lsp.enable()` to automatically enable language server based on
	-- the rules provided by 'nvim-lspconfig'.
	-- Use `:h vim.lsp.config()` or 'ftplugin/lsp/' directory to configure servers.
	-- Uncomment and tweak the following `vim.lsp.enable()` call to enable servers.
	vim.lsp.config("ty", {
		settings = {
			ty = {
				disableLanguageServices = true,
			},
		},
	})

	vim.lsp.config("ruff", {
		on_attach = function(client)
			client.server_capabilities.hoverProvider = false
		end,

		init_options = {
			settings = {
				args = {
					"--ignore",
					"F821",
					"--ignore",
					"E402",
					"--ignore",
					"E722",
					"--ignore",
					"E712",
				},
			},
		},
	})

	vim.lsp.config("pyright", {
		settings = {
			python = {
				pyright = {
					disableOrganizeImports = true,
				},
				analysis = {
					-- Ignore all files for analysis to exclusively use Ruff for linting
					ignore = { "*" },
				},
			},
		},
	})

	vim.lsp.config("zls", {
		cmd = { "zls" },
		filetypes = { "zig", "zir" },
		single_file_support = true,
		enable_build_on_save = true,
	})

	-- Configure jsonls with custom capabilities
	local capabilities = vim.lsp.protocol.make_client_capabilities()
	capabilities.textDocument.completion.completionItem.snippetSupport = true

	vim.lsp.config("jsonls", {
		capabilities = capabilities,
		init_options = {
			provideFormatter = false,
		},
	})

	-- Lazy load LSPs per filetype - only loads when you open a file of that type
	local lsp_enabled = {} -- Track which LSPs have been enabled

	local function enable_lsp_once(lsp_name)
		if not lsp_enabled[lsp_name] then
			vim.lsp.enable(lsp_name)
			lsp_enabled[lsp_name] = true
		end
	end

	-- Lua files
	vim.api.nvim_create_autocmd("FileType", {
		pattern = "lua",
		callback = function()
			enable_lsp_once("luals")
		end,
	})

	-- Python files
	vim.api.nvim_create_autocmd("FileType", {
		pattern = "python",
		callback = function()
			enable_lsp_once("pyright")
			enable_lsp_once("ruff")
			enable_lsp_once("ty")
		end,
	})

	-- Zig files
	vim.api.nvim_create_autocmd("FileType", {
		pattern = { "zig", "zir" },
		callback = function()
			enable_lsp_once("zls")
		end,
	})

	-- JSON files
	vim.api.nvim_create_autocmd("FileType", {
		pattern = "json",
		callback = function()
			enable_lsp_once("jsonls")
		end,
	})

	vim.api.nvim_create_autocmd("LspAttach", {
		group = vim.api.nvim_create_augroup("kickstart-lsp-attach", { clear = true }),
		callback = function(event)
			-- NOTE: Remember that Lua is a real programming language, and as such it is possible
			-- to define small helper and utility functions so you don't have to repeat yourself.
			--
			-- In this case, we create a function that lets us more easily define mappings specific
			-- for LSP related items. It sets the mode, buffer and description for us each time.
			local map = function(keys, func, desc, mode)
				mode = mode or "n"
				vim.keymap.set(mode, keys, func, { buffer = event.buf, desc = "LSP: " .. desc })
			end

			-- Jump to the definition of the word under your cursor.
			--  This is where a variable was first declared, or where a function is defined, etc.
			--  To jump back, press <C-t>.
			-- map("gd", "<Cmd>lua vim.lsp.buf.definition()<CR>", "[G]oto [D]efinition")

			-- -- Find references for the word under your cursor.
			-- map("gr", "<Cmd>lua vim.lsp.buf.references()<CR>", "[G]oto [R]eferences")
			-- map("grr", "<Cmd>lua vim.lsp.buf.references()<CR>", "[G]oto [R]eferences")
			-- map("gD", vim.lsp.buf.declaration, "[G]oto [D]eclaration")

			-- This function resolves a difference between neovim nightly (version 0.11) and stable (version 0.10)
			---@param client vim.lsp.Client
			---@param method vim.lsp.protocol.Method
			---@param bufnr? integer some lsp support methods only in specific files
			---@return boolean
			local function client_supports_method(client, method, bufnr)
				-- if vim.fn.has("nvim-0.12") == 1 then
				return client:supports_method(method, bufnr)
				-- else
				-- 	return client.supports_method(method, { bufnr = bufnr })
				-- end
			end

			-- The following two autocommands are used to highlight references of the
			-- word under your cursor when your cursor rests there for a little while.
			--    See `:help CursorHold` for information about when this is executed
			--
			-- When you move your cursor, the highlights will be cleared (the second autocommand).
			local client = vim.lsp.get_client_by_id(event.data.client_id)
			if
				client
				and client_supports_method(client, vim.lsp.protocol.Methods.textDocument_documentHighlight, event.buf)
			then
				local highlight_augroup = vim.api.nvim_create_augroup("kickstart-lsp-highlight", { clear = false })
				vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
					buffer = event.buf,
					group = highlight_augroup,
					callback = vim.lsp.buf.document_highlight,
				})

				vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
					buffer = event.buf,
					group = highlight_augroup,
					callback = vim.lsp.buf.clear_references,
				})

				vim.api.nvim_create_autocmd("LspDetach", {
					group = vim.api.nvim_create_augroup("kickstart-lsp-detach", { clear = true }),
					callback = function(event2)
						vim.lsp.buf.clear_references()
						vim.api.nvim_clear_autocmds({ group = "kickstart-lsp-highlight", buffer = event2.buf })
					end,
				})
			end
			require("mini.clue").ensure_buf_triggers()
		end,
	})
end)

later(function()
	add("stevearc/conform.nvim")

	-- See also:
	-- - `:h Conform`
	-- - `:h conform-options`
	-- - `:h conform-formatters`
	require("conform").setup({
		-- Map of filetype to formatters
		-- Make sure that necessary CLI tool is available
		formatters_by_ft = {
			lua = { "stylua" },
			python = { "ruff", "ruff_fix", "ruff_organize_imports", "ruff_format" },
			json = { "jq" },
		},
		notify_on_error = false,
		format_on_save = function(bufnr)
			-- Disable "format_on_save lsp_fallback" for languages that don't
			-- have a well standardized coding style. You can add additional
			-- languages here or re-enable it for the disabled ones.
			local disable_filetypes = { c = true, cpp = true }
			if disable_filetypes[vim.bo[bufnr].filetype] then
				return nil
			else
				return {
					timeout_ms = 5000,
					lsp_format = "fallback",
				}
			end
		end,
	})
	local conform = require("conform")

	conform.formatters.jq = {
		args = { "." }, -- equivalent to `jq .`
	}
end)

later(function()
	add("rafamadriz/friendly-snippets")
end)

later(function()
	add("mason-org/mason.nvim")
	require("mason").setup()
end)

later(function()
	add("mason-org/mason-registry")
	add("williamboman/mason-lspconfig.nvim")
	add("WhoIsSethDaniel/mason-tool-installer.nvim")
	add("stevearc/oil.nvim")
	vim.keymap.set("n", "<leader>st", "<CMD>Oil<CR>", { desc = "Open file explorer" })
	require("oil").setup({
		view_options = {
			show_hidden = true,
		},
		keymaps = {
			["<C-h>"] = false,
		},
	})

	add("AlexandrosAlexiou/kotlin.nvim")

	local ensure_installed = vim.tbl_keys({})
	vim.list_extend(ensure_installed, {
		"stylua", -- Used to format Lua code
		"ruff",
		"pyright",
	})
	require("mason-tool-installer").setup({ ensure_installed = ensure_installed })

	require("mason-lspconfig").setup({
		ensure_installed = {}, -- explicitly set to an empty table (Kickstart populates installs via mason-tool-installer)
		automatic_installation = false,
		handlers = {
			function(server_name)
				vim.lsp.config(server_name, {
					capabilities = vim.deepcopy(capabilities),
				})
			end,
		},
	})
	-- kotlin-lsp with the KMP-patched Gradle importer, built by kotlin-lsp-kmp's scripts/install.sh
	-- kotlin.nvim prefers Mason's kotlin-lsp over this, so keep that uninstalled.
	vim.env.KOTLIN_LSP_DIR = vim.fn.expand("~/.local/share/kotlin-lsp-kmp/263.6379.0")
	-- kotlin-lsp ignores shutdown and keeps its index lock, so force-stop servers after 5s.
	-- Set on "*" because kotlin.nvim replaces the kotlin_lsp config when it starts.
	vim.lsp.config("*", { exit_timeout = 5000 })
	require("kotlin").setup({
		root_markers = {
			"gradlew",
			".git",
			"mvnw",
			"settings.gradle",
		},
		jvm_args = {
			"-Xmx24g",
		},
	})

	-- Copies the newest index of another worktree of the same project into this one.
	-- The server names its index dir itself, so this only works after a first start.
	vim.api.nvim_create_user_command("KotlinSeedCache", function()
		local client = vim.lsp.get_clients({ name = "kotlin_lsp", bufnr = 0 })[1]
		if not client then
			return vim.notify("No kotlin_lsp client for this buffer", vim.log.levels.WARN)
		end
		local own = require("kotlin").workspace_dir_for_root(client.root_dir)
		local dst = vim.fn.glob(own .. "/workspaces/*/index/kotlin-server", false, true)[1]
		if not dst then
			return vim.notify("Server has not created its index yet", vim.log.levels.WARN)
		end
		local prefix = own:gsub("%-%x+$", "")
		local src, newest = nil, 0
		for _, dir in ipairs(vim.fn.glob(prefix .. "-*/workspaces/*/index/kotlin-server", false, true)) do
			local stat = vim.uv.fs_stat(dir .. "/rocks")
			if not vim.startswith(dir, own) and stat and stat.mtime.sec > newest then
				src, newest = dir, stat.mtime.sec
			end
		end
		if not src then
			return vim.notify("No other worktree index to copy from", vim.log.levels.WARN)
		end
		client:stop()
		if not vim.wait(10000, function() return client:is_stopped() end) then
			client:stop(true)
			vim.wait(5000, function() return client:is_stopped() end)
		end
		vim.fn.delete(dst, "rf")
		-- -c makes an APFS clone, so the copy is instant and shares disk blocks.
		local res = vim.system({ "cp", "-cR", src, dst }):wait()
		if res.code ~= 0 then
			return vim.notify("Copy failed: " .. res.stderr, vim.log.levels.ERROR)
		end
		vim.notify("Seeded Kotlin index from " .. src)
		vim.cmd.edit()
	end, { desc = "Seed Kotlin LSP index from another worktree" })
end)

later(function()
	add("nvim-lua/plenary.nvim")
	add({
		src = "theprimeagen/harpoon",
		version = "harpoon2",
	})
	local harpoon = require("harpoon")

	-- REQUIRED
	harpoon:setup()
	-- REQUIRED

	vim.keymap.set("n", "<leader>a", function()
		harpoon:list():add()
	end, { desc = "+Harpoon add" })
	vim.keymap.set("n", "<C-e>", function()
		harpoon.ui:toggle_quick_menu(harpoon:list())
	end)

	vim.keymap.set("n", "<C-t>", function()
		harpoon:list():select(1)
	end)
	vim.keymap.set("n", "<C-y>", function()
		harpoon:list():select(2)
	end)
	vim.keymap.set("n", "<C-n>", function()
		harpoon:list():select(3)
	end)
	vim.keymap.set("n", "<C-s>", function()
		harpoon:list():select(4)
	end)
end)

later(function()
	add("nvim-neotest/neotest")
	add("nvim-neotest/nvim-nio")
	add("nvim-lua/plenary.nvim")
	add("antoinemadec/FixCursorHold.nvim")
	add("nvim-treesitter/nvim-treesitter")
	add("nvim-neotest/neotest-python")

	local project_root = function(path)
		return vim.fs.root(path, {
			"pyproject.toml",
			"pytest.ini",
			"tox.ini",
			"setup.cfg",
			"setup.py",
			".git",
		})
	end

	local python_cmd = function()
		local root = project_root(vim.fn.expand("%:p")) or vim.fn.getcwd()
		local candidates = {
			root .. "/.venv/bin/python",
			root .. "/venv/bin/python",
		}

		for _, candidate in ipairs(candidates) do
			if vim.fn.executable(candidate) == 1 then
				return candidate
			end
		end

		return "python3"
	end

	require("neotest").setup({
		log_level = "WARN",
		adapters = {
			require("neotest-python")({
				python = python_cmd,
				pytest_discover_instances = true,
				is_test_file = function(file_path)
					local name = vim.fs.basename(file_path)
					return name:match("^test_.*%.py$") ~= nil or name:match(".*_test%.py$") ~= nil
				end,
			}),
		},
	})

	local lib = require("neotest.lib")

	lib.notify = function(msg, level)
		-- Drop totally silent notifications
		if level == vim.log.levels.OFF then
			return
		end

		-- Normalize weird inputs or unsupported numeric levels
		if type(level) ~= "number" then
			level = vim.log.levels.INFO
		end
		if not valid_log_levels[level] then
			level = vim.log.levels.INFO
		end

		-- Forward to normal vim.notify (MiniNotify will pick this up)
		return vim.notify(msg, level, { title = "neotest" })
	end
end)

later(function()
	add("mfussenegger/nvim-dap")
	add("nvim-neotest/nvim-nio")
	add("theHamsta/nvim-dap-virtual-text")
	add("mfussenegger/nvim-dap-python")
	add("jay-babu/mason-nvim-dap.nvim")
	add("rcarriga/nvim-dap-ui")

	-- Keys
	vim.keymap.set("n", "<leader>dc", function()
		require("dap").continue()
	end, { desc = "Start/Continue Debugger" })
	vim.keymap.set("n", "<leader>db", function()
		require("dap").toggle_breakpoint()
	end, { desc = "Add Breakpoint" })
	vim.keymap.set("n", "<leader>dt", function()
		require("dap").terminate()
	end, { desc = "Terminate Debugger" })
	vim.keymap.set("n", "<leader>dl", function()
		require("dap").clear_breakpoints()
	end, { desc = "Clear breakpoints" })

	-- Config
	local dap = require("dap")
	local dapui = require("dapui")

	require("mason-nvim-dap").setup({
		automatic_setup = true,
		automatic_installation = true,
		handlers = {},
		ensure_installed = {
			"debugpy",
		},
	})

	dap.listeners.after.event_initialized["dapui_config"] = dapui.open
	dap.listeners.before.event_terminated["dapui_config"] = dapui.close
	dap.listeners.before.event_exited["dapui_config"] = dapui.close

	require("dapui").setup()
	require("dap-python").setup("uv")
end)
later(function()
	add("nvim-neotest/nvim-nio")
	add("rcarriga/nvim-dap-ui")
	vim.keymap.set("n", "<leader>du", function()
		require("dapui").toggle()
	end, { desc = "Toggle DAP UI" })
end)

later(function()
	add("emrearmagan/atlas.nvim")
	require("atlas").setup({
		ui = { picker = "snacks" },
		providers = {
			-- Token comes from GITLAB_TOKEN in ~/.zshrc (needs `api` scope).
			gitlab = { base_url = "https://gitlab.com", token = vim.env.GITLAB_TOKEN },
		},
		pulls = {
			git_transport = "ssh",
			diff = {
				lsp = {
					enabled = true,
					-- One fixed worktree path per repo, so the Kotlin LSP cache is reused across reviews.
					-- Kept inside Atlas's cache dir so Atlas can delete leftovers when `git worktree remove` fails.
					dir = function(ctx)
						return vim.fs.dirname(ctx.default) .. "/review"
					end,
				},
			},
			repo_config = {
				paths = {
					["voize-gmbh/voize-core"] = "~/work/voize/voize-core",
					["voize-gmbh/machine-learning/voize-pyverse"] = "~/work/voize/voize-pyverse",
					["voize-gmbh/voize-websites/voize-web"] = "~/work/voize/voize-web",
				},
			},
		},
	})
end)

later(function()
	add("github/copilot.vim")
	vim.api.nvim_set_keymap("i", "<C-l>", 'copilot#Accept("<CR>")', { silent = true, expr = true })
end)

now(function()
	add("folke/snacks.nvim")
	require("snacks").setup({
		bigfile = { enabled = true },
		picker = { enabled = true },
		lazygit = { enabled = true },
		lazy = { enabled = false },
		dashboard = {
			enabled = true,
			sections = {
				{ section = "header" },
				{ section = "keys", gap = 1, padding = 1 },
				-- DISABLED: Testing if these cause 5s hang on SSH
				-- { section = "recent_files", gap = 1, padding = 1 },
				-- { section = "projects", gap = 1, padding = 1 },
			},
		},
	})

	-- Define keys after setup
	vim.keymap.set("n", "<leader>sf", function()
		Snacks.picker.smart()
	end, { desc = "Smart Find Files" })
	vim.keymap.set("n", "<leader>sb", function()
		Snacks.picker.buffers()
	end, { desc = "Buffers" })
	vim.keymap.set("n", "<leader>sg", function()
		Snacks.picker.grep()
	end, { desc = "Grep" })
	vim.keymap.set("n", "<leader>sc", function()
		Snacks.picker.command_history()
	end, { desc = "Command History" })
	vim.keymap.set("n", "<leader>gg", function()
		Snacks.lazygit()
	end, { desc = "Lazygit" })
	-- find
	vim.keymap.set("n", "<leader>fb", function()
		Snacks.picker.buffers()
	end, { desc = "Buffers" })
	vim.keymap.set("n", "<leader>fc", function()
		Snacks.picker.files({ cwd = vim.fn.stdpath("config") })
	end, { desc = "Find Config File" })
	vim.keymap.set("n", "<leader>ff", function()
		Snacks.picker.files()
	end, { desc = "Find Files" })
	vim.keymap.set("n", "<leader>fg", function()
		Snacks.picker.git_files()
	end, { desc = "Find Git Files" })
	vim.keymap.set("n", "<leader>fp", function()
		Snacks.picker.projects()
	end, { desc = "Projects" })
	vim.keymap.set("n", "<leader>fr", function()
		Snacks.picker.recent()
	end, { desc = "Recent" })
	-- git
	vim.keymap.set("n", "<leader>gb", function()
		Snacks.picker.git_branches()
	end, { desc = "Git Branches" })
	vim.keymap.set("n", "<leader>gl", function()
		Snacks.picker.git_log()
	end, { desc = "Git Log" })
	vim.keymap.set("n", "<leader>gL", function()
		Snacks.picker.git_log_line()
	end, { desc = "Git Log Line" })
	vim.keymap.set("n", "<leader>gs", function()
		Snacks.picker.git_status()
	end, { desc = "Git Status" })
	vim.keymap.set("n", "<leader>gS", function()
		Snacks.picker.git_stash()
	end, { desc = "Git Stash" })
	vim.keymap.set("n", "<leader>gd", function()
		Snacks.picker.git_diff()
	end, { desc = "Git Diff (Hunks)" })
	vim.keymap.set("n", "<leader>gf", function()
		Snacks.picker.git_log_file()
	end, { desc = "Git Log File" })
	-- gh
	vim.keymap.set("n", "<leader>gi", function()
		Snacks.picker.gh_issue()
	end, { desc = "GitHub Issues (open)" })
	vim.keymap.set("n", "<leader>gI", function()
		Snacks.picker.gh_issue({ state = "all" })
	end, { desc = "GitHub Issues (all)" })
	vim.keymap.set("n", "<leader>gp", function()
		Snacks.picker.gh_pr()
	end, { desc = "GitHub Pull Requests (open)" })
	vim.keymap.set("n", "<leader>gP", function()
		Snacks.picker.gh_pr({ state = "all" })
	end, { desc = "GitHub Pull Requests (all)" })
	-- Grep
	vim.keymap.set("n", "<leader>sb", function()
		Snacks.picker.lines()
	end, { desc = "Buffer Lines" })
	vim.keymap.set("n", "<leader>sB", function()
		Snacks.picker.grep_buffers()
	end, { desc = "Grep Open Buffers" })
	vim.keymap.set("n", "<leader>sg", function()
		Snacks.picker.grep()
	end, { desc = "Grep" })
	vim.keymap.set({ "n", "x" }, "<leader>sw", function()
		Snacks.picker.grep_word()
	end, { desc = "Visual selection or word" })
	-- search
	vim.keymap.set("n", '<leader>s"', function()
		Snacks.picker.registers()
	end, { desc = "Registers" })
	vim.keymap.set("n", "<leader>s/", function()
		Snacks.picker.search_history()
	end, { desc = "Search History" })
	vim.keymap.set("n", "<leader>sa", function()
		Snacks.picker.autocmds()
	end, { desc = "Autocmds" })
	vim.keymap.set("n", "<leader>sb", function()
		Snacks.picker.lines()
	end, { desc = "Buffer Lines" })
	vim.keymap.set("n", "<leader>sc", function()
		Snacks.picker.command_history()
	end, { desc = "Command History" })
	vim.keymap.set("n", "<leader>sC", function()
		Snacks.picker.commands()
	end, { desc = "Commands" })
	vim.keymap.set("n", "<leader>sd", function()
		Snacks.picker.diagnostics()
	end, { desc = "Diagnostics" })
	vim.keymap.set("n", "<leader>sD", function()
		Snacks.picker.diagnostics_buffer()
	end, { desc = "Buffer Diagnostics" })
	vim.keymap.set("n", "<leader>sh", function()
		Snacks.picker.help()
	end, { desc = "Help Pages" })
	vim.keymap.set("n", "<leader>sH", function()
		Snacks.picker.highlights()
	end, { desc = "Highlights" })
	vim.keymap.set("n", "<leader>si", function()
		Snacks.picker.icons()
	end, { desc = "Icons" })
	vim.keymap.set("n", "<leader>sj", function()
		Snacks.picker.jumps()
	end, { desc = "Jumps" })
	vim.keymap.set("n", "<leader>sk", function()
		Snacks.picker.keymaps()
	end, { desc = "Keymaps" })
	vim.keymap.set("n", "<leader>sl", function()
		Snacks.picker.loclist()
	end, { desc = "Location List" })
	vim.keymap.set("n", "<leader>sm", function()
		Snacks.picker.marks()
	end, { desc = "Marks" })
	vim.keymap.set("n", "<leader>sM", function()
		Snacks.picker.man()
	end, { desc = "Man Pages" })
	-- vim.keymap.set("n", "<leader>sp", function()
	--   Snacks.picker.lazy()
	-- end, { desc = "Search for Plugin Spec" })
	vim.keymap.set("n", "<leader>sq", function()
		Snacks.picker.qflist()
	end, { desc = "Quickfix List" })
	vim.keymap.set("n", "<leader>sR", function()
		Snacks.picker.resume()
	end, { desc = "Resume" })
	vim.keymap.set("n", "<leader>su", function()
		Snacks.picker.undo()
	end, { desc = "Undo History" })
	vim.keymap.set("n", "<leader>uC", function()
		Snacks.picker.colorschemes()
	end, { desc = "Colorschemes" })
	-- LSP
	vim.keymap.set("n", "gd", function()
		Snacks.picker.lsp_definitions()
	end, { desc = "Goto Definition" })
	vim.keymap.set("n", "gD", function()
		Snacks.picker.lsp_declarations()
	end, { desc = "Goto Declaration" })
	vim.keymap.set("n", "gr", function()
		Snacks.picker.lsp_references()
	end, { desc = "References", nowait = true })
	vim.keymap.set("n", "gI", function()
		Snacks.picker.lsp_implementations()
	end, { desc = "Goto Implementation" })
	vim.keymap.set("n", "gy", function()
		Snacks.picker.lsp_type_definitions()
	end, { desc = "Goto T[y]pe Definition" })
	vim.keymap.set("n", "gai", function()
		Snacks.picker.lsp_incoming_calls()
	end, { desc = "C[a]lls Incoming" })
	vim.keymap.set("n", "gao", function()
		Snacks.picker.lsp_outgoing_calls()
	end, { desc = "C[a]lls Outgoing" })
	vim.keymap.set("n", "<leader>ss", function()
		Snacks.picker.lsp_symbols()
	end, { desc = "LSP Symbols" })
	vim.keymap.set("n", "<leader>sS", function()
		Snacks.picker.lsp_workspace_symbols()
	end, { desc = "LSP Workspace Symbols" })

	vim.cmd([[au FileType snacks_picker_input lua vim.b.minicompletion_disable = true]])
end)

later(function()
	add("kevinhwang91/promise-async")
	add("kevinhwang91/nvim-ufo")

	vim.o.foldcolumn = "1"
	vim.o.foldlevel = 99
	vim.o.foldlevelstart = 99
	vim.o.foldenable = true

	-- Using ufo provider need remap `zR` and `zM`. If Neovim is 0.6.1, remap yourself
	vim.keymap.set("n", "zR", require("ufo").openAllFolds)
	vim.keymap.set("n", "zM", require("ufo").closeAllFolds)

	-- treesitter as a main provider instead
	-- ufo uses the same query files for folding (queries/<lang>/folds.scm)
	-- performance and stability are better than `foldmethod=nvim_treesitter#foldexpr()`
	require("ufo").setup({
		provider_selector = function(bufnr, filetype, buftype)
			return { "treesitter", "indent" }
		end,
	})
	--
end)

later(function()
	add("mrjones2014/smart-splits.nvim")
	vim.keymap.set("n", "<C-h>", require("smart-splits").move_cursor_left, { desc = "Move cursor left" })
	vim.keymap.set("n", "<C-j>", require("smart-splits").move_cursor_down, { desc = "Move cursor down" })
	vim.keymap.set("n", "<C-k>", require("smart-splits").move_cursor_up, { desc = "Move cursor up" })
	vim.keymap.set("n", "<C-l>", require("smart-splits").move_cursor_right, { desc = "Move cursor right" })
	vim.keymap.set(
		"n",
		"<C-\\>",
		require("smart-splits").move_cursor_previous,
		{ desc = "Move cursor to previous window" }
	)
	-- swapping buffers between windows
	vim.keymap.set("n", "<leader><leader>h", require("smart-splits").swap_buf_left, { desc = "Swap buffer left" })
	vim.keymap.set("n", "<leader><leader>j", require("smart-splits").swap_buf_down, { desc = "Swap buffer down" })
	vim.keymap.set("n", "<leader><leader>k", require("smart-splits").swap_buf_up, { desc = "Swap buffer up" })
	vim.keymap.set("n", "<leader><leader>l", require("smart-splits").swap_buf_right, { desc = "Swap buffer right" })
end)

later(function()
	add({
		src = "MunifTanjim/nui.nvim",
	})
	add({
		src = "nvim-lua/plenary.nvim",
	})
	add({
		src = "sindrets/diffview.nvim",
	})
	add({
		src = "stevearc/dressing.nvim",
	})
	add({
		src = "harrisoncramer/gitlab.nvim",
	})

	require("gitlab").setup()
end)

later(function()
	add({
		src = "MunifTanjim/nui.nvim",
	})
	add({
		src = "esmuellert/codediff.nvim",
	})

	require("codediff").setup()
	vim.keymap.set("n", "<leader>gv", ":CodeDiff<CR>", { desc = "Open DiffView" })
end)

later(function()
	add("Maxteabag/sqlit.nvim")

	vim.keymap.set("n", "<leader>D", function()
		require("sqlit").open()
	end, { desc = "DB" })
end)

later(function()
	add("hrsh7th/nvim-cmp")
	-- add("ThePrimeagen/99")
	add({
		src = "https://github.com/Soyuz0/99",
		version = "add-python-support",
	})

	local _99 = require("99")
	local cwd = vim.uv.cwd()
	local basename = vim.fs.basename(cwd)

	_99.setup({
		logger = {
			level = _99.DEBUG,
			path = "/tmp/" .. basename .. ".99.debug",
			print_on_error = true,
		},
		-- model = "github-copilot/claude-sonnet-4",
		-- model = "openai/gpt-5.2-codex",
		model = "anthropic/claude-sonnet-4-5",
		completion = {
			-- cursor_rules = "<custom path to cursor rules>"
			custom_rules = { "~/.config/99_rules/" },
			source = "cmp",
		},
		md_files = { "~/.config/AGENT.md" },
	})

	vim.keymap.set("n", "<leader>cf", function()
		_99.fill_in_function()
	end, { desc = "Fill in function" })
	vim.keymap.set("v", "<leader>cf", function()
		_99.visual_prompt()
	end, { desc = "Visual fill in function" })
	vim.keymap.set("v", "<leader>cs", function()
		_99.stop_all_requests()
	end, { desc = "Stop fill in function" })
	vim.keymap.set("n", "<leader>cs", function()
		_99.stop_all_requests()
	end, { desc = "Stop fill in function" })
end)

now(function()
	-- Install only those that you need
	add("nvim-mini/mini.cmdline")
	require("mini.cmdline").setup()
	add("rose-pine/neovim")
	add("rebelot/kanagawa.nvim")
	add("Mofiqul/dracula.nvim")
	require("vim._core.ui2").enable()

	-- Enable only one
	vim.cmd("color rose-pine-main")
end)
