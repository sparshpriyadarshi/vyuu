-- --------------
-- IMPORTS
--
local os = require("os")
local math = require("math")
local string = require("string")
---@type uv
local uv = require("luv")

-- -------
-- CONFIGURATION
---@type Config
local DEFAULT_CFG = {
	cli_usage = "error!\n  Usage: vyoo.lua <the-filepath>\n",
	console_width = 80,
	console_height = 40,
	tabwidth = 4,
	term_colors = { -- making sense of these atm not a priority TODO fix
		reset = "\27[0m",
		overall = "\27[47;30m",
		section = "\27[1;44;37m",
		section_alt = "\27[1;45;37m",
	}
}

-- --------------
-- CONSTANTS
--
local TERM_CODES = {
	-- clear all, move to origin, clear the line
	CLEAR = "\27[3J\27[H\27[2J",
	-- CLEAR = "\27[3J",
	-- CURSOR_RC = "\27[4,4H",
	ERASE_INLINE = "\27[K", --from cursor to eol
}

-- for linux this helps:
-- $ showkey --ascii
local KEY_LITERAL = {
	ESC   = "\27",
	UP    = "\27[A",
	DOWN  = "\27[B",
	LEFT  = "\27[D",
	RIGHT = "\27[C",
	PGUP  = "\27[5~",
	PGDN  = "\27[6~",
	BKSP  = "\127",
	TAB   = "\t", -- unused atm
	-- TAB   = "\9",
	ENTR  = "\13"
}
local STDIN = 0
local STDOUT = 1
local STDERR = 2
local UV_TTY_MODE_NORMAL = 0
local UV_TTY_MODE_RAW = 1
local TICK_MS = 100


-- -------
--- UTILS
---

---takes text lines and decorates in a "header format"
---@param line1 string
---@param line2 string
---@return string
local function header(line1, line2)
	assert(line1 ~= nil and line2 ~= nil)
	local l1_formatted = DEFAULT_CFG.term_colors.reset ..
		DEFAULT_CFG.term_colors.section .. line1 .. TERM_CODES.ERASE_INLINE .. DEFAULT_CFG.term_colors.reset .. "\n"
	local l2_formatted = DEFAULT_CFG.term_colors.reset ..
		DEFAULT_CFG.term_colors.section .. line2 .. TERM_CODES.ERASE_INLINE .. DEFAULT_CFG.term_colors.reset .. "\n"

	local header_formatted = l1_formatted .. l2_formatted
	return header_formatted
end

---takes text lines and decorates in a "footer format"
---@param line1 string
---@param line2 string
---@return string
local function footer(line1, line2)
	assert(line1 ~= nil and line2 ~= nil)
	local footer1_formatted = DEFAULT_CFG.term_colors.reset ..
		DEFAULT_CFG.term_colors.section .. line1 .. TERM_CODES.ERASE_INLINE .. DEFAULT_CFG.term_colors.reset .. "\n"
	local footer2_formatted = DEFAULT_CFG.term_colors.reset ..
		DEFAULT_CFG.term_colors.section_alt .. line2 .. TERM_CODES.ERASE_INLINE .. DEFAULT_CFG.term_colors.reset
	local footer_formatted = footer1_formatted .. footer2_formatted
	return footer_formatted
end

---takes a text line and decorates in a "main/content format"
---@param line string
---@return string
local function content(line)
	assert(line ~= nil)
	local line_tabless = string.gsub(line, "\t", string.rep(" ", DEFAULT_CFG.tabwidth))
	local content_formatted = DEFAULT_CFG.term_colors.reset ..
		DEFAULT_CFG.term_colors.overall .. line_tabless .. TERM_CODES.ERASE_INLINE .. DEFAULT_CFG.term_colors.reset ..
		"\n"
	return content_formatted
end

------------------------------
-- APP LOGIC...
--
ARGS = arg
ViewLuaApp = {}


