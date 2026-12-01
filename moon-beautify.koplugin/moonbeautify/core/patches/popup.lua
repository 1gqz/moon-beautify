--[[--
设置弹窗离屏幕上沿、下沿的距离，以及全屏列表的内容内边距。

ext.beautify.skin.popup_top / popup_bottom，物理像素。0 或没写就是原来的居中。
两个距离都算上之后，弹窗放进剩下的区域：装得下就在这块里居中，装不下就贴着
顶部和底部，多出来的行不画。上滑看下面的行，滑回顶之后再下滑才关窗。
只动设置弹窗，不管确认框和输入框。

dialog_pad 同样是物理像素。全屏页（列表、文本查看、图标选择、出错页、主题组件演示）
铺了相框壁纸时，四边各收进这么多，标题和正文落在框内。0 或没写不收。居中小弹窗不动。

@module moonbeautify.core.patches.popup
--]]

local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")

local M = {}

local function skin()
    local ok, conf = pcall(function()
        return require("moonbeautify.core.store").conf()
    end)
    local value = ok and type(conf) == "table" and conf.skin or nil
    if type(value) ~= "table" then return nil end
    return value
end

--- 物理像素，非法或负数当 0。
---@param key string
---@return number
local function gap(key)
    local value = skin()
    local n = value and tonumber(value[key]) or 0
    if n ~= n or n <= 0 then return 0 end
    return math.floor(n)
end

--- 顶、底都要留，又不能把弹窗挤成一条。挤不下时从底再从顶往回收。
---@param screen_h number
---@return number top
---@return number bottom
local function gaps(screen_h)
    local top, bottom = gap("popup_top"), gap("popup_bottom")
    local min_band = 160
    local over = top + bottom - (screen_h - min_band)
    if over > 0 then
        local cut = math.min(bottom, over)
        bottom = bottom - cut
        top = math.max(0, top - (over - cut))
    end
    return top, bottom
end

--- 看不见的行挪到屏外。尺寸是创建时定的，paintTo 只改坐标，不能把高度写成 0。
---@param widget table
local function hide(widget)
    local dimen = widget.dimen
    if dimen then
        dimen.x = -10000
        dimen.y = -10000
    end
    for _i, child in ipairs(widget) do
        if type(child) == "table" then hide(child) end
    end
end

--- 只画落在 [top, limit] 里的整行。最高的那一组是正文，scroll 只推它。
---@param group table
---@param dest table
---@param cx number
---@param cy number
---@param top number
---@param limit number
---@param scroll_body table|nil
---@param scroll number
---@param size_of function
local function paint_group(group, dest, cx, cy, top, limit, scroll_body, scroll, size_of)
    local full = size_of(group)
    local shift = group == scroll_body and scroll or 0
    local clip_top = math.max(cy, top)
    for i, widget in ipairs(group) do
        local off = group._offsets[i]
        if not off then break end
        local wy = cy + off.y - shift
        local wh = widget.getSize and widget:getSize().h or 0
        local wx = cx
        if group.align == "center" then
            wx = cx + math.floor((full.w - off.x) / 2)
        elseif group.align == "right" then
            wx = cx + full.w - off.x
        end
        local inside = wy >= clip_top and wy + wh <= limit
        if wy + wh <= clip_top or wy >= limit then
            hide(widget)
        elseif widget._offsets and not inside then
            paint_group(widget, dest, wx, wy, clip_top, limit, scroll_body, scroll, widget.getSize)
        elseif inside then
            widget:paintTo(dest, wx, wy)
        else
            hide(widget)
        end
    end
end

local function hook_box()
    local Box = require("ui.themes.widgets.box")
    if Box._popup_inset then return end
    Box._popup_inset = true
    local orig = Box.paintTo
    Box.paintTo = function(self, bb, x, y)
        local band = self._popup_band
        local child = self[1]
        if type(band) ~= "number" or not child or not child.getSize then
            return orig(self, bb, x, y)
        end
        local shadow = self.shadow or 0
        local pad = self.padding or 0
        local box_h = band - shadow
        local inner = box_h - pad * 2
        local real_get = child.getSize
        local full = real_get(child)
        if inner < 40 or full.h <= inner then
            self._popup_band = nil
            return orig(self, bb, x, y)
        end
        self.box_h = box_h
        self.dimen.h = band
        local real_paint = child.paintTo
        child.getSize = function(c)
            local size = real_get(c)
            return { w = size.w, h = inner }
        end
        child.paintTo = function(c, dest, cx, cy)
            paint_group(c, dest, cx, cy, cy, cy + inner,
                self._popup_body, self._popup_scroll or 0, real_get)
        end
        local ok, err = pcall(orig, self, bb, x, y)
        child.getSize = real_get
        child.paintTo = real_paint
        self.box_h = box_h
        self.dimen.h = band
        if not ok then error(err, 0) end
    end
