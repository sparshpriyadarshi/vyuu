---@meta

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
---@field h_r integer|nil
---@field f_r integer|nil
---@field v_r integer|nil
---@field r integer
---@field c integer
---@field w integer
---@field h integer
AppState = {}

