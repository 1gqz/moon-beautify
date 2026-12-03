--[[--
首页组件背景与顶层图。

Base.build / Base.refresh：按组件自己的配置套背景图（widget_bg[组件 id]）、叠顶层图（widget_lace[组件 id]）。
两者都按取景选区显示；不提供全组件通用背景/顶层图，组件尺寸不同会变形。

@module moonbeautify.core.patches.home
--]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local Store = require("moonbeautify.core.store")

local M = {}

--- 组件内容内边距：widget_pad.all 统一，组件自己的键覆盖（0 = 不收）
---@param conf table
---@param id string
---@return integer
local function padOf(conf, id)
    local map = conf.widget_pad
    if type(map) ~= "table" then return 0 end
    local own = map[id]
    local v = tonumber((own ~= nil) and own or map.all) or 0
    if v < 0 then v = 0 end
    if v > 24 then v = 24 end
    return math.floor(v)
end

--- 吧唧 / 相框有自己的设置入口，不参与通用组件背景、花边、内边距包裹。
---@param id string|nil
---@return boolean
local function isBadgeOrFrame(id)
    if type(id) ~= "string" then return false end
    local bare = id:match("ext%.beautify%.(.+)$") or id
    return bare:match("^badge%d*$") ~= nil or bare:match("^frame%d*$") ~= nil
end

--- 组件背景 + 花边包裹
---@param self table 组件实例（Base 子类）
---@param widget table 组件内容
---@return table
local function decorate(self, widget)
    if isBadgeOrFrame(self.id) then return widget end
    local ok, wrapped = pcall(function()
        local conf = Store.conf()
        -- 顶层图：逐组件设置（false/空串表示关）
        -- 值是字符串（旧格式，纯路径）或表 { src = 路径, focus = 取景选区 }
        -- 显示方式与组件背景一致：统一按取景选区，没设选区就按整图铺满。
        local lace, laceFocus
        local laceConf = conf.widget_lace
        if type(laceConf) == "table" then lace = laceConf[self.id] end
        if type(lace) == "table" then
            laceFocus = require("moonbeautify.widgets.view").focusOf(lace.focus)
            lace = lace.src
        end
        if type(lace) ~= "string" or lace == "" then
            lace = nil
        elseif not laceFocus then
            laceFocus = { x = 0, y = 0, w = 1, h = 1 }
        end
        local item = type(conf.widget_bg) == "table" and conf.widget_bg[self.id] or nil
        local hasBg = type(item) == "table" and type(item.src) == "string" and item.src ~= ""
        local bgAnchor = hasBg and { x = tonumber(item.ax) or 0.5, y = tonumber(item.ay) or 0.5 } or nil
        local bgFocus = hasBg and require("moonbeautify.widgets.view").focusOf(item.focus) or nil
        local pad = padOf(conf, self.id)
        if not hasBg and not lace and pad <= 0 then return nil end
        -- 有内边距时组件是按缩小尺寸建的（_beautify_full 记着整槽尺寸），居中放回去
        local dims = self._beautify_full
        local opts = self.opts or {}
        local w = (dims and dims.w) or opts.width or widget.dimen and widget.dimen.w
        local h = (dims and dims.h) or opts.height or widget.dimen and widget.dimen.h
        if not (w and h) then return nil end
        local inner = widget
        if dims and pad > 0 then
            inner = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, widget }
        end
        return require("moonbeautify.widgets.view").background(w, h,
            hasBg and item.src or nil, hasBg and (tonumber(item.veil) or 0) or 0, inner, lace,
            hasBg and item.fit or nil, bgAnchor, bgFocus, laceFocus)
    end)
    if ok and wrapped then return wrapped end
    return widget
end

function M.install()
    local Base = require("desktop.pages.home.base")
    if Base._beautify then return end
    Base._beautify = true

    if Store.conf().debug_mode then
        pcall(function() require("moonbeautify.themes.theme").watch() end)
    end

    local origBuild = Base.build
    Base.build = function(self, ctx, opts)
        pcall(function() require("moonbeautify.themes.theme").syncActive() end)
        -- 内边距：把组件按缩小后的宽高建出来，槽位本身保持原尺寸，
        -- decorate 里再居中放回去——背景 / 边框 / 花边仍铺满整槽。
        local build_opts = opts
        local pad = padOf(Store.conf(), self.id)
        local full
        if pad > 0 and opts and tonumber(opts.width) and tonumber(opts.height) then
            local w, h = math.floor(opts.width), math.floor(opts.height)
            full = { w = w, h = h }
            self._beautify_full = full
            build_opts = {}
            for k, v in pairs(opts) do build_opts[k] = v end
            build_opts.width = math.max(24, w - pad * 2)
            build_opts.height = math.max(24, h - pad * 2)
        else
            self._beautify_full = nil
        end
        local slot = origBuild(self, ctx, build_opts)
        if slot then
            if full and slot.dimen then
                slot.dimen.w, slot.dimen.h = full.w, full.h
            end
            if slot[1] then slot[1] = decorate(self, slot[1]) end
        end
        return slot
    end

    -- 整体替换 refresh：重建内容后重新套装饰
    Base.refresh = function(self)
        local slot = self.slot
        if not slot then return end
        local old = slot[1]
        slot[1] = decorate(self, self:createWidget())
        if old then old:free() end
        self:dirty()
    end
end

return M
