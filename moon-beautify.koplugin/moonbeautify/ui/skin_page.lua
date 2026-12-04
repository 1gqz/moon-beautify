--[[--
控件：弹窗、按钮、底栏、阅读、开关是「控件」下面的五个标题。
点开才进那一组的设置，不把设置行摊在根页。输入法不在这里。
图和边距都写进 ext.beautify.skin，键名不改，旧主题照旧生效。

@module moonbeautify.ui.skin_page
--]]

local Row = require("ui.themes.widgets.row")
local Spin = require("ui.themes.widgets.spin")
local _ = require("moonbeautify.l10n")
local Store = require("moonbeautify.core.store")
local Common = require("moonbeautify.ui.common")

local TOGGLES = {
    { key = "switch", title = _("胶囊开关") },
    { key = "slider", title = _("滑块圆钮") },
    { key = "marks", title = _("勾选方块") },
    { key = "card_line", title = _("卡片描边") },
}

local M = {}

local function skinOf()
    local value = Store.conf().skin
    if type(value) ~= "table" then return {} end
    return value
end

local function fileName(path)
    if type(path) ~= "string" or path == "" then return nil end
    return path:match("([^/]+)$") or path
end

---@param key string
---@param value any nil 表示删掉这个键
---@param desktop table|nil
---@param night boolean|nil 写进夜间色表 skin.night
local function put(key, value, desktop, night)
    local conf = Store.conf()
    local skin = type(conf.skin) == "table" and conf.skin or {}
    if night then
        local tbl = type(skin.night) == "table" and skin.night or {}
        tbl[key] = value
        skin.night = next(tbl) ~= nil and tbl or nil
    else
        skin[key] = value
    end
    if next(skin) == nil then skin = nil end
    conf.skin = skin
    Store.save()
    Common.repaint(desktop)
    local overlay = desktop and desktop.settings_overlay
    if overlay then pcall(function() overlay:updateView() end) end
end

--- 一行像素间距。subtitle 用来区分同一页上的两个「内部边距」。
---@param desktop table|nil
---@param key string
---@param title string
---@param max_px number|nil
---@param subtitle string|nil
---@return function
local function gapRow(desktop, key, title, max_px, subtitle)
    return function(iw)
        local n = math.floor(tonumber(skinOf()[key]) or 0)
        return Row.widget({
            width = iw, title = title, subtitle = subtitle,
            status = n > 0 and (n .. " px") or _("关"),
            chevron = true,
            callback = function()
                Spin:new{
                    title = title,
                    fields = { {
                        value = n,
                        min = 0,
                        max = max_px or 400,
                        step = 4,
                        format = function(v)
                            v = math.floor(v)
                            return v > 0 and (v .. " px") or _("关")
                        end,
                    } },
                    callback = function(v)
                        local px = math.floor(v)
                        put(key, px > 0 and px or nil, desktop)
                    end,
                }:show()
                return false
            end,
        })
    end
end

--- 百分比。没写显示「默认」，渲染按 22。
---@param desktop table|nil
---@param key string
---@param title string
---@return function
local function percentRow(desktop, key, title)
    return function(iw)
        local raw = skinOf()[key]
        local n = math.floor(tonumber(raw) or 0)
        local set = tonumber(raw) ~= nil
        return Row.widget({
            width = iw, title = title,
            status = set and (n .. "%") or _("默认"),
            chevron = true,
            callback = function()
                Spin:new{
                    title = title,
                    fields = { {
                        value = set and n or 22,
                        min = 0,
                        max = 90,
                        step = 1,
                        format = function(v) return math.floor(v) .. "%" end,
                    } },
                    callback = function(v)
                        put(key, math.floor(v), desktop)
                    end,
                }:show()
                return false
            end,
        })
    end
end

---@param desktop table|nil
---@param key string
---@param title string
local function pickImage(desktop, key, title)
    local current = skinOf()[key]
    local function apply(path)
        put(key, path, desktop)
    end
    if fileName(current) then
        Common.choose(title, {
            { value = "pick", text = _("更换图片") },
            { value = "clear", text = _("清除") },
        }, nil, function(value)
            if value == "clear" then
                apply(nil)
            else
                Common.pickPath(desktop, current, true, function(path) apply(path) end)
            end
        end)
    else
        Common.pickPath(desktop, nil, true, function(path) apply(path) end)
    end
