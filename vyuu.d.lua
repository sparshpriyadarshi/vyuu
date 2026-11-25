---@meta

---TODO this needs more...
---@alias Config table

---App handle
---@class ViewLuaApp
---@field cfg Config
---@field inq table
---@field fhandle file*
---@field fpath string
---@field pallette table
---@field appState AppState
---@field inStream uv.uv_tty_t
---@field outStream uv.uv_tty_t
---@field errStream uv.uv_tty_t
---@field timer uv.uv_timer_t
ViewLuaApp = {}

---@alias TermComponentOpts {id:integer,kind:string,name:string,hidden:boolean,topleft:Coord,rspan:integer,cspan:integer,template:string,vars:{[string]:any},color:string}

---@alias TermComponentTypes "base"|"root"|"header"|"main"|"float"|"footer"

---@class TermComponent
---@field id integer
---@field kind TermComponentTypes
---@field name string
---@field hidden boolean
---@field topleft Coord
---@field rspan integer
---@field cspan integer
---@field template string -- todo should be templated perhaps
---@field vars table -- key vals
---@field color string
---@field cfg table?
TermComponent = {}

---@class AppState
---@field mode string
---@field message string
---@field dbg_msg any -- only used for debugging
---@field search_qry string
---@field search_res_list table
---@field search_res_idx integer
---@field bfr table
---@field view_offset integer
---@field fname string
---@field flinecount integer
---@field h_r integer?
---@field f_r integer?
---@field v_r integer?
---@field r integer
---@field c integer -- column width
---@field w integer
---@field h integer
---@field components TermComponent[]
AppState = {}

