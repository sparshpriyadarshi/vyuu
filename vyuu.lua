-- --------------
-- IMPORTS
--
local os = require("os")
local math = require("math")
local string = require("string")
local inspect = require("inspect")
---@type uv
local uv = require("luv")

ARGS = arg -- ofc


-- -------
-- CONFIGURATION
CLI_USAGE = "Usage: vyoo.lua <the-filepath>"
HELP = [[Usage: vyoo.lua <the-filepath>

----------------------------------------------------
vyuu: experimental terminal file "view"-er or pager.
----------------------------------------------------

- scroll using UP | DOWN or PAGEUP | PAGEDOWN

- / to perform text search
-- In search mode press n | p for goto next | prev match
-- ESCAPE out to leave the search mode. (return to Normal mode)

- ESCAPE or q to quit (in normal mode)

- ? to view this help-overlay

-----------------------------------------------------
                ...Press ESCAPE to close this overlay

---
   Handmade in Lua.
]]
CONSOLE_WIDTH = 80
CONSOLE_HEIGHT = 40
TABWIDTH = 4
TERM_COLORS = { -- making sense of these atm not a priority TODO fix
	RESET = "\27[0m",
	OVERALL = "\27[47;30m",
	SECTION = "\27[1;44;37m",
	SECTION_ALT = "\27[1;45;37m",
	OVERLAY = "\27[43;30m" -- 1 for bright
}

