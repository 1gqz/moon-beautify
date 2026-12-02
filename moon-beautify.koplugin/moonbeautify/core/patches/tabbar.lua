--[[--
底栏图标：按配置 tab_icons[tab.id] 把格子的 icon 换成图片路径，tab_order 排顺序。
屋檐底栏（skin.tab == "roof"）不用圆章，留给线图标。

@module moonbeautify.core.patches.tabbar
--]]

local Store = require("moonbeautify.core.store")

local M = {}

function M.install()
    local Tabbar = require("ui.themes.widgets.tabbar")
    if Tabbar._beautify then return end
    Tabbar._beautify = true
    local orig = Tabbar.widget
    Tabbar.widget = function(opts)
        local ok, tabs = pcall(function()
            local conf = Store.conf()
            -- 屋檐底栏用线图标。圆章是另一套图标，塞进角花格里对不上设计稿。
            local skin = Store.skin()
            if type(skin) == "table" and skin.tab == "roof" then return nil end
            local map = conf.tab_icons
            if type(map) ~= "table" or type(opts.tabs) ~= "table" then return nil end
            local copy, changed = {}, false
            for i, tab in ipairs(opts.tabs) do
                local path = map[tab.id]
                if path == nil and tab.owner then path = map[tab.owner] end
                if type(path) == "string" and path ~= "" then
                    local cell = {}
                    for k, v in pairs(tab) do cell[k] = v end
                    -- 月读原生长按换的 icon_file 优先级高于 icon，主题图要盖过它
                    cell.icon, cell.icon_file = path, nil
                    copy[i] = cell
                    changed = true
                else
                    copy[i] = tab
                end
            end
            return changed and copy or nil
        end)
        if ok and tabs then opts.tabs = tabs end
        -- 图标顺序：tab_order 里配置了的格子按用户顺序排，没配置的（扩展格子等）保持原顺序跟在后面
        local okr, ordered = pcall(function()
            local order = Store.conf().tab_order
            if type(order) ~= "table" or #order == 0 or type(opts.tabs) ~= "table" or #opts.tabs < 2 then
                return nil
            end
            local rank = {}
            for i, id in ipairs(order) do
                if type(id) == "string" and rank[id] == nil then rank[id] = i end
            end
            local idx, copy = {}, {}
            for i, tab in ipairs(opts.tabs) do
                idx[tab] = i
                copy[i] = tab
            end
            table.sort(copy, function(a, b)
                local ra, rb = rank[a.id], rank[b.id]
                if ra and rb then
                    if ra ~= rb then return ra < rb end
                    return idx[a] < idx[b]
                end
                if ra then return true end
                if rb then return false end
                return idx[a] < idx[b]
            end)
            for i, tab in ipairs(copy) do
                if tab ~= opts.tabs[i] then return copy end
            end
            return nil
        end)
        if okr and ordered then opts.tabs = ordered end
        return orig(opts)
    end
end

return M