end

--- 正文比窗口高时，记下能滚多少。滚动量记在弹窗上，重建后面板是新的。
---@param self table
---@param panel table
---@param band number
local function remember_scroll(self, panel, band)
    local group = panel[1]
    local shadow = panel.shadow or 0
    local pad = panel.padding or 0
    local inner = band - shadow - pad * 2
    local body, body_h, others = nil, 0, 0
    if group then
        for _i, widget in ipairs(group) do
            local wh = widget.getSize and widget:getSize().h or 0
            if wh > body_h then
                if body then others = others + body_h end
                body, body_h = widget, wh
            else
                others = others + wh
            end
        end
    end
    local room = inner - others
    local overflow = math.max(0, body_h - room)
    local scroll = math.min(self._popup_scroll or 0, overflow)
    self._popup_scroll = scroll
    panel._popup_body = body
    panel._popup_scroll = scroll
    panel._popup_overflow = overflow
    if overflow > 0 and not self.ges_events.SwipeModal and not self.ges_events.PopupScroll then
        self.ges_events.PopupScroll = {
            GestureRange:new{ ges = "swipe", range = self.dimen },
        }
    end
end

--- 上滑看下面，下滑看上面。滑到顶之后的下滑留给关窗。
---@param self table
---@param direction string
---@return boolean
local function nudge(self, direction)
    local panel = self[1]
    local overflow = panel and panel._popup_overflow or 0
    if not panel or overflow <= 0 then return false end
    local y = self._popup_scroll or 0
    local step = math.max(40, math.floor((panel._popup_band or 200) * 0.35))
    local next_y = y
    if direction == "north" and y < overflow then
        next_y = math.min(overflow, y + step)
    elseif direction == "south" and y > 0 then
        next_y = math.max(0, y - step)
    end
    if next_y == y then return false end
    self._popup_scroll = next_y
    panel._popup_scroll = next_y
    UIManager:setDirty(self, "ui")
    return true
end

local function place(self)
    local panel = self[1]
    if not panel then return end
    local screen_h = self.dimen and self.dimen.h or 0
    if screen_h < 1 then return end
    local top, bottom = gaps(screen_h)
    if top == 0 and bottom == 0 then
        panel._popup_band = nil
        return
    end
    local band = screen_h - top - bottom
    local size = panel:getSize()
    local h = size.h or 0
    if h > band then
        panel._popup_band = band
        self.panel_y = top
        remember_scroll(self, panel, band)
    else
        panel._popup_band = nil
        self._popup_scroll = 0
        self.panel_y = top + math.floor((band - h) / 2)
    end
end

local function hook_settings()
    local Settings = require("ui.themes.widgets.settings")
    if Settings._popup_inset then return end
    Settings._popup_inset = true
    local orig = Settings.updateView
    function Settings:updateView()
        orig(self)
        place(self)
    end
    local orig_swipe = Settings.onSwipeModal
    function Settings:onSwipeModal(arg, ges)
        if nudge(self, ges.direction) then return true end
        if orig_swipe then return orig_swipe(self, arg, ges) end
    end
    function Settings:onPopupScroll(_arg, ges)
        return nudge(self, ges.direction)
    end
end

--- 全屏列表四边收进 dialog_pad。点按区仍是整屏，收的是内容。
---@param self table
---@return number|nil pad
---@return number|nil full_w
---@return number|nil full_h
local function begin_pad(self)
    -- 出错页的 covers_fullscreen 要等 init 第一行才写上，全屏标记本身已经在。
    if self.centered or not (self.covers_fullscreen or self.fullscreen == true) then return nil end
    local dimen = self.dimen
    if not dimen or dimen.w < 1 or dimen.h < 1 then return nil end
    local n = gap("dialog_pad")
    if n <= 0 then return nil end
    local max_pad = math.floor(math.min(dimen.w, dimen.h) / 2) - 40
    if max_pad < 1 then return nil end
    n = math.min(n, max_pad)
    local w, h = dimen.w, dimen.h
    dimen.w = w - n * 2
    dimen.h = h - n * 2
    return n, w, h
end

