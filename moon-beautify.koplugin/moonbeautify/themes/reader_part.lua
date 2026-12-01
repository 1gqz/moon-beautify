--- 阅读排版部件：纸色和页边距。
--- 纸色是 KOReader 的 cre_background_color（全局，整数 0xRRGGBB）。
--- 主题里仍写 "#RRGGBB"；写进设置和交给引擎之前必须转成整数，字符串会让开书在 setBackgroundColor 里直接崩。
--- 边距是排版文档的 h_page_margins / t_page_margin / b_page_margin / sync_t_b_page_margins。
--- 开着书时以这本书的 configurable 为准，否则用 G_reader_settings 里的 copt_* 默认值。
--- 应用时写入全局默认；当前这本书同时改 configurable、重排，并写入它的 doc_settings。
--- 其它已经读过的书仍用各自 sidecar 里的边距，不跟着主题改。
local copy = require("moonbeautify.themes.parts").copy

local M = {}

local function settings()
    if type(G_reader_settings) ~= "table" then return nil end
    return G_reader_settings
end

local function liveReader()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    if not ok or type(ReaderUI) ~= "table" then return nil end
    local ui = ReaderUI.instance
    if type(ui) ~= "table" or ui.tearing_down then return nil end
    return ui
end

local function marginPair(v)
    if type(v) ~= "table" then return nil end
    local left, right = tonumber(v[1]), tonumber(v[2])
    if left == nil or right == nil then return nil end
    return { left, right }
end

