--[[--
主题页：保存（名字/作者/版本）、混搭、全局应用。
全局应用列表交互照底栏图标页：Row + 右侧横排 36px ghost 图标按钮。

@module moonbeautify.ui.theme_page
--]]

local lfs = require("libs/libkoreader-lfs")
local UIManager = require("ui/uimanager")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local Row = require("ui.themes.widgets.row")
local Input = require("ui.themes.widgets.input")
local Button = require("ui.themes.widgets.button")
local Overlay = require("desktop.pages.setting.overlay")
local UITheme = require("ui.themes")
local _ = require("moonbeautify.l10n")
local T = require("ffi/util").template
local Store = require("moonbeautify.core.store")
local Theme = require("moonbeautify.themes.theme")
local Parts = require("moonbeautify.themes.parts")
local Common = require("moonbeautify.ui.common")
local repaint, toast, refreshOverlay = Common.repaint, Common.toast, Common.refreshOverlay
local Cards = require("moonbeautify.ui.theme_cards")
local appendCardGrid = Cards.appendCardGrid
local Preview = require("moonbeautify.ui.theme_preview")

local M = {}

local themeTypePartsPage -- 二级页面前置声明

local function confirm(opts)
    require("ui.themes.widgets.confirm"):new(opts):show()
end

--- 同名先确认覆盖；用了自定义界面字体再问要不要一起存，最后落盘。
--- 字体市场里有的字体只记名字和 uid，没有的才把文件放进主题
local function commitSave(desktop, safe, meta)
    local function write(with_font, remote)
        meta.font = with_font
        meta.font_remote = remote
        local ok, dir_or_err = Theme.save(safe, meta)
        if ok then
            refreshOverlay(desktop)
            toast(T(_("已保存为主题：%1（未应用）"), safe))
        else
            toast(T(_("保存失败：%1"), dir_or_err or ""))
        end
    end
    local function askFont()
        local FontPart = require("moonbeautify.themes.font_part")
        local font = FontPart.capture()
        if not FontPart.shareable(font) then return write(false) end
        local label = font.ui_font_name ~= "" and font.ui_font_name or font.ui_font
        if label == "" then label = _("加粗") end
        FontPart.findOnline(font.ui_font, nil, function(remote)
            local size = not remote and font.font_file and lfs.attributes(font.font_file, "size")
            local text = T(_("界面字体「%1」要一起存进主题吗？"), label)
            if remote then
                text = T(_("界面字体「%1」要记进主题吗？字体市场里有这款，主题只记名字，别人应用时会提示下载。"), label)
            elseif size then
                text = T(_("界面字体「%1」要一起存进主题吗？字体文件 %2 MB，会随主题分享。"),
                    label, string.format("%.1f", size / 1048576))
            end
            confirm{
                text = text,
                ok_text = _("一起保存"),
                extra_text = _("不带字体"),
                ok_callback = function() write(true, remote) end,
                extra_callback = function() write(false) end,
            }
        end)
    end
    if lfs.attributes(Theme.root() .. "/" .. safe, "mode") ~= "directory" then return askFont() end
    confirm{
        text = T(_("主题「%1」已存在，保存会覆盖原来的存档和图片。"), safe),
        ok_text = _("覆盖"),
        ok_callback = askFont,
    }
end

--- 保存当前配置为主题：名字（预填上一个主题）+ 作者（记住）+ 版本号
---@param desktop table|nil
local function themeSave(desktop)
    local conf = Store.conf()
    local remembered = type(conf.theme_author) == "string" and conf.theme_author or ""
    local last = conf.theme_last_name or conf.active_theme
    if type(last) ~= "string" then last = "" end
    local dialog = Input:new{
        title = _("保存为主题"),
        fields = {
            { label = _("主题名字"), text = last, hint = _("同名会覆盖") },
            { label = _("作者"), text = remembered, hint = _("会记住，下次自动填") },
            { label = _("版本号"), text = "1.0.0", hint = _("例如 1.0.0") },
        },
        ok_text = _("保存"),
        validate = function(name, author, pack_version)
            if not Theme.sanitize(name) then
                toast(_("名字不能为空"))
                return false
            end
            if type(author) ~= "string" or author:match("^%s*$") then
                toast(_("作者不能为空"))
                return false
            end
            if type(pack_version) ~= "string" or pack_version:match("^%s*$") then
                toast(_("版本号不能为空"))
                return false
            end
            return true
        end,
        callback = function(name, author, pack_version)
            commitSave(desktop, Theme.sanitize(name), { author = author, pack_version = pack_version })
        end,
    }
    local deferred = false
    if UIManager.nextTick then
        deferred = pcall(function()
            UIManager:nextTick(function() dialog:show() end)
        end)
    end
    if not deferred then dialog:show() end
