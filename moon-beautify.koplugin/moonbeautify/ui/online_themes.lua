--[[--
在线主题页，对齐月读「在线字体」：分类页签、左上角刷新、点按下载。

已在本机的主题点按后可选预览、应用、重新下载或删除。下载走后台任务，可转后台。

@module moonbeautify.ui.online_themes
--]]

local NetworkMgr = require("ui/network/manager")
local List = require("ui.themes.widgets.list")
local ProgressDialog = require("ui.themes.widgets.progress_dialog")
local Overlay = require("desktop.pages.setting.overlay")
local _ = require("moonbeautify.l10n")
local T = require("ffi/util").template
local Store = require("moonbeautify.core.store")
local Theme = require("moonbeautify.themes.theme")
local Online = require("moonbeautify.themes.online")
local Common = require("moonbeautify.ui.common")
local toast = Common.toast

local M = {}

---@param item table
---@return string
local function subtitle(item)
    local author = item.author ~= "" and item.author or _("未知作者")
    if item.pack_version ~= "" then return author .. " · v" .. item.pack_version end
    return author
end

---@param item table
---@return string
local function statusText(item)
    local name = Online.installedName(item)
    if not name then return item.size_label or "" end
    if Online.hasUpdate(item, name) then return _("可更新") end
    if Store.conf().active_theme == name then return _("应用中") end
    return _("已下载")
end

---@param item table
---@return boolean
local function refuseTightMemory(item)
    local Mem = require("utils.mem")
    local ok, _err, detail = Mem.canAfford(tonumber(item.size) or 0)
    if ok then return false end
    Mem.promptInsufficient({
        what = _("下载主题"),
        needed = detail.needed,
        available = detail.available,
        id = item.uid,
        dest = item.name,
    })
    return true
end

---@param desktop table|nil
---@param item table
---@param on_updated fun()
local function downloadTheme(desktop, item, on_updated)
    if refuseTightMemory(item) then return end
    local total = tonumber(item.size) or 0
    require("workers.ui.task_dialog").start({
        key = "theme\0" .. item.uid,
        kind = "download",
        title = item.name,
        restartable = true,
        run = function(report, done)
            if total > 0 then report(nil, 0, total) end
            return Online.download(item, function(bytes)
                report(nil, bytes, total > 0 and total or nil)
            end, function(ok, detail)
                done({
                    ok = ok == true,
                    name = ok and detail or nil,
                    err = (not ok) and detail or nil,
                })
            end)
        end,
        on_done = function(result)
            if not result.ok then
                if require("utils.mem").isInsufficient(result.err) then
                    if not refuseTightMemory(item) then toast(_("主题下载失败")) end
                    return
                end
                toast(type(result.err) == "string" and result.err ~= "" and result.err or _("主题下载失败"))
                return
            end
            on_updated()
            toast(T(_("已下载到本机：%1"), result.name or item.name))
        end,
    })
end

---@param desktop table|nil
---@param name string
---@param on_updated fun()
local function applyTheme(desktop, name, on_updated)
    local function apply()
        local ok, err = Theme.apply(name)
        if not ok then
            toast(T(_("应用失败：%1"), err or ""))
            return
        end
        Common.repaint(desktop)
        on_updated(false)
        toast(_("已使用该主题"))
    end
    if not Theme.unsaved(name) then return apply() end
    require("ui.themes.widgets.confirm"):new{
        text = _("当前外观有没保存进主题的修改，应用后会被替换掉。想留着请先取消，用「当前配置保存为主题」另存一份。"),
        ok_text = _("仍然应用"),
        ok_callback = apply,
    }:show()
end

---@param desktop table|nil
---@param name string
---@param on_updated fun()
local function deleteTheme(desktop, name, on_updated)
    if Store.conf().active_theme == name then
        toast(_("应用中删除失败，请先应用其他主题"))
        return
    end
    require("ui.themes.widgets.confirm"):new{
        text = T(_("删除主题「%1」？存档和图片都会清掉。"), name),
        ok_text = _("删除"),
        ok_callback = function()
            local ok, err = Theme.delete(name)
            if not ok then
                if err == "beautify_in_use" then
                    toast(_("应用中删除失败，请先应用其他主题"))
                else
                    toast(T(_("删除失败：%1"), err or _("主题目录删不掉")))
                end
                return
            end
            on_updated()
            toast(_("已删除主题"))
        end,
    }:show()