-- --------------
-- CONSTANTS
--
local TERM_CODES = {
	-- clear all, move to origin, clear the line
	CLEAR = "\27[3J\27[H\27[2J",
	-- CLEAR = "\27[3J",
	CURSOR_R_C = "\27[%d;%dH",
	CURSOR_ORIGIN = "\27[1;1H",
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

---@class Coord
---@field r integer
---@field c integer
Coord = { r = 1, c = 1 }
Coord.__index = Coord

local function resolveNewArgs(defaultCls, a1, a2, a3)
	local cls = defaultCls
	local arg1, arg2 = a1, a2
	if type(a1) == "table" and rawget(a1, "__index") == a1 then
		cls = a1
		arg1, arg2 = a2, a3
	end
	local o
	if type(arg1) == "number" and type(arg2) == "number" then
		o = { r = arg1, c = arg2 }
	elseif type(arg1) == "table" then
		if getmetatable(arg1) ~= nil then
			o = { r = arg1.r, c = arg1.c }
		else
			o = arg1
			if o.r == nil and o.c == nil and type(o[1]) == "number" and type(o[2]) == "number" then
				o = { r = o[1], c = o[2] }
			end
		end
	elseif arg1 == nil then
		o = {}
	else
		error("Invalid arguments to new(): expected table or (r, c)")
	end
	if o.r == nil then o.r = cls.r or 1 end
	if o.c == nil then o.c = cls.c or 1 end
	assert(type(o.r) == "number" and type(o.c) == "number", "Coord requires numeric r and c")
	setmetatable(o, cls)
	cls.__index = cls
	return o
end

---Creates a new Coord (supports both `Coord:new(...)` and `Coord.new(...)`).
---@return Coord
function Coord.new(...)
	return resolveNewArgs(Coord, ...)
end

---Returns a copy of this Coord (or subclass instance) with the same metatable.
---@return Coord
function Coord:clone()
	assert(self ~= nil and self.r ~= nil and self.c ~= nil)
	local cls = getmetatable(self) or Coord
	return cls:new({ r = self.r, c = self.c })
end

---Updates row and column in place.
---@param r integer
---@param c integer
---@return Coord
function Coord:set(r, c)
	assert(type(r) == "number" and type(c) == "number", "Coord:set requires numeric r and c")
	self.r = r
	self.c = c
	return self
end

---@return string
function Coord:tostring()
	return string.format("coord(%d,%d)", self.r, self.c)
end

Coord.__tostring = Coord.tostring
Coord.__eq = function(a, b)
	return type(a) == "table" and type(b) == "table" and a.r == b.r and a.c == b.c
end

---@class Curs : Coord
---@field r integer
---@field c integer
Curs = Coord:new({ r = 1, c = 1 })
Curs.__index = Curs

---Creates a new Curs extending Coord (supports both `Curs:new(...)` and `Curs.new(...)`).
---@return Curs
function Curs.new(...)
	return resolveNewArgs(Curs, ...)
end

---Creates a Curs positioned at the given Coord (supports `Curs.fromCoord(coord)` and `Curs:fromCoord(coord)`).
---@param coord Coord
---@return Curs
function Curs:fromCoord(coord)
	local target = coord
	local cls = self
	if coord == nil then
		target = self
		cls = Curs
	end
	assert(target ~= nil and target.r ~= nil and target.c ~= nil, "Curs.fromCoord requires a valid Coord")
	return cls:new({ r = target.r, c = target.c })
end

---@return string
function Curs:tostring()
	return string.format("curs(%d,%d)", self.r, self.c)
end

Curs.__tostring = Curs.tostring
Curs.__eq = Coord.__eq

---@return string
function Curs:cmd()
	return string.format(TERM_CODES.CURSOR_R_C, self.r, self.c)
end

---@param n integer?
---@return Curs
function Curs:down(n)
	self.r = self.r + (n or 1)
	return self
end

---@param n integer?
---@return Curs
function Curs:up(n)
	self.r = self.r - (n or 1)
	return self
end

---@param n integer?
---@return Curs
function Curs:left(n)
	self.c = self.c - (n or 1)
	return self
end

---@param n integer?
---@return Curs
function Curs:right(n)
	self.c = self.c + (n or 1)
	return self
end

---

-- -------
--- UTILS
---

local function sanitizeTabs(s, tabwidth)
	return string.gsub(s, "\t", string.rep(" ", tabwidth)) -- sub the tabs
end

local function splitByNewlines(s)
	if s == "" then
		return function() return nil end
	end
	if string.sub(s, -1) ~= "\n" then
		s = s .. "\n"
	end
	return string.gmatch(s, "(.-)\r?\n")
end


---takes text lines and decorates in a "header format"
---@param line1 string
---@param line2 string
---@return string
local function header(line1, line2)
	assert(line1 ~= nil and line2 ~= nil)
	local l1_formatted =TERM_COLORS.RESET ..
	TERM_COLORS.SECTION .. line1 .. TERM_CODES.ERASE_INLINE ..TERM_COLORS.RESET .. "\n"
	local l2_formatted =TERM_COLORS.RESET ..
		TERM_COLORS.SECTION .. line2 .. TERM_CODES.ERASE_INLINE ..TERM_COLORS.RESET.. "\n"

	local header_formatted = l1_formatted .. l2_formatted
	return header_formatted
end

---takes text lines and decorates in a "footer format"
---@param line1 string
---@param line2 string
---@return string
local function footer(line1, line2)
	assert(line1 ~= nil and line2 ~= nil)
	local footer1_formatted = TERM_COLORS.RESET ..
		TERM_COLORS.SECTION .. line1 .. TERM_CODES.ERASE_INLINE .. TERM_COLORS.RESET .. "\n"
	local footer2_formatted = TERM_COLORS.RESET ..
		TERM_COLORS.SECTION_ALT .. line2 .. TERM_CODES.ERASE_INLINE .. TERM_COLORS.RESET
	local footer_formatted = footer1_formatted .. footer2_formatted
	return footer_formatted
end

---takes a text line and decorates in a "main/content format"
---@param line string
---@return string
local function content(line)
	assert(line ~= nil)
	local line_tabless = string.gsub(line, "\t", string.rep(" ", TABWIDTH))
	local content_formatted = TERM_COLORS.RESET ..
		TERM_COLORS.OVERALL .. line_tabless .. TERM_CODES.ERASE_INLINE .. TERM_COLORS.RESET ..
		"\n"
	return content_formatted
end


---

------------------------------
-- APP LOGIC...
--
TermComponent = {}
function TermComponent:new(o)
	o = o or {} -- create if not provided......
	setmetatable(o, self)
	self.__index = self
	self.id = os.time() -- this is temp, todo
	self.kind = "base"
	self.name = "unnamed"
	self.hidden = false
	self.topleft = Coord.new({r = 1,c = 1})
	self.rspan = 40
	self.cspan = 40
	self.template = "templ="..self.id
	self.vars = {}
	self.color = TERM_COLORS.OVERALL
	return o
end

function TermComponent:setName(name)
	self.name = name
end

function TermComponent:setHidden(hidden)
	self.hidden = hidden
end

function TermComponent:setTopleft(coord)
	self.topleft = coord
end

function TermComponent:setRspan(rspan)
	self.rspan = rspan
end

function TermComponent:setCspan(cspan)
	self.cspan = cspan
end

function TermComponent:setColor(color)
	self.color = color
end

function TermComponent:setTemplate(template)
	self.template = template
end
function TermComponent:setKind(kind)
	self.kind = kind
end
function TermComponent:getVar(k)
	return self.vars[k]
end
function TermComponent:setVar(k, v)
	self.vars[k] = v
end
function TermComponent:getVars()
	return self.vars
end
function TermComponent:setVars(dict)
	for k,v in ipairs(dict) do
		self.vars[k] = v
	end
end


--- Terminal sequences as a string
---@return string
function TermComponent:render()
	local tabwidth = 4
	local root_coord = self.topleft
	local coord = Coord.clone(root_coord)
	local row_span = self.rspan
	local col_span = self.cspan -- not used atm
	local cursor = Curs.fromCoord(coord)
	local setcolor = self.color
	local resetcolor = TERM_COLORS.RESET
	local eraseinline = TERM_CODES.ERASE_INLINE

	local minus_tabs = sanitizeTabs(self.template, tabwidth)
	local lines = splitByNewlines(minus_tabs)
	local to_write = ""
	--pass1 bg
	for _ = 1, row_span do
		to_write = to_write..(Curs.cmd(cursor)..setcolor..string.rep(" ",col_span))
		Curs.down(cursor)
	end
	--pass2 fg
	cursor = Curs.fromCoord(coord) --reseting it
	local r = 1
	for line in lines do
		if r > row_span then
			break
		end
		if #line > col_span then
			line = string.sub(line, 1, col_span)
		end
		to_write = to_write .. (Curs.cmd(cursor) .. setcolor .. line)
		Curs.down(cursor)
		r = r + 1
	end
	to_write = to_write..resetcolor
	return to_write
end


-- i think this implies a singleton ?
ViewLuaApp = {}
--- returns init app state
---@param args string
---@return ViewLuaApp | nil
function ViewLuaApp:new(args)
	-- args
	if #args ~= 1 then
		print(CLI_USAGE)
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
	-- self.cfg = cfg
	self.fhandle = file_handle
	self.fpath = in_file_path
	self.pallette = TERM_COLORS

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
		h = CONSOLE_HEIGHT,
		w = CONSOLE_WIDTH,
		components = {} -- todo, this likely doesn't belong in state,
	}

	return self
