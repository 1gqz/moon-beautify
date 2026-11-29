--[[--
主题预览：三页。首页和锁屏加主题色、各页壁纸、输入法键位。
不改当前应用中的主题。每块有实心底和边框，底栏不透出页面壁纸。

@module moonbeautify.ui.theme_preview
--]]

local _ = require("moonbeautify.l10n")
local Theme = require("moonbeautify.themes.theme")
local Store = require("moonbeautify.core.store")

local M = {}

--- 月读首页组件 id → 主题槽位。id 由月读补成 ext.beautify.<短名>。
local WIDGET_SLOT = {
    ["ext.beautify.badge"] = "badge1",
    ["ext.beautify.badge2"] = "badge2",
    ["ext.beautify.badge3"] = "badge3",
    ["ext.beautify.badge4"] = "badge4",
    ["ext.beautify.frame"] = "frame1",
    ["ext.beautify.frame2"] = "frame2",
}
local SLOT_PREFIX = {
    badge1 = "badge_", badge2 = "badge2_", badge3 = "badge3_", badge4 = "badge4_",
    frame1 = "frame_", frame2 = "frame2_",
}
local KEY_ORDER = { "letter", "number", "symbol", "space", "func" }

local function nonempty(conf, key)
    local v = type(conf) == "table" and conf[key] or nil
    if type(v) == "string" and v ~= "" then return v end
end

local function bySlot(parts)
    local map = {}
    for _i, part in ipairs(parts or {}) do
        if type(part) == "table" and type(part.slot) == "string" then map[part.slot] = part end
    end
    return map
end

--- 并排组合：组件 id → 它所在的那一行。一个组件只进先出现的那组，撞车的整组作废，
--- 跟首页 rows.cleanGroups 同一条规则
local function rowGroups(parts)
    local groups, used = {}, {}
    for _i, part in ipairs(parts or {}) do
        local rows = part.type == "component" and type(part.conf) == "table" and part.conf.rows
        if type(rows) == "table" then
            for _j, row in ipairs(rows) do
                local ok = type(row) == "table" and #row >= 2
                if ok then
                    for _k, id in ipairs(row) do
                        if type(id) ~= "string" or used[id] then ok = false break end
                    end
                end
                if ok then
                    for _k, id in ipairs(row) do used[id] = true groups[id] = row end
                end
            end
        end
    end
    return groups
end