--- returns init app state
---@param args string
---@param cfg Config
---@return ViewLuaApp | nil
function ViewLuaApp:new(args, cfg)
	-- args
	if #args ~= 1 then
		print(cfg.cli_usage)
		return nil
	end
	-- assumption: we get ascii encoded file i.e. 8 byte chars
	-- if not, behaviour is undefined...
	-- lua 5.1 doesn't ship with utf8 utils, this compromise is ok for now

	-- file read
	local in_file_path = args[1]
	local file_handle, err_ioopen = io.open(in_file_path, "r")
	if err_ioopen then
		io.stdout:write("ERROR: file open failure")
		return nil
	end
	assert(file_handle ~= nil)

	local _, err_fh_read = file_handle:read("*a")
	if err_fh_read then
		io.stdout:write("ERROR: file read failure")
	end
	file_handle:close()


	-- state initialization...
	local lines = {}
	local line_count = 0
	for line in io.lines(in_file_path) do -- this autocloses filehandle
		line_count = line_count + 1
		table.insert(lines, line)
	end

	self.inq = {}
	self.cfg = cfg
	self.fhandle = file_handle
	self.fpath = in_file_path
	self.pallette = cfg.term_colors

	self.inStream = uv.new_tty(STDIN, true)
	self.inStream:set_mode(UV_TTY_MODE_RAW)

	self.outStream = uv.new_tty(STDOUT, false)

	self.errStream = uv.new_tty(STDERR, false)
	self.errStream:set_mode(UV_TTY_MODE_NORMAL)

	local cols, rows, err = self.inStream:get_winsize()
	if err then
		io.stdout:write("ERROR: couldn't get winsize\n")
		return nil
	end
	assert(type(cols) == "number" and type(rows) == "number")

	local uv_timer = uv.new_timer()
	assert(uv_timer, "ERROR: uv_timer start failed")
	self.timer = uv_timer

	local header_rows = 2
	local footer_rows = 2
	local view_rows = rows - (header_rows + footer_rows) - 1
	self.appState = {
		dbg_msg = "",
		search_qry = "",
		search_res_list = {},
		search_res_idx = 1,
		mode = "NORMAL",
		message = "",
		bfr = lines,
		view_offset = 1,
		fname = args[1],
		flinecount = line_count,
		h_r = header_rows,
		f_r = footer_rows,
		r = rows,
		v_r = view_rows, -- temp hack
		c = cols,
		h = cfg.console_height,
		w = cfg.console_width,
	}

	return self
end

function ViewLuaApp:clearScreen()
	self.outStream:write(TERM_CODES.CLEAR, nil) -- side fx ?
end

---@deprecated
--- don't use me apart from debugging
function ViewLuaApp:showDbgInfo()
	local dbg_msg = self.appState.dbg_msg
	if dbg_msg ~= nil then
		self.outStream:write(os.time() .. ": " .. dbg_msg, nil)
	end
end

---@return integer
function ViewLuaApp:processInput()
	if #self.inq <= 0 then
		return 0
	end

	if self.appState.mode == "NORMAL" then
		local key_in = table.remove(self.inq, 1)
		if key_in == "j" or key_in == KEY_LITERAL.DOWN then
			self.appState = self.scrollView(self.appState, 1, 1)
		elseif key_in == KEY_LITERAL.PGDN then
			self.appState = self.scrollPage(self.appState, -1, 1)
		elseif key_in == "k" or key_in == KEY_LITERAL.UP then
			self.appState = self.scrollView(self.appState, 1, -1)
		elseif key_in == KEY_LITERAL.PGUP then
			self.appState = self.scrollPage(self.appState, -1, -1)
		elseif key_in == "/" then
			self.appState = self.switchToSearchMode(self.appState)
		elseif key_in == KEY_LITERAL.ESC then
			self.appState = self.switchToNormalMode(self.appState)
		elseif key_in == "q" then

			--sanity resetting ...
			self.outStream:set_mode(UV_TTY_MODE_NORMAL)
			self.inStream:set_mode(UV_TTY_MODE_NORMAL)
			self.errStream:set_mode(UV_TTY_MODE_NORMAL)

			self.outStream:close()
			self.inStream:close()
			self.errStream:close()
			self.timer:stop()
			return 0
		else
			self.errStream:write("WARNING: recieved unmapped key = " .. key_in, nil)
		end
		self.inq = {}
		self:renderFrame()
		return 0
	end

	if self.appState.mode == "SEARCH" then
		local key_in = table.remove(self.inq, 1)
		if key_in == KEY_LITERAL.ESC then
			self.appState = self.switchToNormalMode(self.appState)
		elseif key_in == KEY_LITERAL.BKSP then
			self.appState = self.popSearchKey(self.appState)
		elseif key_in == KEY_LITERAL.ENTR then
			self.appState = self.switchToFoundMode(self.appState)
		else
			self.appState = self.pushSearchKey(self.appState, key_in)
		end
		self.inq = {}
		self:renderFrame()
		return 0
	end

	if self.appState.mode == "FOUND" then
		local key_in = table.remove(self.inq, 1)
		if key_in == "n" or key_in == KEY_LITERAL.ENTR then
			self.appState = self.gotoNextMatch(self.appState)
		elseif key_in == "p" or key_in == KEY_LITERAL.BKSP then
			self.appState = self.gotoPrevMatch(self.appState)
		elseif key_in == "j" or key_in == KEY_LITERAL.DOWN then
			self.appState = self.scrollView(self.appState, 1, 1)
		elseif key_in == KEY_LITERAL.PGDN then
			self.appState = self.scrollPage(self.appState, -1, 1)
		elseif key_in == "k" or key_in == KEY_LITERAL.UP then
			self.appState = self.scrollView(self.appState, 1, -1)
		elseif key_in == KEY_LITERAL.PGUP then
			self.appState = self.scrollPage(self.appState, -1, -1)
		elseif key_in == KEY_LITERAL.ESC then
			self.appState = self.switchToNormalMode(self.appState)
		end
		self.inq = {}
		self:renderFrame()
		return 0
	end
	self.errStream:write("WARNING: invalid vyuu state encountered! \n")
	return -1
