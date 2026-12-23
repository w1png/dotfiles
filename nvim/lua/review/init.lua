local api = vim.api
local M = {}

-- One editable Markdown buffer per review. Keep it listed so the notes
-- remain accessible via :ls even after the CodeDiff tab closes.
local function review_buffer(create)
	local buf = vim.t.review_buffer
	if buf and api.nvim_buf_is_loaded(buf) then
		return buf
	end
	if not create then
		vim.notify("No review comments in this tab", vim.log.levels.INFO)
		return
	end

	buf = api.nvim_create_buf(true, false)
	vim.t.review_buffer = buf
	vim.bo[buf].bufhidden = "hide"
	vim.bo[buf].filetype = "markdown"
	vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = buf, desc = "Close review" })
	api.nvim_buf_set_lines(buf, 0, -1, false, { "# Code review" })
	return buf
end

local function append(location, comment)
	local buf = review_buffer(true)
	local lines = { "", ("## `%s` (%s)"):format(location.label, location.side), "" }
	-- Quote the source literally, including lines containing Markdown fences.
	local fence = "```"
	for _, line in ipairs(location.source) do
		while line:find(fence, 1, true) do
			fence = fence .. "`"
		end
	end
	table.insert(lines, fence)
	vim.list_extend(lines, location.source)
	vim.list_extend(lines, { fence, "" })
	vim.list_extend(lines, comment)
	api.nvim_buf_set_lines(buf, -1, -1, false, lines)
end

local function location()
	local session = require("codediff.ui.lifecycle").get_session(api.nvim_get_current_tabpage())
	local buf = api.nvim_get_current_buf()
	if not session or (buf ~= session.original_bufnr and buf ~= session.modified_bufnr) then
		return
	end
	local side = buf == session.original_bufnr and "original" or "modified"
	local path = session[side].relative
	if path == "" then
		return
	end
	local first = api.nvim_win_get_cursor(0)[1]
	local last = first
	if vim.fn.mode() ~= "n" then
		local anchor = vim.fn.line("v")
		first, last = math.min(first, anchor), math.max(first, anchor)
		vim.cmd("normal! " .. vim.keycode("<Esc>"))
	end
	local range = first == last and tostring(first) or first .. "-" .. last
	return {
		label = path .. ":" .. range,
		side = side,
		source = api.nvim_buf_get_lines(buf, first - 1, last, false),
	}
end

local function compose()
	local loc = location()
	if not loc then
		return vim.notify("Place the cursor on a CodeDiff file line", vim.log.levels.WARN)
	end

	local buf = api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	local win = api.nvim_open_win(buf, true, {
		relative = "editor",
		width = math.min(80, vim.o.columns - 4),
		height = math.min(8, vim.o.lines - 4),
		row = math.max(0, math.floor(vim.o.lines / 2) - 5),
		col = math.max(0, math.floor(vim.o.columns / 2) - 41),
		border = "rounded",
		title = (" %s (%s) "):format(loc.label, loc.side),
		footer = " Enter Save   Shift-Enter / Ctrl-J New line   Esc Cancel ",
	})
	vim.wo[win].wrap = true
	local function close()
		vim.cmd.stopinsert()
		api.nvim_win_close(win, true)
	end
	vim.keymap.set("n", "q", close, { buffer = buf })
	vim.keymap.set("i", "<Esc>", close, { buffer = buf })
	for _, key in ipairs({ "<S-CR>", "<C-j>" }) do
		vim.keymap.set("i", key, "<CR>", { buffer = buf, desc = "New comment line" })
	end
	vim.keymap.set({ "n", "i" }, "<CR>", function()
		local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
		if not table.concat(lines):find("%S") then
			return vim.notify("Enter a comment first", vim.log.levels.WARN)
		end
		append(loc, lines)
		close()
	end, { buffer = buf })
	vim.cmd.startinsert()
end

local function toggle_review()
	local buf = review_buffer()
	if not buf then
		return
	end
	local win = vim.t.review_window
	if win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
		api.nvim_win_close(win, false)
		return
	end

	local width = math.min(100, math.floor(vim.o.columns * 0.85))
	local height = math.floor(vim.o.lines * 0.8)
	vim.t.review_window = api.nvim_open_win(buf, true, {
		relative = "editor",
		width = width,
		height = height,
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2) - 1,
		border = "rounded",
		title = " Code review ",
		footer = " q / <leader>gv Close ",
	})
	vim.wo.wrap = true
end

function M.setup()
	vim.keymap.set({ "n", "x" }, "<leader>gc", compose, { desc = "Comment on CodeDiff lines" })
	vim.keymap.set("n", "<leader>gv", toggle_review, { desc = "Toggle Markdown review" })
end

return M