end

function ViewLuaApp:clearScreen()
	self.outStream:write(TERM_CODES.CLEAR, nil) -- side fx ?
end

---@return integer
function ViewLuaApp:processInput()
	if #self.inq <= 0 then
		return 0
	end

	if self.appState.mode == "NORMAL" then
		local key_in = table.remove(self.inq, 1)
		if key_in == "?" then
			self.toggleOverlays(self)
		elseif key_in == "j" or key_in == KEY_LITERAL.DOWN then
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
			self.toggleOverlays(self)
			self.appState = self.switchToNormalMode(self.appState)
		elseif key_in == "q" then

			--sanity resetting ...
			-- self.outStream:write(TERM_CODES.CLEAR)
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
	for _,comp in pairs(self.appState.components) do
		if comp.hidden == false and comp.kind ~= "overlay" then
			self.outStream:write(comp:render(), nil)
		end
	end
	-- self:showHeader()
	self:showLines()
	self:showFooter()
	for _,comp in pairs(self.appState.components) do
		if comp.hidden == false and comp.kind == "overlay" then
			self.outStream:write(comp:render(), nil)
		end
	end
end

function ViewLuaApp:update()
	self:processInput()
end

function ViewLuaApp:beginLooping()
	-- setup comps
	local headerComponent = TermComponent:new({
		kind = "header",
		color = TERM_COLORS.SECTION,
		topleft = Coord.new({r = 1, c = 1}),
		rspan = self.appState.h_r,
		cspan = self.appState.c,
		hidden = false,
		template = string.format("NVYUU | File: %s\n%s", self.appState.fname, string.rep("_", self.appState.c))
	})

	-- headerComponent:setKind("header")
	-- headerComponent:setColor(TERM_COLORS.SECTION)
	-- headerComponent:setTopleft(Coord.new({1, 1}))
	-- headerComponent:setRspan(self.appState.h_r)
	-- headerComponent:setCspan(self.appState.c)
	-- headerComponent:setHidden(false)
	-- headerComponent:setTemplate(string.format("NVYUU | File: %s\n%s", self.appState.fname,
	-- 	string.rep("_", self.appState.c)))

	local help_tabless = sanitizeTabs(HELP, TABWIDTH)
	local help_rows = 0
	local help_cols = 0
	for line in splitByNewlines(help_tabless) do
		help_rows = help_rows + 1
		if #line > help_cols then
			help_cols = #line
		end
	end
	local avail_rows = math.max(1, self.appState.r - self.appState.h_r)
	local overlay_rspan = math.min(help_rows, avail_rows)
	local overlay_cspan = math.min(help_cols + 2, self.appState.c)
	local view_avail_rows = math.max(overlay_rspan, self.appState.v_r)
	local overlay_r = self.appState.h_r + 1 + math.max(0, math.floor((view_avail_rows - overlay_rspan) / 2))
	local overlay_c = math.max(1, math.floor((self.appState.c - overlay_cspan) / 2) + 1)

	local helpComponent = TermComponent:new()
	helpComponent:setKind("overlay")
	helpComponent:setColor(TERM_COLORS.OVERLAY)
	helpComponent:setTopleft(Coord.new({r = overlay_r, c = overlay_c}))
	helpComponent:setRspan(overlay_rspan)
	helpComponent:setCspan(overlay_cspan)
	helpComponent:setHidden(true)
	helpComponent:setTemplate(HELP)
	table.insert(self.appState.components, headerComponent)
	table.insert(self.appState.components, helpComponent)
	-- print(inspect.inspect(self.appState.components))
	-- _ = io.read()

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

	self:renderFrame()
	local run_status = uv.run("default") -- this spins off everything apparently
	return run_status, nil
end

function ViewLuaApp:showHeader()
	local l1 = "VYUU | File: " .. self.appState.fname
	local l2 = string.rep("_", self.appState.c)
	local to_render = header(l1, l2)
	self.outStream:write(to_render, nil)
end

function ViewLuaApp:showLines()
	self.outStream:write(Curs.new(self.appState.h_r + 1, 1):cmd(), nil)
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
	self.outStream:write(Curs.new(self.appState.h_r + self.appState.v_r + 1, 1):cmd(), nil)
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
	local footer2_string = "[Navigate up,dn | pgup,pgdn] [Search /] [Quit q,esc] [Help ?] : " .. self.appState.search_qry
	local to_render = footer(footer1_string, footer2_string)
	self.outStream:write(to_render, nil)
end


function ViewLuaApp.toggleOverlays(self)
	for _,comp in pairs(self.appState.components) do
		if comp.kind == "overlay" then
			comp.hidden = not comp.hidden
		end
	end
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


---
--- BOOTSTRAPPING IT ALL...
---
function RunApp(args)
	local app = ViewLuaApp:new(args)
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