--- 布局按收进去的尺寸算完，再把这块内容放回整屏面板的正中。
---@param self table
---@param _pad number
---@param w number
---@param h number
---@param ok boolean
---@param err any
local function end_pad(self, _pad, w, h, ok, err)
    self.dimen.w, self.dimen.h = w, h
    if not ok then error(err, 0) end
    local inner = self[1]
    if not inner then return end
    -- 内容已经按收进去的尺寸排好。外框保持整屏，点相框边缘不会被当成点到外面关掉。
    -- Box 把更小的子件居中，四边正好各是 pad。
    self[1] = require("ui.themes.widgets.box"):new{
        style = { bg = require("ui.themes").current().color.page },
        width = w,
        height = h,
        inner,
    }
    self.panel_x, self.panel_y = 0, 0
    self._focus_dirty = true
end

--- 文本查看 / 图标选择的实例内边距。定义在下面，这里先占位，避免钩子读到全局。
local arm_page_pad

--- 主题组件演示的全屏页自己排版，不走列表。body 是构建函数的只有这一页。
local function hook_gallery()
    local Modal = require("ui.themes.widgets.modal")
    if Modal._gallery_pad then return end
    Modal._gallery_pad = true
    local orig = Modal.init
    function Modal:init(...)
        orig(self, ...)
        arm_page_pad(self)
        if self._gallery_wrapped or type(self.body) ~= "function" or not self.covers_fullscreen then
            return
        end
        local rebuild = self.rebuild
        if type(rebuild) ~= "function" then return end
        self._gallery_wrapped = true
        function self:rebuild(...)
            if self._in_frame_pad then return rebuild(self, ...) end
            local pad, w, h = begin_pad(self)
            if not pad then return rebuild(self, ...) end
            self._in_frame_pad = true
            local ok, err = pcall(rebuild, self, ...)
            self._in_frame_pad = nil
            end_pad(self, pad, w, h, ok, err)
        end
    end
end

local function hook_list()
    local List = require("ui.themes.widgets.list")
    if List._frame_pad then return end
    List._frame_pad = true
    local orig_update = List.updateView
    local orig_rebuild = List.rebuild
    -- 安装标记挂在类上，名字是 List._frame_pad。实例再写同名键，
    -- 清掉之后会顺着元表读回类上的 true，切换页签就不再收内边距。
    function List:updateView()
        local pad, w, h = begin_pad(self)
        if not pad then return orig_update(self) end
        self._in_frame_pad = true
        local ok, err = pcall(orig_update, self)
        self._in_frame_pad = nil
        end_pad(self, pad, w, h, ok, err)
    end
    function List:rebuild()
        if self._in_frame_pad then return orig_rebuild(self) end
        local pad, w, h = begin_pad(self)
        if not pad then return orig_rebuild(self) end
        local ok, err = pcall(orig_rebuild, self)
        end_pad(self, pad, w, h, ok, err)
    end
end

--- 文本查看、图标选择在自己的 init 里按 dimen 排。
--- 月读的模块加载器会把别的插件先 require 到的类换掉，类上的钩子留不住。
--- 只认这两个文件，包在实例上；桌面、详情、设置页、锁屏不收。
---@param self table
function arm_page_pad(self)
    if self._page_pad or self.centered or self.fullscreen == false or self.width or self.height then
        return
    end
    local info = debug.getinfo(self.init, "S")
    local src = info and info.source or ""
    if not (src:find("text_viewer.lua", 1, true) or src:find("icon_picker.lua", 1, true)) then
        return
    end
    local dimen = self.dimen
    if not dimen then return end
    local n = gap("dialog_pad")
    if n <= 0 then return end
    local max_pad = math.floor(math.min(dimen.w, dimen.h) / 2) - 40
    if max_pad < 1 then return end
    n = math.min(n, max_pad)
    local full_w, full_h = dimen.w, dimen.h
    self._page_pad = n
    self._pad_full_w, self._pad_full_h = full_w, full_h
    dimen.w, dimen.h = full_w - n * 2, full_h - n * 2
    local rebuild = self.rebuild
    local set_panel = self.setPanel
    -- 翻页时 dimen 已铺回整屏，排版前再收一次。
    function self:rebuild(...)
        local box = self.dimen
        if box.w == self._pad_full_w and box.h == self._pad_full_h then
            box.w = self._pad_full_w - self._page_pad * 2
            box.h = self._pad_full_h - self._page_pad * 2
        end
        return rebuild(self, ...)
    end
    function self:setPanel(panel)
        set_panel(self, panel)
        local fw, fh = self._pad_full_w, self._pad_full_h
        self.dimen.w, self.dimen.h = fw, fh
        local size = self[1]:getSize()
        self.panel_x = math.floor((fw - size.w) / 2)
        self.panel_y = math.floor((fh - size.h) / 2)
    end
end

function M.install()
    hook_box()
    hook_settings()
    hook_gallery()
    hook_list()
end

return M