end

---@param desktop table|nil
---@param item table
---@param name string
---@param on_updated fun()
local function askInstalled(desktop, item, name, on_updated)
    local items = {}
    if Online.hasUpdate(item, name) then
        items[#items + 1] = { text = T(_("更新到 v%1"), item.pack_version), callback = function()
            downloadTheme(desktop, item, on_updated)
        end }
    end
    items[#items + 1] =
        { text = _("预览"), callback = function()
            Overlay.push(desktop, require("moonbeautify.ui.theme_preview").page(desktop, name))
        end }
    if Store.conf().active_theme ~= name then
        items[#items + 1] = { text = _("应用"), callback = function()
            applyTheme(desktop, name, on_updated)
        end }
    end
    if not Online.hasUpdate(item, name) then
        items[#items + 1] = { text = _("重新下载"), callback = function()
            downloadTheme(desktop, item, on_updated)
        end }
    end
    items[#items + 1] = { text = _("删除"), callback = function()
        deleteTheme(desktop, name, on_updated)
    end }
    require("ui.themes.widgets.sheet"):new{ title = item.name, items = items }:show()
end

---@param desktop table|nil
---@param items table[]
local function show(desktop, items)
    local groups = Online.byCategory(items)
    local list
    local closed = false
    local overlay_changed = false
    local rowsFor

    local function refreshCurrent(changed)
        if changed ~= false and desktop then
            -- 列表仍开着时只记账；下载转后台、列表已关时则更新可见的设置页。
            if closed then Common.refreshOverlay(desktop) else overlay_changed = true end
        end
        if list and not closed then list:setItems(rowsFor(list.tabs.active)) end
    end

    rowsFor = function(cat_id)
        local rows = {}
        for _i, it in ipairs(groups[cat_id] or {}) do
            local entry = it
            local row = {
                text = entry.name,
                subtitle = subtitle(entry),
                image = entry.preview,
                image_w = 48,
                image_h = 48,
                mandatory = statusText(entry),
                keep_open = true,
                callback = function()
                    local installed = Online.installedName(entry)
                    if installed then
                        askInstalled(desktop, entry, installed, refreshCurrent)
                    else
                        downloadTheme(desktop, entry, refreshCurrent)
                    end
                end,
            }
            if not entry.preview then row.icon = "palette" end
            rows[#rows + 1] = row
        end
        if #rows == 0 then rows[1] = { text = _("暂无在线主题"), enabled = false } end
        return rows
    end

    local tabs = {}
    for _i, cat in ipairs(Online.CATEGORIES) do
        tabs[#tabs + 1] = { id = cat.id, text = cat.text, icon = cat.icon }
    end

    local function forceRefresh()
        NetworkMgr:runWhenConnected(function()
            local loading = ProgressDialog:new{
                title = _("在线主题"), text = _("正在刷新主题列表…"), dismissable = false,
            }
            loading:show()
            Online.list(function(fresh, err)
                loading:close()
                if not fresh then
                    toast(err or _("主题列表加载失败"))
                    return
                end
                groups = Online.byCategory(fresh)
                refreshCurrent(false)
                toast(_("主题列表已更新"))
            end, { force = true })
        end)
    end

    list = List:new{
        title = _("在线主题"),
        left_icon = "refresh",
        left_callback = forceRefresh,
        row_height = 64,
        items = rowsFor("all"),
        tabs = { tabs = tabs, active = "all", on_tab = rowsFor, place = "top" },
        close_callback = function()
            closed = true
            if overlay_changed then Common.refreshOverlay(desktop) end
        end,
    }
    list:show()
end

--- 打开在线主题。有缓存先出列表；没有就等这次拉取。
---@param desktop table|nil
function M.open(desktop)
    local loading = ProgressDialog:new{
        title = _("在线主题"), text = _("正在加载主题列表…"), dismissable = false,
    }
    loading:show()
    Online.list(function(items, err)
        loading:close()
        if not items then
            toast(err or _("主题列表加载失败"))
            return
        end
        show(desktop, items)
    end)
end

return M