local function marginNum(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber(v) end
    return nil
end

--- 0/1，和 configurable 里的开关一致。没写就是 nil。
local function syncValue(v)
    if v == true then return 1 end
    if v == false then return 0 end
    if type(v) ~= "number" and type(v) ~= "string" then return nil end
    local n = tonumber(v)
    if n == nil then return nil end
    return n ~= 0 and 1 or 0
end

--- 主题用 "#RRGGBB"。引擎和 cre_background_color 只收 0xRRGGBB 整数。
local function colorNumber(v)
    if type(v) == "number" then
        if v < 0 then return nil end
        return math.floor(v) % 0x1000000
    end
    if type(v) ~= "string" then return nil end
    local hex = v:match("^#(%x%x%x%x%x%x)$") or v:match("^0x(%x%x%x%x%x%x)$")
    if not hex then
        local short = v:match("^#(%x%x%x)$")
        if short then
            hex = short:sub(1, 1):rep(2) .. short:sub(2, 2):rep(2) .. short:sub(3, 3):rep(2)
        end
    end
    if not hex then return nil end
    return tonumber(hex, 16)
end

local function colorString(v)
    local n = colorNumber(v)
    if n == nil then return nil end
    return string.format("#%06X", n)
end

local function backgroundValue(v)
    return colorString(v)
end

local function pack(h, t, b, sync, bg)
    local out = {}
    if h then out.h_page_margins = h end
    if t ~= nil then out.t_page_margin = t end
    if b ~= nil then out.b_page_margin = b end
    if sync ~= nil then out.sync_t_b_page_margins = sync end
    if bg ~= nil then out.background = bg end
    if not next(out) then return nil end
    return out
end

function M.normalize(partConf)
    if type(partConf) ~= "table" then return nil end
    return pack(
        marginPair(partConf.h_page_margins),
        marginNum(partConf.t_page_margin),
        marginNum(partConf.b_page_margin),
        syncValue(partConf.sync_t_b_page_margins),
        backgroundValue(partConf.background)
    )
end

local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

function M.capture()
    local ui = liveReader()
    local c = ui and ui.document and ui.document.configurable
    local s = settings()
    local function pick(key, copt)
        if type(c) == "table" and c[key] ~= nil then return c[key] end
        if s and s.readSetting then return s:readSetting(copt) end
    end
    local bg
    if s and s.readSetting then bg = s:readSetting("cre_background_color") end
    return M.normalize({
        h_page_margins = pick("h_page_margins", "copt_h_page_margins"),
        t_page_margin = pick("t_page_margin", "copt_t_page_margin"),
        b_page_margin = pick("b_page_margin", "copt_b_page_margin"),
        sync_t_b_page_margins = pick("sync_t_b_page_margins", "copt_sync_t_b_page_margins"),
        background = bg,
    }) or {}
end

--- with_bg：纸色只进 G_reader_settings。书的 sidecar 不认 cre_background_color。
local function writeSettings(s, part, with_bg)
    if part.h_page_margins then s:saveSetting("copt_h_page_margins", copy(part.h_page_margins)) end
    if part.t_page_margin ~= nil then s:saveSetting("copt_t_page_margin", part.t_page_margin) end
    if part.b_page_margin ~= nil then s:saveSetting("copt_b_page_margin", part.b_page_margin) end
    if part.sync_t_b_page_margins ~= nil then
        s:saveSetting("copt_sync_t_b_page_margins", part.sync_t_b_page_margins)
    end
    if with_bg and part.background ~= nil then
        s:saveSetting("cre_background_color", colorNumber(part.background))
    end
end

--- 先把同步开关放到目标值，再改边距。同步开着时上下边距处理器会把另一边抄过去。
local function writeLive(ui, part)
    local c = ui.document and ui.document.configurable
    if type(c) == "table" then
        if part.h_page_margins then c.h_page_margins = copy(part.h_page_margins) end
        if part.t_page_margin ~= nil then c.t_page_margin = part.t_page_margin end
        if part.b_page_margin ~= nil then c.b_page_margin = part.b_page_margin end
        if part.sync_t_b_page_margins ~= nil then c.sync_t_b_page_margins = part.sync_t_b_page_margins end
    end
    if part.background ~= nil and ui.document and ui.document.setBackgroundColor then
        ui.document:setBackgroundColor(colorNumber(part.background))
    end
    local typeset = ui.typeset
    if type(typeset) == "table" then
        if part.sync_t_b_page_margins ~= nil then
            typeset.sync_t_b_page_margins = part.sync_t_b_page_margins == 1
        end
        if part.h_page_margins and typeset.onSetPageHorizMargins then
            typeset:onSetPageHorizMargins(copy(part.h_page_margins))
        end
        if part.t_page_margin ~= nil and part.b_page_margin ~= nil and typeset.onSetPageTopAndBottomMargin then
            typeset:onSetPageTopAndBottomMargin({ part.t_page_margin, part.b_page_margin })
        elseif part.t_page_margin ~= nil and typeset.onSetPageTopMargin then
            typeset:onSetPageTopMargin(part.t_page_margin)
        elseif part.b_page_margin ~= nil and typeset.onSetPageBottomMargin then
            typeset:onSetPageBottomMargin(part.b_page_margin)
        end
    end
    if ui.doc_settings and ui.doc_settings.saveSetting then
        writeSettings(ui.doc_settings, {
            h_page_margins = type(c) == "table" and c.h_page_margins or part.h_page_margins,
            t_page_margin = type(c) == "table" and c.t_page_margin or part.t_page_margin,
            b_page_margin = type(c) == "table" and c.b_page_margin or part.b_page_margin,
            sync_t_b_page_margins = type(c) == "table" and c.sync_t_b_page_margins or part.sync_t_b_page_margins,
            background = part.background,
        }, false)
    end
end

--- 已写成 "#RRGGBB" 的全局纸色改回整数。开书在插件回调之前就读这个值，字符串会直接退出阅读器。
function M.repairBackground()
    local s = settings()
    if not s or not s.readSetting or not s.saveSetting then return end
    local raw = s:readSetting("cre_background_color")
    if type(raw) ~= "string" then return end
    local n = colorNumber(raw)
    if n == nil then
        if s.delSetting then s:delSetting("cre_background_color") end
    else
        s:saveSetting("cre_background_color", n)
    end
    if s.flush then s:flush() end
end

function M.apply(partConf)
    local part = M.normalize(partConf)
    if not part then return false end
    local wrote = false
    local s = settings()
    if s and s.saveSetting then
        writeSettings(s, part, true)
        wrote = true
    end
    local ui = liveReader()
    if ui then
        writeLive(ui, part)
        wrote = true
    end
    return wrote
end

function M.matches(partConf)
    local want = M.normalize(partConf)
    if not want then return false end
    local have = M.capture()
    for key, value in pairs(want) do
        if not same(have[key], value) then return false end
    end
    return true
end

function M.shareable(partConf)
    return M.normalize(partConf) ~= nil
end

return M
