--[[--
主题部件列表：照底栏图标页——Row + 实时缩略图 + 右侧横排操作图标。
不再铺图片网格。

@module moonbeautify.ui.theme_cards
--]]

local lfs = require("libs/libkoreader-lfs")
local Image = require("utils.image")
local Row = require("ui.themes.widgets.row")
local Button = require("ui.themes.widgets.button")
local ImageWidget = require("ui.themes.widgets.image")
local Icon = require("ui.themes.widgets.icon")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local UITheme = require("ui.themes")
local Pick = require("moonbeautify.core.pick")
local Parts = require("moonbeautify.themes.parts")
local _ = require("moonbeautify.l10n")
local T = require("ffi/util").template
local Store = require("moonbeautify.core.store")
local Theme = require("moonbeautify.themes.theme")
local Common = require("moonbeautify.ui.common")
local repaint, pickPath, componentList, toast, refreshOverlay =
    Common.repaint, Common.pickPath, Common.componentList, Common.toast, Common.refreshOverlay

local M = {}

local SLOT_PREFIX = {
    badge1 = "badge_", badge2 = "badge2_", badge3 = "badge3_", badge4 = "badge4_",
    frame1 = "frame_", frame2 = "frame2_",
}

--- 同底栏：36px ghost 图标按钮
local function smallButton(icon, enabled, callback)
    local size = UITheme.px(36)
    return Button:new{
        icon = icon, variant = "ghost", width = size, height = size,
        enabled = enabled ~= false, callback = callback,
    }
end

local function partActive(part)
    local conf = Store.conf()
    return conf.theme_parts and conf.theme_parts[part.slot] == part.id
end

local function togglePart(desktop, part)
    local active = partActive(part)
    local ok, err = Theme.applyPart(part.theme, part.slot, not active)
    if ok then
        refreshOverlay(desktop)
        repaint(desktop)
        toast(active and _("已停用部件") or _("已启用部件"))
    else
        toast(T(_("操作失败：%1"), err or ""))
    end
end

local function deletePart(desktop, part)
    require("ui.themes.widgets.confirm"):new{
        text = T(_("删除部件「%1」？"), _(part.name or part.slot)),
        ok_text = _("删除"),
        ok_callback = function()
            local ok, err = Theme.deletePart(part.theme, part.slot)
            if ok then
                refreshOverlay(desktop)
                repaint(desktop)
                toast(_("已删除部件"))
            else
                toast(T(_("删除失败：%1"), err or ""))
            end
        end,
    }:show()
end