end

local function typeGridRow(desktop, width, rowTypes)
    local gap = UITheme.px(UITheme.current().space.sm)
    local cell_w = math.floor((width - gap) / 2)
    local row = HorizontalGroup:new{}
    local function addCell(item, index)
        if not item then return end
        if index > 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
        row[#row + 1] = Row.widget({
            width = cell_w,
            icon = Parts.TYPE_ICON[item.key] or "palette",
            title = item.label or item.key,
            subtitle = T(_("%1 个部件"), tostring(item.count)),
            chevron = true,
            callback = function()
                Overlay.push(desktop, themeTypePartsPage(desktop, item.key, item.label))
            end,
        })
    end
    addCell(rowTypes[1], 1)
    addCell(rowTypes[2], 2)
    return row
end

local function groupCaption(groups)
    local labels = {}
    for _i, key in ipairs(groups or {}) do
        labels[#labels + 1] = _(Parts.TYPE_LABEL[key] or key)
    end
    if #labels == 0 then return _("无组件美化") end
    return table.concat(labels, " · ")
end

--- 应用主题（有未保存修改时仍确认一次，避免静默覆盖）
local function applyTheme(desktop, name)
    local function apply()
        local ok, err = Theme.apply(name)
        if ok then
            refreshOverlay(desktop)
            repaint(desktop)
            toast(_("已使用该主题"))
        else
            toast(T(_("应用失败：%1"), err or ""))
        end
    end
    if not Theme.unsaved(name) then return apply() end
    require("ui.themes.widgets.confirm"):new{
        text = _("当前外观有没保存进主题的修改，应用后会被替换掉。想留着请先取消，用「当前配置保存为主题」另存一份。"),
        ok_text = _("仍然应用"),
        ok_callback = apply,
    }:show()
end

local function deleteTheme(desktop, name, active)
    if name == active then
        toast(_("应用中删除失败，请先应用其他主题"))
        return
    end
    require("ui.themes.widgets.confirm"):new{
        text = T(_("删除主题「%1」？存档和图片都会清掉。"), name),
        ok_text = _("删除"),
        ok_callback = function()
            local ok, err = Theme.delete(name)
            if ok then
                refreshOverlay(desktop)
                toast(_("已删除主题"))
            else
                toast(T(_("删除失败：%1"), err or _("主题目录删不掉")))
            end
        end,
    }:show()
end

--- 同底栏图标页：36px ghost 图标按钮，不可用时禁用
local function smallButton(icon, enabled, callback)
    local size = UITheme.px(36)
    return Button:new{
        icon = icon, variant = "ghost", width = size, height = size,
        enabled = enabled, callback = callback,
    }
end

--- 全局应用列表一行：照底栏设置——左封面、中文案、右横排图标按钮
local function themeCardRow(desktop, name, active, width)
    local meta = Theme.meta(name) or {
        name = name, author = "", pack_version = "", cover = nil, groups = {},
    }
    local applied = name == active
    local title = meta.name
    if applied then title = title .. " · " .. _("应用中") end
    local author_line = meta.author ~= "" and meta.author or _("未知作者")
    if meta.pack_version ~= "" then
        author_line = author_line .. " · v" .. meta.pack_version
    end
    local gap = UITheme.px(4)
    local opts = {
        width = width,
        chevron = false,
        title = title,
        subtitle = author_line .. " · " .. groupCaption(meta.groups),
        height = 64,
        status = HorizontalGroup:new{
            align = "center",
            smallButton("visibility", true, function()
                Overlay.push(desktop, Preview.page(desktop, name))
            end),
            HorizontalSpan:new{ width = gap },
            smallButton("check", not applied, function()
                applyTheme(desktop, name)
            end),
            HorizontalSpan:new{ width = gap },
            smallButton("delete", true, function()
                deleteTheme(desktop, name, active)
            end),
        },
    }
    if meta.cover then
        opts.image, opts.image_w, opts.image_h = meta.cover, 48, 48
    else
        opts.icon = "palette"
    end
    return Row.widget(opts)
end

--- 混搭：按部件类型浏览
local function mixPageTable(desktop)
    return {
        title = _("混搭"),
        sections = function()
            local counts = {}
            for _i, part in ipairs(Theme.allParts()) do
                local key = part.group or Parts.groupOfType(part.type)
                counts[key] = (counts[key] or 0) + 1
            end
            local types = {}
            for _i, key in ipairs({ "icons", "badge", "frame", "component", "wallpaper",
                                   "lockscreen", "chrome", "font", "ime" }) do
                types[#types + 1] = { key = key, label = _(Parts.TYPE_LABEL[key] or key),
                                      count = counts[key] or 0 }
            end
            local rows = {}
            for i = 1, #types, 2 do
                local pair = { types[i], types[i + 1] }
                rows[#rows + 1] = function(iw) return typeGridRow(desktop, iw, pair) end
            end
            return { { rows = rows } }
        end,
    }
end

themeTypePartsPage = function(desktop, typeKey, label)
    return {
        title = label or _(Parts.TYPE_LABEL[typeKey] or typeKey),
        sections = function()
            local parts = {}
            for _i, part in ipairs(Theme.allParts()) do
                local group = part.group or Parts.groupOfType(part.type)
                if group == typeKey then parts[#parts + 1] = part end
            end
            return appendCardGrid(desktop, parts, typeKey)
        end,
    }
end

--- 全局应用：封面卡片列表
local function globalPageTable(desktop)
    return {
        title = _("全局应用"),
        sections = function()
            local active = Store.conf().active_theme
            local rows = {}
            for _idx, name in ipairs(Theme.list()) do
                rows[#rows + 1] = function(iw)
                    return themeCardRow(desktop, name, active, iw)
                end
            end
            if #rows == 0 then
                rows[1] = function(iw)
                    return Row.widget({
                        width = iw, icon = "palette", chevron = false,
                        title = _("还没有主题"),
                        subtitle = _("先保存当前配置，或用电脑远程管理上传"),
                    })
                end
            end
            return { { rows = rows } }
        end,
    }
end

--- 主题主页
---@param desktop table|nil
---@return table page
local function themePageTable(desktop)
    return {
        title = _("主题"),
        sections = function()
            return {
                { title = _("保存主题"), rows = {
                    function(iw)
                        return Row.widget({
                            width = iw, icon = "save", chevron = true,
                            title = _("当前配置保存为主题"),
                            subtitle = _("填写名字、作者和版本号"),
                            callback = function() themeSave(desktop) end,
                        })
                    end,
                } },
                { title = _("主题使用"), rows = {
                    function(iw)
                        return Row.widget({
                            width = iw, icon = "dashboard_customize", chevron = true,
                            title = _("混搭"),
                            subtitle = _("按部件类型挑选，启用单个部件"),
                            callback = function() Overlay.push(desktop, mixPageTable(desktop)) end,
                        })
                    end,
                    function(iw)
                        return Row.widget({
                            width = iw, icon = "palette", chevron = true,
                            title = _("全局应用"),
                            subtitle = _("整套主题预览、应用或删除"),
                            callback = function() Overlay.push(desktop, globalPageTable(desktop)) end,
                        })
                    end,
                } },
                { title = _("调试"), rows = {
                    function(iw)
                        local on = Store.conf().debug_mode == true
                        return Row.widget({
                            width = iw, icon = "sync", chevron = false,
                            title = _("调试模式"),
                            subtitle = on and _("已开启：改动应用中主题的文件后自动重新应用")
                                or _("已关闭：开启后改主题文件会自动重新应用"),
                            callback = function()
                                Store.conf().debug_mode = (not on) or nil
                                Store.save()
                                if not on then Theme.watch() end
                                refreshOverlay(desktop)
                            end,
                        })
                    end,
                } },
            }
        end,
    }
end

M.pageTable = themePageTable

return M