--- 首页上能画出来的一块：并排吧唧，或一张相框
local function blockOf(slots)
    if #slots == 1 and slots[1].kind == "frame" then
        return { kind = "frame", slot = slots[1].slot }
    end
    local names = {}
    for _i, s in ipairs(slots) do
        if s.kind ~= "badge" then return nil end
        names[#names + 1] = s.slot
    end
    if #names == 0 then return nil end
    return { kind = "badges", slots = names }
end

local function homeBlocks(parts, map)
    local groups = rowGroups(parts)
    local home = map.home and map.home.conf
    local widgets = type(home) == "table" and home.home_widgets or nil
    local blocks, seen = {}, {}
    local function take(id)
        local slot = WIDGET_SLOT[id]
        local part = slot and map[slot]
        if not part then return nil end
        return { slot = slot, kind = part.type }
    end
    if type(widgets) == "table" then
        local list = {}
        for _i, w in ipairs(widgets) do
            if type(w) == "table" and (w.page or 1) == 1 and type(w.id) == "string" then
                list[#list + 1] = w
            end
        end
        table.sort(list, function(a, b) return (a.order or 0) < (b.order or 0) end)
        for _i, w in ipairs(list) do
            if not seen[w.id] then
                local ids = groups[w.id] or { w.id }
                local slots = {}
                for _j, id in ipairs(ids) do
                    seen[id] = true
                    local slot = take(id)
                    if slot then slots[#slots + 1] = slot end
                end
                local block = blockOf(slots)
                if block then
                    blocks[#blocks + 1] = block
                else
                    for _k, slot in ipairs(slots) do
                        local one = blockOf({ slot })
                        if one then blocks[#blocks + 1] = one end
                    end
                end
            end
        end
        return blocks
    end
    local badges = {}
    for _i, slot in ipairs({ "badge1", "badge2", "badge3", "badge4" }) do
        if map[slot] then badges[#badges + 1] = slot end
    end
    if #badges > 0 then blocks[#blocks + 1] = { kind = "badges", slots = badges } end
    for _i, slot in ipairs({ "frame1", "frame2" }) do
        if map[slot] then blocks[#blocks + 1] = { kind = "frame", slot = slot } end
    end
    return blocks
end

local function tabPaths(map)
    local conf = map.tab_icons and map.tab_icons.conf
    local icons = type(conf) == "table" and conf.tab_icons or nil
    if type(icons) ~= "table" then return {} end
    local out = {}
    if type(conf.tab_order) == "table" then
        for _i, id in ipairs(conf.tab_order) do
            if type(icons[id]) == "string" and icons[id] ~= "" then out[#out + 1] = icons[id] end
        end
    end
    if #out > 0 then return out end
    local keys = {}
    for id, path in pairs(icons) do
        if type(path) == "string" and path ~= "" then keys[#keys + 1] = id end
    end
    table.sort(keys)
    for _i, id in ipairs(keys) do out[#out + 1] = icons[id] end
    return out
end

local function keyPaths(map)
    local bg = map.ime and map.ime.conf and map.ime.conf.ime_bg
    if type(bg) ~= "table" then return {} end
    local out = {}
    if type(bg.regions) == "table" then
        for _i, name in ipairs(KEY_ORDER) do
            local src = type(bg.regions[name]) == "table" and bg.regions[name].src
            if type(src) == "string" and src ~= "" then out[#out + 1] = src end
        end
    end
    if #out == 0 and type(bg.src) == "string" and bg.src ~= "" then out[1] = bg.src end
    return out
end

--- 首页只用首页壁纸。没单独设时才用全局图，不拿设置页、书库的图来冒充首页。
local function homeWallpaper(conf)
    if type(conf) ~= "table" then return nil, false end
    local path = nonempty(conf, "wallpaper_image_home")
        or nonempty(conf, "wallpaper_custom_image")
        or nonempty(conf, "wallpaper_image")
    local contain = conf.wallpaper_contain_home
    if contain == nil then contain = conf.wallpaper_contain == true end
    return path, contain == true
end

--- 首页以外的页面壁纸。没单独设图的页不占一块。
local function scopeLabel(id)
    local labels = {
        library = _("书架"),
        store = _("书城"),
        insight = _("统计"),
        settings = _("设置"),
        dialog = _("弹窗"),
        reader = _("阅读页"),
    }
    return labels[id]
end

local function pagesOf(conf)
    local out = {}
    if type(conf) ~= "table" then return out end
    for _i, id in ipairs({ "library", "store", "insight", "settings", "dialog", "reader" }) do
        local path = nonempty(conf, "wallpaper_image_" .. id)
        if path then
            local contain = conf["wallpaper_contain_" .. id]
            if contain == nil then contain = conf.wallpaper_contain == true end
            out[#out + 1] = { id = id, path = path, contain = contain == true }
        end
    end
    return out
end

local function regionMap(bg)
    local out = {}
    if type(bg.regions) ~= "table" then return out end
    for _i, name in ipairs(KEY_ORDER) do
        local src = type(bg.regions[name]) == "table" and bg.regions[name].src
        if type(src) == "string" and src ~= "" then out[name] = src end
    end
    local nav = bg.regions.nav
    if type(nav) == "table" and type(nav.src) == "string" and nav.src ~= "" then
        out.nav = nav.src
    end
    return out
end

local function imeOf(map)
    local bg = map.ime and map.ime.conf and map.ime.conf.ime_bg
    if type(bg) ~= "table" then return nil end
    local keys = keyPaths(map)
    local regions = regionMap(bg)
    if regions.nav then
        local seen = false
        for _i, src in ipairs(keys) do
            if src == regions.nav then seen = true break end
        end
        if not seen then keys[#keys + 1] = regions.nav end
    end
    local ime = {}
    local src = type(bg.src) == "string" and bg.src ~= "" and bg.src or nil
    if src then ime.bg = src end
    if #keys > 0 then ime.keys = keys end
    if next(regions) then ime.regions = regions end
    if not ime.bg and not ime.keys then return nil end
    return ime
end

--- 预览要画的几块。纯数据，不碰控件。
---@param parts table[] Theme.parts 的结果
---@return table
function M.layout(parts)
    local map = bySlot(parts)
    local accent
    local chrome = map.chrome and map.chrome.conf
    if type(chrome) == "table" and type(chrome.theme_color) == "number" then accent = chrome.theme_color end
    local fontp = map.font and map.font.conf
    local font = nonempty(fontp, "ui_font_name") or nonempty(fontp, "ui_font")
    local blocks = homeBlocks(parts, map)
    local tabs, keys = tabPaths(map), keyPaths(map)
    local wallpaper, contain = homeWallpaper(map.wallpaper and map.wallpaper.conf)
    local home
    if wallpaper or #blocks > 0 or #tabs > 0 or font or accent then
        home = {
            wallpaper = wallpaper, contain = contain, blocks = blocks, tabs = tabs,
            keys = keys, font = font, accent = accent,
        }
    end
    local lock
    local ls = map.lockscreen and map.lockscreen.conf
    if type(ls) == "table" then
        local image = nonempty(ls, "lock_screen_custom_image")
        local message = nonempty(ls, "lock_screen_custom_message")
        if image or message then lock = { image = image, message = message, accent = accent } end
    end
    return {
        home = home, lock = lock,
        pages = pagesOf(map.wallpaper and map.wallpaper.conf),
        ime = imeOf(map), chrome = accent,
    }
end

--- 预览期间让吧唧 / 相框读主题配置，而不是当前 Store.conf。
local function withConf(conf, fn)
    local real = Store.conf
    Store.conf = function() return conf end
    local ok, result = pcall(fn)
    Store.conf = real
    return ok and result or nil
end

local Device, Geom, VerticalGroup, VerticalSpan, HorizontalGroup, HorizontalSpan
local CenterContainer
local UITheme, Box, Text, ImageWidget
local Screen, Swatch, KeyFace

--- 控件只在真正画预览时加载，layout 给测试用，不带界面依赖
local function bind()
    if Screen then return end
    Device = require("device")
    Geom = require("ui/geometry")
    VerticalGroup = require("ui/widget/verticalgroup")
    VerticalSpan = require("ui/widget/verticalspan")
    HorizontalGroup = require("ui/widget/horizontalgroup")
    HorizontalSpan = require("ui/widget/horizontalspan")
    CenterContainer = require("ui/widget/container/centercontainer")
    UITheme = require("ui.themes")
    Box = require("ui.themes.widgets.box")
    Text = require("ui.themes.widgets.text")
    ImageWidget = require("ui.themes.widgets.image")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")
    Screen = WidgetContainer:extend{}
    function Screen:getSize() return self.dimen end
    Swatch = WidgetContainer:extend{}
    function Swatch:getSize() return self.dimen end
    function Swatch:paintTo(bb, x, y)
        local n = (tonumber(self.color) or 0) % 0x1000000
        local rgb = require("ffi/blitbuffer").ColorRGB32(
            math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256, 255)
        pcall(function()
            if bb.paintRectRGB32 then
                bb:paintRectRGB32(x, y, self.dimen.w, self.dimen.h, rgb)
            else
                bb:paintRect(x, y, self.dimen.w, self.dimen.h, rgb)
            end
        end)
    end
    KeyFace = WidgetContainer:extend{}
    function KeyFace:getSize() return self.dimen end
    function KeyFace:paintTo(bb, x, y)
        local w, h = self.dimen.w, self.dimen.h
        local t = UITheme.current()
        local page = UITheme.color(t.color.page)
        local ink = UITheme.color(t.color.ink)
        pcall(function()
            if UITheme.isRgb(page) and bb.paintRectRGB32 then
                bb:paintRectRGB32(x, y, w, h, page)
            else
                bb:paintRect(x, y, w, h, page)
            end
        end)
        if type(self.skin) == "string" and self.skin ~= "" then
            pcall(function()
                require("moonbeautify.render.bg").layer(self.skin, w, h, nil, nil, nil, nil, true):paintTo(bb, x, y)
            end)
        end
        pcall(function()
            local paint = UITheme.isRgb(ink) and bb.paintBorderRGB32 or bb.paintBorder
            if paint then paint(bb, x, y, w, h, 1, ink, 0, false) end
        end)
        if self.label then
            local sz = self.label:getSize()
            self.label:paintTo(bb,
                x + math.max(0, math.floor((w - sz.w) / 2)),
                y + math.max(0, math.floor((h - sz.h) / 2)))
        end
    end
    function Screen:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        if self.bg then self.bg:paintTo(bb, x, y) end
        local fh = self.footer and self.footer:getSize().h or 0
        if self.column then
            local cw, ch = self.column:getSize().w, self.column:getSize().h
            local cy
            if self.align_top then
                local top = math.floor(self.dimen.h * 0.06)
                local room = self.dimen.h - fh - top
                cy = y + (ch > room and math.max(0, self.dimen.h - fh - ch) or top)
            else
                cy = y + math.max(0, math.floor((self.dimen.h - fh - ch) / 2))
            end
            local cx = x + math.max(0, math.floor((self.dimen.w - cw) / 2))
            self.column:paintTo(bb, cx, cy)
        end
        if self.footer then
            local fw = self.footer:getSize().w
            self.footer:paintTo(bb, x + math.max(0, math.floor((self.dimen.w - fw) / 2)), y + self.dimen.h - fh)
        end
    end
end

local function wallpaper(path, w, h, contain)
    if type(path) ~= "string" or path == "" then return nil end
    local ok, layer = pcall(require("moonbeautify.render.bg").layer,
        path, w, h, nil, nil, nil, contain == true)
    return ok and layer or nil
end

local function imageRow(paths, side, width, gap)
    if #paths == 0 then return nil end
    local row = HorizontalGroup:new{ align = "center" }
    local n = #paths
    local function need(s) return n * s + (n - 1) * gap end
    while side > 14 and need(side) > width do side = side - 2 end
    while n > 1 and need(side) > width do n = n - 1 end
    for i = 1, n do
        if i > 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
        row[#row + 1] = ImageWidget.widget{
            src = paths[i], width = side, height = side,
            style = { border = 0, shadow = 0 }, alpha = true, stretch = true,
        }
    end
    return row
end

local function clockLine(spec, width)
    if not spec.font and not spec.accent then return nil end
    local t = UITheme.current()
    return Text.line("title", "12:30", { width = width, color = spec.accent or t.color.ink })
end

local function homeColumn(spec, conf, inner, height)
    local t = UITheme.current()
    local gap = UITheme.px(t.space.sm)
    local col = VerticalGroup:new{ align = "center" }
    local function add(widget)
        if not widget then return end
        if #col > 0 then col[#col + 1] = VerticalSpan:new{ width = gap } end
        col[#col + 1] = widget
    end
    add(clockLine(spec, inner))
    local badge_n = 0
    for _i, block in ipairs(spec.blocks) do
        if block.kind == "badges" then badge_n = math.max(badge_n, #block.slots) end
    end
    local side = math.floor(math.min(height * 0.28, (inner - gap * math.max(0, badge_n - 1)) / math.max(1, badge_n)))
    side = math.max(UITheme.px(36), side)
    for _i, block in ipairs(spec.blocks) do
        if block.kind == "badges" then
            add(withConf(conf, function()
                local row = HorizontalGroup:new{ align = "center" }
                for i, slot in ipairs(block.slots) do
                    if i > 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
                    row[#row + 1] = require("moonbeautify.widgets.view").badge(side, side, SLOT_PREFIX[slot])
                end
                return row
            end))
        elseif block.kind == "frame" then
            local fw = math.floor(inner * 0.86)
            local fh = math.max(UITheme.px(48), math.floor(math.min(fw * 0.62, height * 0.36)))
            add(withConf(conf, function()
                return require("moonbeautify.widgets.frame").build(fw, fh, SLOT_PREFIX[block.slot])
            end))
        end
    end
    if #col == 0 then return nil end
    return col
end

--- 底栏只放页签，叠在壁纸上。键皮不是首页上的东西。
local function homeFooter(spec, inner)
    local t = UITheme.current()
    local row = imageRow(spec.tabs, UITheme.px(22), inner, UITheme.px(t.space.sm))
    if not row then return nil end
    local col = VerticalGroup:new{ align = "center" }
    col[#col + 1] = row
    col[#col + 1] = VerticalSpan:new{ width = UITheme.px(t.space.sm) }
    return col
end

local function frameEdge()
    return math.max(2, UITheme.px(2))
end

local function device(w, h, bg_path, column, footer, fill, contain, align_top, fit_above)
    local t = UITheme.current()
    local edge = frameEdge()
    local iw, ih = math.max(1, w - edge * 2), math.max(1, h - edge * 2)
    local bg_h = ih
    -- 页签单独占底边。壁纸整图放进页签上方，底栏落在实心底上，不透出后面的页面。
    if fit_above and footer then
        local fh = footer:getSize().h or 0
        if fh > 0 and fh < ih then bg_h = ih - fh end
    end
    return Box:new{
        style = {
            bg = fill or t.color.page, border = 2, border_color = t.color.ink,
            radius = 0,
        },
        width = w, height = h, padding = 0,
        Screen:new{
            dimen = Geom:new{ w = iw, h = ih },
            bg = wallpaper(bg_path, iw, bg_h, contain),
            column = column,
            footer = footer,
            align_top = align_top,
        },
    }
end

local function lockColumn(spec, inner)
    local t = UITheme.current()
    local col = VerticalGroup:new{ align = "center" }
    col[#col + 1] = Text.line("title", "12:30", { width = inner, color = spec.accent or t.color.ink })
    if spec.message then
        col[#col + 1] = VerticalSpan:new{ width = UITheme.px(t.space.sm) }
        col[#col + 1] = Text.box("caption", spec.message, inner, {
            max_lines = 3, align = "center", bg = t.color.page, color = t.color.ink,
        })
    end
    return Box:new{
        style = { bg = t.color.page, border = 0, radius = 4 },
        padding = UITheme.px(t.space.sm),
        col,
    }
end

--- 一页能放下的行高。扣掉标题栏、底部分页条、分组标题，避免再被切掉。
local function rowHeight(paged)
    local t = UITheme.current()
    local bar = require("ui.themes.widgets.titlebar").height()
    local pager = paged and UITheme.px(t.control.height) or 0
    local title = UITheme.px(t.font.caption) + UITheme.px(t.space.md) * 2
    local lead = UITheme.px(t.space.md)
    return math.max(UITheme.px(160), Device.screen:getHeight() - bar - pager - title - lead)
end

local function slot(child, width, height)
    return CenterContainer:new{ dimen = Geom:new{ w = width, h = height }, child }
end

local function titled(text, child, width)
    local t = UITheme.current()
    local col = VerticalGroup:new{ align = "center" }
    col[#col + 1] = Text.line("caption", text, { width = width, color = t.color.muted })
    col[#col + 1] = VerticalSpan:new{ width = UITheme.px(t.space.xs) }
    col[#col + 1] = child
    return col
end

local function contentWidth(outer)
    return math.max(1, outer - frameEdge() * 2)
end

--- 第一页：首页、锁屏并排，主题色一条放在下面。
local function screenPage(plan, conf, width, row_h)
    local t = UITheme.current()
    local pad = UITheme.px(t.space.lg or t.space.md)
    local outer_w, outer_h = width, row_h
    width = math.max(1, width - pad * 2)
    row_h = math.max(1, row_h - pad * 2)
    local gap = UITheme.px(t.space.sm)
    local color_h = plan.chrome and (UITheme.px(22) + UITheme.px(t.space.xs) + UITheme.px(40) + gap) or 0
    local phones_h = math.max(UITheme.px(120), row_h - color_h)
    local n = (plan.home and 1 or 0) + (plan.lock and 1 or 0)
    local col = VerticalGroup:new{ align = "center" }
    if n > 0 then
        local pw = math.floor((width - gap * (n - 1)) / n)
        local cap = UITheme.px(22) + UITheme.px(t.space.xs)
        local ph = math.max(1, phones_h - cap)
        local inner = contentWidth(pw)
        local row = HorizontalGroup:new{ align = "bottom" }
        if plan.home then
            local spec = plan.home
            local bare = not spec.wallpaper and #spec.blocks == 0 and #spec.tabs == 0
            local footer = homeFooter(spec, inner)
            row[#row + 1] = titled(_("首页"), device(
                pw, ph, spec.wallpaper,
                homeColumn(spec, conf, inner, ph),
                footer,
                bare and spec.accent or nil,
                spec.contain, true, footer ~= nil
            ), pw)
        end
        if plan.lock then
            if #row > 0 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
            row[#row + 1] = titled(_("锁屏"), device(
                pw, ph, plan.lock.image, lockColumn(plan.lock, inner)
            ), pw)
        end
        col[#col + 1] = row
    end
    if plan.chrome then
        if #col > 0 then col[#col + 1] = VerticalSpan:new{ width = gap } end
        local h = UITheme.px(40)
        col[#col + 1] = titled(_("主题色"), Box:new{
            style = {
                bg = t.color.page, border = 2, border_color = t.color.ink,
                radius = 0,
            },
            width = width, height = h, padding = 0,
            Swatch:new{ dimen = Geom:new{ w = contentWidth(width), h = math.max(1, h - frameEdge() * 2) }, color = plan.chrome },
        }, width)
    end
    if #col == 0 then
        return Text.line("body", _("这个主题没有可预览的内容"), { width = outer_w })
    end
    return slot(col, outer_w, outer_h)
end

--- 第二页：首页以外的页面壁纸，一页排完。
local function wallPage(pages, width, row_h)
    local t = UITheme.current()
    local pad = UITheme.px(t.space.lg or t.space.md)
    local outer_w, outer_h = width, row_h
    width = math.max(1, width - pad * 2)
    row_h = math.max(1, row_h - pad * 2)
    local gap = UITheme.px(t.space.sm)
    local cols = math.min(3, #pages)
    local rows_n = math.ceil(#pages / cols)
    local cap = UITheme.px(22)
    local cell_w = math.floor((width - gap * (cols - 1)) / cols)
    local cell_h = math.floor((row_h - gap * (rows_n - 1)) / rows_n)
    local ph = math.max(1, cell_h - cap)
    local col = VerticalGroup:new{ align = "center" }
    for r = 1, rows_n do
        if r > 1 then col[#col + 1] = VerticalSpan:new{ width = gap } end
        local row = HorizontalGroup:new{ align = "bottom" }
        for c = 1, cols do
            local page = pages[(r - 1) * cols + c]
            if page then
                if #row > 0 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
                row[#row + 1] = titled(scopeLabel(page.id), device(
                    cell_w, ph, page.path, nil, nil, nil, page.contain
                ), cell_w)
            end
        end
        col[#col + 1] = row
    end
    return slot(col, outer_w, outer_h)
end

--- 第三页：按当前输入法的行列画键，键皮按分区贴上去。
local function keyboard(spec, width, height)
    local rows = {}
    pcall(function() rows = require("moonbeautify.ui.ime_layout").rows() end)
    if #rows == 0 then
        return imageRow(spec.keys or {}, UITheme.px(36), width, UITheme.px(4))
    end
    local gap = math.max(2, UITheme.px(2))
    local kh = math.max(1, math.floor((height - gap * (#rows - 1)) / #rows))
    local col = VerticalGroup:new{ align = "center" }
    local regions = spec.regions or {}
    for _i, row in ipairs(rows) do
        local units = 0
        for _j, cell in ipairs(row) do units = units + (cell.factor or 1) end
        local base = math.max(1, math.floor((width - gap * math.max(0, #row - 1)) / math.max(units, 0.01)))
        local line = HorizontalGroup:new{ align = "center" }
        for j, cell in ipairs(row) do
            if j > 1 then line[#line + 1] = HorizontalSpan:new{ width = gap } end
            local kw = math.max(1, math.floor(base * (cell.factor or 1)))
            line[#line + 1] = KeyFace:new{
                dimen = Geom:new{ w = kw, h = kh },
                skin = regions[cell.region],
                label = Text.line("caption", cell.label, { width = kw }),
            }
        end
        if #col > 0 then col[#col + 1] = VerticalSpan:new{ width = gap } end
        col[#col + 1] = line
    end
    return col
end

local function imePage(spec, width, row_h)
    local t = UITheme.current()
    local pad = UITheme.px(t.space.lg or t.space.md)
    local w = math.max(1, width - pad * 2)
    local kh = math.min(math.max(1, row_h - pad * 2), math.max(UITheme.px(160), math.floor(w * 0.62)))
    local inner_w = contentWidth(w)
    local inner_h = math.max(1, kh - frameEdge() * 2)
    return slot(device(w, kh, spec.bg, keyboard(spec, inner_w, inner_h), nil, nil, true), width, row_h)
end

--- 三页：屏幕、页面壁纸、输入法。没有内容的那页不出。
---@param desktop table|nil
---@param name string
---@return table page
function M.page(desktop, name)
    return {
        title = require("ffi/util").template(_("预览 · %1"), name),
        sections = function()
            bind()
            local plan = M.layout(Theme.parts(name))
            local conf = Theme.previewConf(name) or {}
            local items = {}
            if plan.home or plan.lock or plan.chrome then
                items[#items + 1] = { nil, function(iw, rh) return screenPage(plan, conf, iw, rh) end }
            end
            if plan.pages and #plan.pages > 0 then
                items[#items + 1] = { _("界面壁纸"), function(iw, rh) return wallPage(plan.pages, iw, rh) end }
            end
            if plan.ime then
                items[#items + 1] = { _("输入法"), function(iw, rh) return imePage(plan.ime, iw, rh) end }
            end
            if #items == 0 then
                return { { rows = { function(iw)
                    return Text.line("body", _("这个主题没有可预览的内容"), { width = iw })
                end } } }
            end
            local rh = rowHeight(#items > 1)
            local sections = {}
            for _i, item in ipairs(items) do
                sections[#sections + 1] = {
                    title = item[1],
                    rows = { function(iw) return item[2](iw, rh) end },
                }
            end
            return sections
        end,
    }
end

return M