local function copyPart(desktop, part)
    local PartCopy = require("moonbeautify.themes.part_copy")
    local imageCount = #PartCopy.images(part.conf)
    if imageCount == 0 then
        toast(_("没有可复制的图片"))
        return
    end
    pickPath(desktop, nil, false, function(dir)
        local newConf, files, failed = PartCopy.copyTo(part.conf, dir)
        if #files == 0 then
            toast(failed > 0 and _("复制失败，请检查目标文件夹是否可写")
                or _("没有可复制的图片"))
            return
        end
        PartCopy.apply(part, newConf)
        local ok, err = Theme.updatePartConf(part.theme, part.slot, newConf)
        repaint(desktop)
        refreshOverlay(desktop)
        if not ok then
            toast(T(_("图片已复制，但主题存档没改成：%1"), err or ""), 5)
        elseif failed > 0 then
            toast(T(_("已复制 %1 项，%2 项失败（保留原路径）"),
                tostring(#files), tostring(failed)), 5)
        else
            toast(T(_("已复制 %1 项图片到 %2，之后可以删除原主题包"),
                tostring(#files), dir), 5)
        end
    end)
end

local function resolveCardAsset(raw, theme)
    if type(raw) ~= "string" or raw == "" then return nil end
    if raw:sub(1, 8) == "@assets/" then
        local dir = Theme.dir(theme)
        if not dir then return nil end
        return dir .. "/assets/" .. raw:sub(9)
    end
    return raw
end

--- 收集一个部件里的全部图片：单图直接列，文件夹展开成多张
local function collectPartImages(part)
    local out, seen = {}, {}
    local function add(path)
        if not path or seen[path] then return end
        local mode = lfs.attributes(path, "mode")
        if mode == "file" then
            if Image.suffix(path) then
                seen[path] = true
                out[#out + 1] = path
            end
        elseif mode == "directory" then
            seen[path] = true
            for _i, p in ipairs(Pick.listImages(path)) do
                if not seen[p] then seen[p] = true; out[#out + 1] = p end
            end
        end
    end
    local function walk(v)
        if type(v) == "string" then
            add(resolveCardAsset(v, part.theme))
        elseif type(v) == "table" then
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            for _i, k in ipairs(keys) do walk(v[k]) end
        end
    end
    walk(part.conf)
    return out
end

--- 预览时临时用部件 conf 喂给 View/Frame
local function withConf(conf, fn)
    local real = Store.conf
    Store.conf = function() return conf end
    local ok, result = pcall(fn)
    Store.conf = real
    return ok, result
end

--- 左侧实时预览控件（吧唧/相框真渲染；其余首图或类型图标）
local function liveThumb(part, side)
    local conf = type(part.conf) == "table" and part.conf or {}
    local prefix = SLOT_PREFIX[part.slot]
    if part.type == "badge" and prefix then
        local ok, w = withConf(conf, function()
            return require("moonbeautify.widgets.view").badge(side, side, prefix)
        end)
        if ok and w then return w end
    elseif part.type == "frame" and prefix then
        local fh = math.max(1, math.floor(side * 0.75))
        local ok, w = withConf(conf, function()
            return require("moonbeautify.widgets.frame").build(side, fh, prefix)
        end)
        if ok and w then return w end
    end
    local imgs = collectPartImages(part)
    if imgs[1] then
        return ImageWidget.widget{
            src = imgs[1], width = side, height = side,
            style = { border = 0, shadow = 0 }, alpha = true, stretch = true,
        }
    end
    if part.type == "icons" and type(conf.tab_icons) == "table" then
        for _k, path in pairs(conf.tab_icons) do
            if type(path) == "string" and path ~= "" then
                return ImageWidget.widget{
                    src = path, width = side, height = side,
                    style = { border = 0, shadow = 0 }, alpha = true, stretch = true,
                }
            end
        end
    end
    return Icon.widget{
        name = Parts.TYPE_ICON[part.type] or Parts.TYPE_ICON[part.group] or "palette",
        size = UITheme.current().control.icon,
        color = UITheme.color(UITheme.chrome()),
    }
end

--- 单个部件一行：照底栏——左预览、中文案、右启用/删除；长按复制图片
---@param is_last boolean 兼容旧调用，忽略（Row 自带分隔线）
local function partImagesRow(desktop, part, width, typeKey, _is_last)
    local Geom = require("ui/geometry")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local Text = require("ui.themes.widgets.text")
    local Box = require("ui.themes.widgets.box")
    local Tap = require("ui.themes.widgets.tap")
    local Blitbuffer = require("ffi/blitbuffer")
    local LineWidget = require("ui/widget/linewidget")

    local t = UITheme.current()
    local active = partActive(part)
    local pad = UITheme.px(t.space.md)
    local gap = UITheme.px(t.space.sm)
    local side = (typeKey == "wallpaper" or typeKey == "lockscreen" or typeKey == "ime")
        and UITheme.px(72) or UITheme.px(48)
    local thumb = liveThumb(part, side)

    local btn_gap = UITheme.px(4)
    local actions = HorizontalGroup:new{ align = "center" }
    if desktop then
        actions[#actions + 1] = smallButton(
            active and "toggle_on" or "toggle_off", true,
            function() togglePart(desktop, part) end)
        actions[#actions + 1] = HorizontalSpan:new{ width = btn_gap }
        actions[#actions + 1] = smallButton("delete", true, function()
            deletePart(desktop, part)
        end)
    end
    local actions_w = actions:getSize().w
    local mid_w = math.max(1, width - pad * 2 - side - gap - actions_w - gap)

    local title = _(part.name or part.label or part.slot or part.type)
    local mid = VerticalGroup:new{ align = "left" }
    mid[#mid + 1] = Text.line("body", title, { width = mid_w })
    mid[#mid + 1] = Text.line("caption", active and _("已启用") or _("未启用"), {
        width = mid_w, color = active and t.color.accent or t.color.muted,
    })

    local row_h = math.max(side, mid:getSize().h, actions:getSize().h)
    local content = HorizontalGroup:new{ align = "center" }
    content[#content + 1] = CenterContainer:new{
        dimen = Geom:new{ w = side, h = row_h }, thumb,
    }
    content[#content + 1] = HorizontalSpan:new{ width = gap }
    content[#content + 1] = LeftContainer:new{
        dimen = Geom:new{ w = mid_w, h = row_h }, mid,
    }
    content[#content + 1] = HorizontalSpan:new{ width = gap }
    content[#content + 1] = RightContainer:new{
        dimen = Geom:new{ w = actions_w, h = row_h }, actions,
    }

    local body = Box:new{
        style = { bg = nil, border = 0 },
        width = width,
        padding = pad,
        content,
    }
    local divider = math.max(1, UITheme.px(t.row.divider))
    local group = VerticalGroup:new{
        align = "left",
        body,
        LineWidget:new{
            background = Blitbuffer.Color8(t.color.rule),
            dimen = Geom:new{ w = width, h = divider },
        },
    }
    if desktop then
        return Tap.wrap(group, nil, function() copyPart(desktop, part) end)
    end
    return group
end

--- 并排关系去重用的稳定键
local function relationKey(row)
    local ids = {}
    for _i, id in ipairs(type(row) == "table" and row or {}) do
        if id ~= nil and id ~= "" then ids[#ids + 1] = tostring(id) end
    end
    table.sort(ids)
    return table.concat(ids, "|")
end

--- 从部件槽位还原组件 id（comp_clock → clock）
local function partCompId(part)
    return type(part.slot) == "string" and part.slot:match("^comp_(.+)$") or nil
end

--- 并排成员显示名：系统组件用官方名称，合成组件用部件名兜底
local function relationLabels(parts)
    local labels = {}
    for _i, comp in ipairs(componentList()) do
        labels[comp.id] = comp.label or comp.id
    end
    for _i, part in ipairs(parts) do
        local id = partCompId(part)
        if id and not labels[id] then labels[id] = _(part.name or part.label or id) end
    end
    return labels
end

local function relationText(row, labels)
    local names = {}
    for _i, id in ipairs(row or {}) do
        names[#names + 1] = labels[tostring(id)] or tostring(id)
    end
    return table.concat(names, " + ")
end

--- 并排组合单独成行：图标、编号、成员名，右侧启用/删除
local function relationRow(desktop, info, width, labels, index, _is_last)
    local gap = UITheme.px(4)
    local active = partActive(info.part)
    local actions = HorizontalGroup:new{ align = "center" }
    if desktop then
        actions[#actions + 1] = smallButton(
            active and "toggle_on" or "toggle_off", true,
            function() togglePart(desktop, info.part) end)
        actions[#actions + 1] = HorizontalSpan:new{ width = gap }
        actions[#actions + 1] = smallButton("delete", true, function()
            deletePart(desktop, info.part)
        end)
    end
    return Row.widget({
        width = width,
        icon = "view_column",
        title = T(_("并排组合 %1"), tostring(index)),
        subtitle = relationText(info.row, labels),
        chevron = false,
        status = actions,
        status_on = active,
    })
end

--- 部件按来源主题分组。
--- 组件页每个主题只保留主题标题：先列有图片的组件，再列并排组合关系。
local function appendCardGrid(desktop, parts, typeKey)
    local groups = {}
    for _i, part in ipairs(parts) do
        local src = part.theme or _("未知主题")
        if not groups[src] then groups[src] = {} end
        groups[src][#groups[src] + 1] = part
    end
    local names = {}
    for n in pairs(groups) do names[#names + 1] = n end
    table.sort(names)
    if #names == 0 then
        return { { title = _("部件"), rows = { function(iw)
            return Row.widget({ width = iw, icon = "palette", chevron = false,
                title = _("还没有部件"), subtitle = _("先保存一套主题，或用电脑远程管理上传") })
        end } } }
    end
    local sections = {}
    for _i, name in ipairs(names) do
        local group = groups[name]
        if typeKey == "component" then
            local images, relations, seen = {}, {}, {}
            local labels = relationLabels(group)
            for _i, part in ipairs(group) do
                if #collectPartImages(part) > 0 then
                    images[#images + 1] = part
                end
                for _i, row in ipairs(type(part.conf) == "table" and type(part.conf.rows) == "table"
                        and part.conf.rows or {}) do
                    local key = relationKey(row)
                    if key ~= "" and not seen[key] then
                        seen[key] = true
                        relations[#relations + 1] = { part = part, row = row, text = relationText(row, labels) }
                    end
                end
            end
            table.sort(relations, function(a, b) return a.text < b.text end)
            local total = #images + #relations
            local rows = {}
            for _i, part in ipairs(images) do
                local last = _i == total
                rows[#rows + 1] = function(iw)
                    return partImagesRow(desktop, part, iw, typeKey, last)
                end
            end
            for _i, info in ipairs(relations) do
                local last = (#images + _i) == total
                rows[#rows + 1] = function(iw)
                    return relationRow(desktop, info, iw, labels, _i, last)
                end
            end
            if #rows > 0 then
                sections[#sections + 1] = {
                    title = name, rows = rows, title_style = "body", title_bold = true,
                }
            end
        else
            local rows = {}
            for _i, part in ipairs(group) do
                rows[#rows + 1] = function(iw)
                    return partImagesRow(desktop, part, iw, typeKey, _i == #group)
                end
            end
            sections[#sections + 1] = {
                title = name, rows = rows, title_style = "body", title_bold = true,
            }
        end
    end
    return sections
end

M.collectPartImages = collectPartImages
M.partImagesRow = partImagesRow
M.appendCardGrid = appendCardGrid

return M