end

---@param desktop table|nil
---@param key string
---@param title string
---@return function
local function imageRow(desktop, key, title)
    return function(iw)
        return Row.widget({
            width = iw, title = title,
            status = fileName(skinOf()[key]) or _("未选择"),
            chevron = true,
            callback = function()
                pickImage(desktop, key, title)
                return false
            end,
        })
    end
end

---@param desktop table|nil
---@param key string
---@param title string
---@param night boolean|nil
---@return function
local function colorRow(desktop, key, title, night)
    return function(iw)
        local n = night and (skinOf().night or {})[key] or (not night and skinOf()[key])
        local hex = type(n) == "number" and string.format("%06X", n % 0x1000000) or ""
        return Row.widget({
            width = iw, title = title,
            status = hex ~= "" and ("#" .. hex) or _("未设置"),
            status_on = hex ~= "",
            chevron = true,
            callback = function()
                local Input = require("ui.themes.widgets.input")
                local Toast = require("ui.themes.widgets.toast")
                Input:new{
                    title = title,
                    fields = { { label = _("颜色（6 位十六进制）"), text = hex, hint = "C64A2E" } },
                    actions = hex ~= "" and { { text = _("清除"), callback = function()
                        put(key, nil, desktop, night)
                    end } } or nil,
                    validate = function(text)
                        local raw = tostring(text or ""):gsub("^#", ""):gsub("%s", "")
                        if raw == "" then return true end
                        if not raw:match("^%x%x%x%x%x%x$") then
                            Toast:new{ text = _("请输入 6 位十六进制颜色，例如 E67E22"), timeout = 2 }:show()
                            return false
                        end
                        return true
                    end,
                    callback = function(text)
                        local raw = tostring(text or ""):gsub("^#", ""):gsub("%s", "")
                        put(key, raw == "" and nil or tonumber(raw, 16), desktop, night)
                    end,
                }:show()
                return false
            end,
        })
    end
end

---@param title string
---@param items table
---@param current string
---@param on_select function
---@return function
local function choiceRow(title, items, current, on_select)
    return function(iw)
        return Row.choice({
            width = iw, title = title, items = items, current = current, on_select = on_select,
        })
    end
end

---@param desktop table|nil
---@param spec table
---@return function
local function toggleRow(desktop, spec)
    return function(iw)
        local on = skinOf()[spec.key] == true
        return Row.widget({
            width = iw, title = spec.title, chevron = false, kind = "toggle",
            toggle = on,
            callback = function()
                local on_now = skinOf()[spec.key] == true
                put(spec.key, not on_now or nil, desktop)
            end,
        })
    end
end

---@param text string
---@return function
local function noteRow(text)
    return function(iw) return Row.note(iw, text) end
end

---@param desktop table|nil
---@return table[]
local PALETTE = {
    { "page", _("页面底色") }, { "ink", _("文字") }, { "accent", _("强调色") },
    { "muted", _("次要文字") }, { "faint", _("弱化文字") }, { "disabled", _("禁用") },
    { "gold", _("金色描边（按钮、卡片内线、输入框）") }, { "cream", _("米色底（次按钮、输入框）") }, { "track", _("进度条底") },
    { "border", _("描边") }, { "dialog", _("弹窗底色") }, { "card", _("卡片底色") },
    { "selected", _("选中底色") },
}

local function paletteRows(desktop, night)
    local rows = {}
    for i, item in ipairs(PALETTE) do
        rows[i] = colorRow(desktop, item[1], item[2], night)
    end
    return rows
end