end

function ViewLuaApp:renderFrame()
	self:clearScreen()
	self:showHeader()
	self:showLines()
	self:showFooter()
end

function ViewLuaApp:update()
	self:processInput()
end

function ViewLuaApp:beginLooping()
	local f = function() self.update(self) end
	local success, error, error_name = self.timer:start(TICK_MS, TICK_MS, f)
	if not success and error and error_name then
		return false, "ERROR: uv_timer start failed" .. error .. error_name
	end

	self.inStream:read_start(function(err, chunk)
		if err then
			self.outStream:write("error at inStream")
		elseif chunk then
			table.insert(self.inq, chunk)
		else
			self.errStream:write("handle disconnect error")
		end
	end)

	local run_status = uv.run("default") -- this spins off everything apparently
	return run_status, nil
end

function ViewLuaApp:showHeader()
	local l1 = "VYUU | File: " .. self.appState.fname
	local l2 = string.rep("-", self.appState.c)
	local to_render = header(l1, l2)
	self.outStream:write(to_render, nil)
end

function ViewLuaApp:showLines()
	--  -1 for 1based, -2 to offset by header footer rows...
	for line_num = self.appState.view_offset, self.appState.view_offset + self.appState.v_r - 1 do
		local line_val = "~"
		if (line_num <= #self.appState.bfr) then
			line_val = self.appState.bfr[line_num]
		end
		self.outStream:write(content(line_val))
	end
end

function ViewLuaApp:showFooter()
	local mode = self.appState.mode
	local message = self.appState.message
	local lu = self.appState.view_offset
	local lb = lu + self.appState.v_r - 1
	local lc = self.appState.flinecount
	local p = (lb / lc) * 100.00
	local top_bot_frame_str = "..."
	if lu <= 1 then
		top_bot_frame_str = "TOP"
	elseif lb >= self.appState.flinecount then
		-- edge case adjustment/recalc
		lb = self.appState.flinecount
		p = (lb / lc) * 100.00
		top_bot_frame_str = "BOT"
	end
	local footer1_string = string.format("lines %d..%d/%d |%3d%% %s | mode: %s | %s",
		lu, lb, lc, p, top_bot_frame_str, mode, message)
	local footer2_string = "[Navigate up,dn | pgup,pgdn] [Search /] [Quit q,esc] ?: " .. self.appState.search_qry
	local to_render = footer(footer1_string, footer2_string)
	self.outStream:write(to_render, nil)
end

---@param app_state AppState
---@param line_count integer
---@param direction integer +1 or -1
function ViewLuaApp.scrollPage(app_state, line_count, direction)
	assert(direction == 1 or direction == -1)
	line_count = app_state.v_r - 1
	if direction > 0 then
		return ViewLuaApp.scrollViewDown(app_state, line_count)
	else
		return ViewLuaApp.scrollViewUp(app_state, line_count)
	end
end

---@param app_state AppState
---@param line_count integer
---@param direction integer +1 or -1
function ViewLuaApp.scrollView(app_state, line_count, direction)
	assert(direction == 1 or direction == -1)
	if direction > 0 then
		return ViewLuaApp.scrollViewDown(app_state, line_count)
	else
		return ViewLuaApp.scrollViewUp(app_state, line_count)
	end
end

---@param app_state AppState
---@param line_count integer
---@return AppState
function ViewLuaApp.scrollViewDown(app_state, line_count)
	local over_scroll_buffer = 0
	local view_row_count = app_state.v_r - over_scroll_buffer
	-- if file is shorter than view
	if app_state.flinecount < view_row_count then
		return app_state
	end
	-- if file remaining is shorter than view
	if app_state.flinecount - app_state.view_offset < view_row_count then
		return app_state
	end

	app_state.view_offset = app_state.view_offset + line_count
	return app_state
end

---@param app_state AppState
---@param line_count integer
---@return AppState
function ViewLuaApp.scrollViewUp(app_state, line_count)
	-- already at top
	if app_state.view_offset <= 1 then
		return app_state
	end
	app_state.view_offset = app_state.view_offset - line_count
	app_state.view_offset = math.max(app_state.view_offset, 1) -- clip off top as needed
	return app_state
end

---@param app_state AppState
---@param line_num integer
---@return AppState
function ViewLuaApp.scrollToLine(app_state, line_num)
	app_state.view_offset = line_num
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.switchToSearchMode(app_state)
	app_state.mode = "SEARCH"
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.switchToNormalMode(app_state)
	app_state.mode = "NORMAL"
	app_state.search_qry = ""
	app_state.search_res_list = {}
	app_state.search_res_idx = 1
	app_state.message = ""
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.switchToFoundMode(app_state)
	for i, l in ipairs(app_state.bfr) do
		local line_matches = string.gmatch(l, app_state.search_qry)
		for m in line_matches do
			local match_string = string.format("(%s:%s:%d),", l, m, i)
			table.insert(app_state.search_res_list, i)
			app_state.dbg_msg = app_state.dbg_msg .. match_string
		end
	end
	local count = #app_state.search_res_list
	if count >= 1 then
		app_state.mode = "FOUND"
		app_state.message = string.format("%d matches...[Next n|enter][Prev p|bksp] or [Close-search esc]", count)
		-- goto the 1st match
		app_state.view_offset = app_state.search_res_list[app_state.search_res_idx]
	else
		app_state = ViewLuaApp.switchToNormalMode(app_state)
	end

	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.gotoNextMatch(app_state)
	assert(app_state.mode == "FOUND")
	local count = #app_state.search_res_list
	if count >= 1 then
		app_state.message = string.format("%d matches...[Next n|enter][Prev p|bksp] or [Close-search esc]", count)
		app_state.search_res_idx = (app_state.search_res_idx + 1) % (count + 1)
		if app_state.search_res_idx == 0 then
			app_state.search_res_idx = app_state.search_res_idx + 1
		end
		app_state.view_offset = app_state.search_res_list[app_state.search_res_idx]
	else
		app_state = ViewLuaApp.switchToNormalMode(app_state)
	end
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.gotoPrevMatch(app_state)
	assert(app_state.mode == "FOUND")
	local count = #app_state.search_res_list
	if count >= 1 then
		app_state.message = string.format("%d matches...[Next n|enter][Prev p|bksp] or [Close-search esc]", count)
		app_state.search_res_idx = (app_state.search_res_idx - 1) % (count + 1) -- TODO fix
		if app_state.search_res_idx == 0 then
			app_state.search_res_idx = count
		end
		app_state.view_offset = app_state.search_res_list[app_state.search_res_idx]
	else
		app_state = ViewLuaApp.switchToNormalMode(app_state)
	end
	return app_state
end

---@param app_state AppState
---@param key_in string
---@return AppState
function ViewLuaApp.pushSearchKey(app_state, key_in)
	assert(key_in ~= nil)
	app_state.search_qry = app_state.search_qry .. key_in
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.popSearchKey(app_state)
	local len = string.len(app_state.search_qry)
	assert(len > -1)
	if len == 0 then
		return app_state
	end
	app_state.search_qry = string.sub(app_state.search_qry, 1, len - 1)
	return app_state
end

---@param app_state AppState
---@return AppState
function ViewLuaApp.showSearchMatches(app_state)
	return app_state
end

---@param r integer
---@param c integer
function ViewLuaApp.printAtRC(self, r, c)
	assert(self, "app should be initialized first")
	self.outStream:write(string.format("print at %d%d", r, c), nil)
end


---
--- BOOTSTRAPPING IT ALL...
---
function RunApp(args)
	local app = ViewLuaApp:new(args, DEFAULT_CFG)
	if app == nil then
		io.stderr:write("Couldn't initialize vyuu\nexiting...\n")
		return nil
	end
	return app:beginLooping()
end
Status, Errors = pcall(RunApp, ARGS) -- lesgo
if Errors then
	io.stderr:write(string.format("Error occured! \n"))
else
	io.stdout:write("\n..bye\n")
end
