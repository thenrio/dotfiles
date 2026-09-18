local M = {}

local function tmux_output(arguments)
	local result = vim.system(arguments, { text = true }):wait()

	if result.code ~= 0 then
		return nil, vim.trim(result.stderr)
	end

	return vim.trim(result.stdout)
end

local function sibling_pane()
	local current_pane = vim.env.TMUX_PANE

	if not current_pane then
		return nil, "RunTestAtCursor requires Neovim to run inside tmux"
	end

	local window_id, window_error =
		tmux_output({ "tmux", "display-message", "-p", "-t", current_pane, "#{window_id}" })

	if not window_id then
		return nil, window_error
	end

	local panes, panes_error = tmux_output({ "tmux", "list-panes", "-t", window_id, "-F", "#{pane_id}" })

	if not panes then
		return nil, panes_error
	end

	local sibling_panes = vim.tbl_filter(function(pane_id)
		return pane_id ~= current_pane
	end, vim.split(panes, "\n", { trimempty = true }))

	if #sibling_panes ~= 1 then
		return nil, "RunTestAtCursor requires exactly two panes in the current tmux window"
	end

	return sibling_panes[1]
end

local function pane_is_in_copy_mode(pane_id)
	local in_copy_mode, mode_error =
		tmux_output({ "tmux", "display-message", "-p", "-t", pane_id, "#{pane_in_mode}" })

	if not in_copy_mode then
		return nil, mode_error
	end

	return in_copy_mode == "1"
end

local function exit_copy_mode(pane_id)
	local _, exit_error = tmux_output({ "tmux", "send-keys", "-t", pane_id, "-X", "cancel" })

	if exit_error then
		return nil, exit_error
	end

	return true
end

local function relative_to(path, directory)
	local normalized_path = vim.uv.fs_realpath(path) or vim.fs.normalize(path)
	local normalized_directory = vim.uv.fs_realpath(directory) or vim.fs.normalize(directory)
	local directory_prefix = normalized_directory .. "/"

	if not vim.startswith(normalized_path, directory_prefix) then
		return nil
	end

	return normalized_path:sub(#directory_prefix + 1)
end

function M.run()
	local filename = vim.api.nvim_buf_get_name(0)

	if vim.bo.filetype ~= "elixir" or not filename:match("_test%.exs$") then
		vim.notify("RunTestAtCursor only supports Elixir test files", vim.log.levels.WARN)
		return
	end

	local pane_id, pane_error = sibling_pane()

	if not pane_id then
		vim.notify(pane_error, vim.log.levels.ERROR)
		return
	end

	local sibling_in_copy_mode, mode_error = pane_is_in_copy_mode(pane_id)

	if sibling_in_copy_mode == nil then
		vim.notify(mode_error, vim.log.levels.ERROR)
		return
	end

	if sibling_in_copy_mode then
		local exited_copy_mode, exit_error = exit_copy_mode(pane_id)

		if not exited_copy_mode then
			vim.notify(exit_error, vim.log.levels.ERROR)
			return
		end
	end

	local pane_cwd, cwd_error =
		tmux_output({ "tmux", "display-message", "-p", "-t", pane_id, "#{pane_current_path}" })

	if not pane_cwd then
		vim.notify(cwd_error, vim.log.levels.ERROR)
		return
	end

	local relative_filename = relative_to(filename, pane_cwd)

	if not relative_filename then
		vim.notify("The other tmux pane's working directory is not a parent of the test file", vim.log.levels.WARN)
		return
	end

	local line = vim.api.nvim_win_get_cursor(0)[1]
	local command = string.format("mix test %s:%d", relative_filename, line)
	local send_result = vim.system({ "tmux", "send-keys", "-t", pane_id, "-l", command }, { text = true }):wait()

	if send_result.code ~= 0 then
		vim.notify(vim.trim(send_result.stderr), vim.log.levels.ERROR)
		return
	end

	local enter_result = vim.system({ "tmux", "send-keys", "-t", pane_id, "Enter" }, { text = true }):wait()

	if enter_result.code ~= 0 then
		vim.notify(vim.trim(enter_result.stderr), vim.log.levels.ERROR)
	end
end

function M.setup()
	vim.api.nvim_create_user_command("RunTestAtCursor", M.run, {
		desc = "Run the Elixir test at cursor in the other tmux pane",
	})

	vim.keymap.set("n", "<leader>tt", "<cmd>RunTestAtCursor<CR>", {
		desc = "Run [T]est at cursor",
	})
end

return M
