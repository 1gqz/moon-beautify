--[[--
外观组页拆出「美化」小节。条目仍挂 group=appearance，只改展示，
不碰月读 GROUP_FOLDERS（那是月读自己的表，插件不该改源码）。

@module moonbeautify.core.patches.appearance
--]]

local M = {}

function M.install()
    local Settings = require("desktop.pages.setting")
    if Settings._beautify_appearance then return end
    Settings._beautify_appearance = true

    local Overlay = require("desktop.pages.setting.overlay")
    local Row = require("ui.themes.widgets.row")
    local _ = require("moonbeautify.l10n")
    local PREFIX = "feature:ext.beautify"

    local function isBeautify(id)
        return type(id) == "string"
            and (id == PREFIX or id:sub(1, #PREFIX + 1) == PREFIX .. ":")
    end

    local function navRow(desktop, entry)
        return function(iw)
            return Row.widget({
                width = iw,
                kind = "nav",
                icon = entry.icon,
                title = entry.title,
                subtitle = entry.subtitle,
                status = entry.status,
                status_on = entry.status_on,
                callback = function() Overlay.push(desktop, entry.page) end,
            })
        end
    end

    local function rowsOf(desktop, entries)
        local rows = {}
        for _i, entry in ipairs(entries) do
            rows[#rows + 1] = entry.row or navRow(desktop, entry)
        end
        return rows
    end

    local orig = Settings.openGroup
    Settings.openGroup = function(desktop, group_id)
        if group_id ~= "appearance" then
            return orig(desktop, group_id)
        end
        local group
        for _i, g in ipairs(Settings.groups(desktop)) do
            if g.id == "appearance" then group = g break end
        end
        if not group or #group.entries == 0 then return false end

        local look, beautify = {}, {}
        for _i, entry in ipairs(group.entries) do
            if isBeautify(entry.id) then
                beautify[#beautify + 1] = entry
            else
                look[#look + 1] = entry
            end
        end
        -- 没装上本扩展条目时退回月读原样（单节列出）
        if #beautify == 0 then return orig(desktop, group_id) end

        Overlay.open(desktop, {
            id = "group:appearance",
            title = group.title,
            docs = require("utils.docs").group("appearance"),
            sections = function()
                local sections = {}
                if #look > 0 then
                    sections[#sections + 1] = { title = _("外观"), rows = rowsOf(desktop, look) }
                end
                sections[#sections + 1] = { title = _("美化"), rows = rowsOf(desktop, beautify) }
                return sections
            end,
        })
        return true
    end
end

return M