local function sections(desktop)
    local skin = skinOf()
    local tab = skin.tab == "roof" and "roof" or skin.tab == "fill" and "fill" or "off"
    local toggles = {}
    for _i, spec in ipairs(TOGGLES) do
        toggles[_i] = toggleRow(desktop, spec)
    end
    return {
        { title = _("弹窗"), icon = "web_asset", hint = _("屋檐、背景和边距"), rows = {
            imageRow(desktop, "modal_bg", _("背景")),
            gapRow(desktop, "modal_pad", _("内部边距"), 400),
            imageRow(desktop, "roof", _("顶部覆盖")),
            imageRow(desktop, "modal_bottom", _("底部覆盖")),
            gapRow(desktop, "roof_pad", _("顶部让位"), 240),
            percentRow(desktop, "roof_overlap", _("顶部压深")),
            gapRow(desktop, "dialog_pad", _("全屏内边距")),
            gapRow(desktop, "popup_top", _("弹出层顶部")),
            gapRow(desktop, "popup_bottom", _("弹出层底部")),
        } },
        { title = _("按钮"), icon = "smart_button", hint = _("主按钮和次按钮"), rows = {
            imageRow(desktop, "btn_primary", _("主按钮")),
            gapRow(desktop, "btn_primary_pad", _("内部边距"), 160, _("主按钮")),
            imageRow(desktop, "btn_normal", _("次按钮")),
            gapRow(desktop, "btn_normal_pad", _("内部边距"), 160, _("次按钮")),
        } },
        { title = _("底栏"), icon = "bottom_navigation", hint = _("样式、顶图和选中格"), rows = {
            choiceRow(_("样式"), {
                { value = "off", text = _("跟随界面") },
                { value = "roof", text = _("顶图") },
                { value = "fill", text = _("铺色") },
            }, tab, function(value)
                if value == "off" then value = nil end
                put("tab", value, desktop)
            end),
            imageRow(desktop, "tab_on", _("选中图片")),
            imageRow(desktop, "tab_off", _("静态图片")),
            imageRow(desktop, "tab_bg", _("背景")),
            choiceRow(_("缩放"), {
                { value = "fit", text = _("按尺寸缩放") },
                { value = "fill", text = _("撑满") },
            }, skin.tab_fit == "fill" and "fill" or "fit", function(value)
                put("tab_fit", value == "fill" and "fill" or nil, desktop)
            end),
            function(iw)
                local on = skinOf().tab_text ~= false
                return Row.widget({
                    width = iw, title = _("显示文字"), chevron = false,
                    toggle = on,
                    callback = function()
                        local hidden = skinOf().tab_text == false
                        put("tab_text", not hidden and false or nil, desktop)
                    end,
                })
            end,
            imageRow(desktop, "tab_roof", _("底栏顶图")),
            imageRow(desktop, "tab_selected", _("底栏选中格")),
            colorRow(desktop, "tab_halo", _("选中光环")),
            gapRow(desktop, "tab_pad", _("内部边距"), 80),
        } },
        { title = _("阅读"), icon = "menu_book", hint = _("翻页"), rows = {
            imageRow(desktop, "pager_prev", _("上一页")),
            imageRow(desktop, "pager_prev_off", _("上一页禁用")),
            imageRow(desktop, "pager_next", _("下一页")),
            imageRow(desktop, "pager_next_off", _("下一页禁用")),
        } },
        { title = _("配色"), icon = "palette", hint = _("白天色，没设的沿用当前界面风格"), rows = paletteRows(desktop, false) },
        { title = _("夜间配色"), icon = "dark_mode", hint = _("夜间覆盖白天色，含强调色（即夜间主题色）；没写的沿用白天色"), rows = paletteRows(desktop, true) },
        { title = _("开关"), icon = "toggle_on", hint = _("胶囊、滑块、勾选和描边"), rows = toggles },
    }
end

--- 「控件」下面的五个标题。点一行才打开那一组的设置。
---@param desktop table|nil
---@return function[]
function M.rows(desktop)
    local Overlay = require("desktop.pages.setting.overlay")
    local groups = sections(desktop)
    local rows = {}
    for i, section in ipairs(groups) do
        local index, icon, title, hint = i, section.icon, section.title, section.hint
        rows[i] = function(iw)
            return Row.widget({
                width = iw, icon = icon, title = title, subtitle = hint, chevron = true,
                callback = function()
                    local fresh = sections(desktop)[index]
                    Overlay.push(desktop, {
                        title = fresh.title,
                        sections = function()
                            return { { title = fresh.title, rows = fresh.rows } }
                        end,
                    })
                end,
            })
        end
    end
    return rows
end

return M
