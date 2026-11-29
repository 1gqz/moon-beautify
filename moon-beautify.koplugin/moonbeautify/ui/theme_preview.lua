--[[--
主题预览：按主题自己的首页布局和锁屏，缩出两块能认出的屏幕。
不改当前应用中的主题。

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
local WALL_KEYS = {
    "wallpaper_image_home", "wallpaper_custom_image",
    "wallpaper_image_library", "wallpaper_image_store", "wallpaper_image_insight",
    "wallpaper_image_settings", "wallpaper_image_dialog", "wallpaper_image_reader",
    "wallpaper_image",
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

local function wallpaperOf(map)
    local conf = map.wallpaper and map.wallpaper.conf
    if type(conf) ~= "table" then return nil end
    for _i, key in ipairs(WALL_KEYS) do
        local path = nonempty(conf, key)
        if path then return path end
    end
end

--- 预览要画的两块屏幕。纯数据，不碰控件。
---@param parts table[] Theme.parts 的结果
---@return { home: table|nil, lock: table|nil }
function M.layout(parts)
    local map = bySlot(parts)
    local accent
    local chrome = map.chrome and map.chrome.conf
    if type(chrome) == "table" and type(chrome.theme_color) == "number" then accent = chrome.theme_color end
    local fontp = map.font and map.font.conf
    local font = nonempty(fontp, "ui_font_name") or nonempty(fontp, "ui_font")
    local blocks = homeBlocks(parts, map)
    local tabs, keys = tabPaths(map), keyPaths(map)
    local wallpaper = wallpaperOf(map)
    local home
    if wallpaper or #blocks > 0 or #tabs > 0 or #keys > 0 or font or accent then
        home = {
            wallpaper = wallpaper, blocks = blocks, tabs = tabs, keys = keys,
            font = font, accent = accent,
        }
    end
    local lock
    local ls = map.lockscreen and map.lockscreen.conf
    if type(ls) == "table" then
        local image = nonempty(ls, "lock_screen_custom_image")
        local message = nonempty(ls, "lock_screen_custom_message")
        if image or message then lock = { image = image, message = message, accent = accent } end
    end
    return { home = home, lock = lock }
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
local UITheme, Box, Text, ImageWidget
local Screen

--- 控件只在真正画预览时加载，layout 给测试用，不带界面依赖
local function bind()
    if Screen then return end
    Device = require("device")
    Geom = require("ui/geometry")
    VerticalGroup = require("ui/widget/verticalgroup")
    VerticalSpan = require("ui/widget/verticalspan")
    HorizontalGroup = require("ui/widget/horizontalgroup")
    HorizontalSpan = require("ui/widget/horizontalspan")
    UITheme = require("ui.themes")
    Box = require("ui.themes.widgets.box")
    Text = require("ui.themes.widgets.text")
    ImageWidget = require("ui.themes.widgets.image")
    Screen = require("ui/widget/container/widgetcontainer"):extend{}
    function Screen:getSize() return self.dimen end
    function Screen:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    if self.bg then self.bg:paintTo(bb, x, y) end
    local fh = self.footer and self.footer:getSize().h or 0
    if self.column then
        local cw, ch = self.column:getSize().w, self.column:getSize().h
        local cy = y + math.max(0, math.floor((self.dimen.h - fh - ch) / 2))
        local cx = x + math.max(0, math.floor((self.dimen.w - cw) / 2))
        self.column:paintTo(bb, cx, cy)
    end
    if self.footer then
        local fw = self.footer:getSize().w
            self.footer:paintTo(bb, x + math.max(0, math.floor((self.dimen.w - fw) / 2)), y + self.dimen.h - fh)
        end
    end
end

local function wallpaper(path, w, h)
    if type(path) ~= "string" or path == "" then return nil end
    local ok, layer = pcall(require("moonbeautify.render.bg").layer, path, w, h, "fill")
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

local function clockChip(spec, width)
    if not spec.font and not spec.accent then return nil end
    local t = UITheme.current()
    local ink = spec.accent or t.color.ink
    local col = VerticalGroup:new{ align = "center" }
    col[#col + 1] = Text.line("title", "12:30", { width = width, color = ink })
    if spec.font then
        col[#col + 1] = Text.line("caption", spec.font, { width = width, color = t.color.muted })
    end
    return Box:new{
        style = { bg = t.color.page, border = 0, radius = t.control.radius },
        padding = UITheme.px(t.space.sm),
        col,
    }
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
    add(clockChip(spec, inner))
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

local function homeFooter(spec, inner)
    local t = UITheme.current()
    local gap = UITheme.px(t.space.xs)
    local col = VerticalGroup:new{ align = "center" }
    local keys = imageRow(spec.keys, UITheme.px(28), inner, gap)
    if keys then col[#col + 1] = keys end
    local tabs = imageRow(spec.tabs, UITheme.px(26), inner, gap)
    if tabs then
        if #col > 0 then col[#col + 1] = VerticalSpan:new{ width = gap } end
        col[#col + 1] = tabs
    end
    if #col == 0 then return nil end
    return Box:new{
        style = { bg = t.color.page, border = 0 },
        width = inner, padding = UITheme.px(t.space.xs),
        col,
    }
end

local function device(w, h, bg_path, column, footer, fill)
    local t = UITheme.current()
    return Box:new{
        style = {
            bg = fill or t.color.chrome, border = 1, border_color = t.color.rule,
            radius = t.dialog.radius,
        },
        width = w, height = h, padding = 0,
        Screen:new{
            dimen = Geom:new{ w = w, h = h },
            bg = wallpaper(bg_path, w, h),
            column = column,
            footer = footer,
        },
    }
end

local function labeled(title, screen, width)
    local t = UITheme.current()
    local col = VerticalGroup:new{ align = "center" }
    col[#col + 1] = Text.line("caption", title, { width = width, color = t.color.muted })
    col[#col + 1] = VerticalSpan:new{ width = UITheme.px(t.space.xs) }
    col[#col + 1] = screen
    return col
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
        style = { bg = t.color.page, border = 0, radius = t.control.radius },
        padding = UITheme.px(t.space.sm),
        col,
    }
end

--- 拼预览：有首页和锁屏就并排，只有一块就占满宽。高度卡在一页设置里放得下。
---@param name string
---@param width number
---@return table widget
function M.scene(name, width)
    bind()
    local t = UITheme.current()
    local plan = M.layout(Theme.parts(name))
    local conf = Theme.previewConf(name) or {}
    local screens = {}
    if plan.home then screens[#screens + 1] = "home" end
    if plan.lock then screens[#screens + 1] = "lock" end
    if #screens == 0 then
        return Text.line("body", _("这个主题没有可预览的内容"), { width = width })
    end
    local gap = UITheme.px(t.space.md)
    local each = #screens == 1 and width or math.floor((width - gap) / #screens)
    local budget = math.max(UITheme.px(200), math.min(
        math.floor(Device.screen:getHeight() * 0.58), UITheme.px(480)))
    local label_h = UITheme.px(28)
    local h = math.min(budget - label_h, math.floor(each * (#screens == 1 and 1.2 or 1.55)))
    h = math.max(UITheme.px(160), h)
    local pad = UITheme.px(t.space.sm)
    local inner = math.max(1, each - pad * 2)

    local row = HorizontalGroup:new{ align = "top" }
    for i, kind in ipairs(screens) do
        if i > 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
        if kind == "home" then
            local spec = plan.home
            local bare = not spec.wallpaper and #spec.blocks == 0 and #spec.tabs == 0 and #spec.keys == 0
            row[#row + 1] = labeled(_("首页"), device(
                each, h, spec.wallpaper,
                homeColumn(spec, conf, inner, h),
                homeFooter(spec, inner),
                bare and spec.accent or nil
            ), each)
        else
            local spec = plan.lock
            row[#row + 1] = labeled(_("锁屏"), device(
                each, h, spec.image, lockColumn(spec, inner), nil, nil
            ), each)
        end
    end
    return row
end

--- Overlay 页：实时预览
---@param desktop table|nil
---@param name string
---@return table page
function M.page(desktop, name)
    return {
        title = require("ffi/util").template(_("预览 · %1"), name),
        sections = function()
            return { { rows = { function(iw) return M.scene(name, iw) end } } }
        end,
    }
end

return M
