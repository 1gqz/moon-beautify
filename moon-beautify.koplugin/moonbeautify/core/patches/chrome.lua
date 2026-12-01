--[[--
各控件自己的框图：背景九宫格、内边距、顶底覆盖、底栏图、翻页图标、输入底、图片边框。

没写的键什么都不做。弹窗屋檐、全屏列表内边距、按钮牌匾仍走原来的钩子。
某个控件自己设了背景或覆盖之后，这一只框不再套弹窗的金线和屋檐。

@module moonbeautify.core.patches.chrome
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local RenderImage = require("ui/renderimage")
local Widget = require("ui/widget/widget")

local M = {}

local images = {}
local frame_cache = {}
local place_cache = {}

local function skin()
    local ok, conf = pcall(function()
        return require("moonbeautify.core.store").conf()
    end)
    local value = ok and type(conf) == "table" and conf.skin or nil
    if type(value) ~= "table" or next(value) == nil then return nil end
    return value
end

local function pathOf(value)
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

local function pxOf(value)
    local n = math.floor(tonumber(value) or 0)
    if n < 0 then n = 0 end
    return n
end

local function align(bb, src)
    if not (bb.getInverse and src.getInverse and src.setInverse and src.invertRect) then return end
    if bb:getInverse() == src:getInverse() then return end
    src:invertRect(0, 0, src:getWidth(), src:getHeight())
    src:setInverse(bb:getInverse())
end

local function blit(bb, src, dx, dy)
    align(bb, src)
    local w, h = src:getWidth(), src:getHeight()
    local ok = pcall(function() bb:alphablitFrom(src, dx, dy, 0, 0, w, h) end)
    if not ok then pcall(function() bb:blitFrom(src, dx, dy, 0, 0, w, h) end) end
end

local function image(path)
    path = pathOf(path)
    if not path then return nil end
    local hit = images[path]
    if hit ~= nil then return hit or nil end
    local ok, bb = pcall(function() return RenderImage:renderImageFile(path, false) end)
    images[path] = (ok and bb) or false
    return images[path] or nil
end

--- 四角按短边等比贴，直边和中间取源图正中两像素。hollow 时不铺中间，给图片留出内容。
--- 九宫格的角要缩小。最近邻会把云纹打成台阶。
local function smooth(src, width, height)
    local sw, sh = src:getWidth(), src:getHeight()
    if sw == width and sh == height then return src end
    local out = Blitbuffer.new(width, height, src:getType())
    local RGB = require("ffi").typeof("ColorRGB32")
    local function sample(px, py)
        if px < 0 then px = 0 elseif px >= sw then px = sw - 1 end
        if py < 0 then py = 0 elseif py >= sh then py = sh - 1 end
        local color = src:getPixel(px, py)
        local alpha = color.alpha
        if alpha == nil then alpha = 255 end
        return color.r, color.g, color.b, alpha
    end
    for py = 0, height - 1 do
        local sy = (py + 0.5) * sh / height - 0.5
        local y0 = math.floor(sy)
        local fy = sy - y0
        if fy < 0 then fy = 0 end
        for px = 0, width - 1 do
            local sx = (px + 0.5) * sw / width - 0.5
            local x0 = math.floor(sx)
            local fx = sx - x0
            if fx < 0 then fx = 0 end
            local r00, g00, b00, a00 = sample(x0, y0)
            local r10, g10, b10, a10 = sample(x0 + 1, y0)
            local r01, g01, b01, a01 = sample(x0, y0 + 1)
            local r11, g11, b11, a11 = sample(x0 + 1, y0 + 1)
            local function mix(c00, c10, c01, c11)
                local top = c00 + (c10 - c00) * fx
                local bot = c01 + (c11 - c01) * fx
                return math.floor(top + (bot - top) * fy + 0.5)
            end
            out:setPixel(px, py, RGB(
                mix(r00, r10, r01, r11),
                mix(g00, g10, g01, g11),
                mix(b00, b10, b01, b11),
                mix(a00, a10, a01, a11)))
        end
    end
    return out
end

local function frame_for(path, width, height, hollow, cap_frac)
    local src = image(path)
    if not src or width < 40 or height < 18 then return nil end
    if type(cap_frac) ~= "number" then cap_frac = 0.42 end
    local key = path .. "\0" .. width .. "x" .. height .. (hollow and "\0h" or "") .. cap_frac
    local hit = frame_cache[key]
    if hit ~= nil then return hit or nil end
    local sw, sh = src:getWidth(), src:getHeight()
    local function fit_cap(side, limit)
        local cap = math.max(8, math.floor(side * cap_frac))
        return math.min(cap, math.floor((limit - 2) / 2))
    end
    local cap_src = math.min(fit_cap(math.min(sw, sh), sw), fit_cap(math.min(sw, sh), sh))
    local cap = math.min(fit_cap(math.min(width, height), width), fit_cap(math.min(width, height), height))
    if cap_src < 4 or cap < 4 then
        frame_cache[key] = false
        return nil
    end
    local out = Blitbuffer.new(width, height, src:getType())
    local function piece(dx, dy, pw, ph, sx, sy, piece_w, piece_h)
        if pw < 1 or ph < 1 or piece_w < 1 or piece_h < 1 then return end
        local tmp = Blitbuffer.new(piece_w, piece_h, src:getType())
        tmp:blitFrom(src, 0, 0, sx, sy, piece_w, piece_h)
        local scaled = (piece_w == pw and piece_h == ph) and tmp or smooth(tmp, pw, ph)
        if scaled ~= tmp then tmp:free() end
        out:blitFrom(scaled, dx, dy, 0, 0, pw, ph)
        scaled:free()
    end
    local mx = math.max(cap_src, math.min(sw - cap_src - 2, math.floor(sw / 2) - 1))
    local my = math.max(cap_src, math.min(sh - cap_src - 2, math.floor(sh / 2) - 1))
    local mid_w, mid_h = width - cap * 2, height - cap * 2
    piece(0, 0, cap, cap, 0, 0, cap_src, cap_src)
    piece(width - cap, 0, cap, cap, sw - cap_src, 0, cap_src, cap_src)
    piece(0, height - cap, cap, cap, 0, sh - cap_src, cap_src, cap_src)
    piece(width - cap, height - cap, cap, cap, sw - cap_src, sh - cap_src, cap_src, cap_src)
    piece(cap, 0, mid_w, cap, mx, 0, 2, cap_src)
    piece(cap, height - cap, mid_w, cap, mx, sh - cap_src, 2, cap_src)
    piece(0, cap, cap, mid_h, 0, my, cap_src, 2)
    piece(width - cap, cap, cap, mid_h, sw - cap_src, my, cap_src, 2)
    if not hollow then piece(cap, cap, mid_w, mid_h, mx, my, 2, 2) end
    frame_cache[key] = out
    return out
end

local function blit_region(bb, src, dx, dy, sx, sy, sw, sh)
    align(bb, src)
    local ok = pcall(function() bb:alphablitFrom(src, dx, dy, sx, sy, sw, sh) end)
    if not ok then pcall(function() bb:blitFrom(src, dx, dy, sx, sy, sw, sh) end) end
end

--- 按尺寸：整张放进格子，多出来的边不填。撑满：铺满后裁掉多余的边。
local function paint_fit(bb, path, x, y, width, height, mode)
    local src = image(path)
    if not src or width < 8 or height < 8 then return end
    local sw, sh = src:getWidth(), src:getHeight()
    local scale = mode == "fill" and math.max(width / sw, height / sh) or math.min(width / sw, height / sh)
    local dw = math.max(1, math.floor(sw * scale + 0.5))
    local dh = math.max(1, math.floor(sh * scale + 0.5))
    local key = path .. "\0" .. dw .. "x" .. dh
    local scaled = place_cache[key]
    if scaled == nil then
        scaled = src:scale(dw, dh)
        place_cache[key] = scaled
    end
    if mode == "fill" then
        blit_region(bb, scaled, x, y, math.floor((dw - width) / 2), math.floor((dh - height) / 2), width, height)
        return
    end
    blit(bb, scaled, x + math.floor((width - dw) / 2), y + math.floor((height - dh) / 2))
end

local function fit_width(path, width)
    local src = image(path)
    if not src or width < 16 then return nil end
    local sw, sh = src:getWidth(), src:getHeight()
    local height = math.max(6, math.floor(sh * width / sw))
    local key = path .. "\0w" .. width
    local hit = place_cache[key]
    if hit ~= nil then return hit or nil end
    local scaled = src:scale(width, height)
    place_cache[key] = scaled
    return scaled
end

local function paint_child(box, bb, x, y)
    local child = box[1]
    if not child or not child.paintTo then return end
    local size = child:getSize()
    child:paintTo(bb,
        x + math.floor((box.box_w - size.w) / 2),
        y + math.floor((box.box_h - size.h) / 2))
end

--- 中国结挂在牌匾右缘的中线上。结心在图的上端，流苏垂到框下面，不压住角上的云纹。
local function paint_knot(bb, path, x, y, width, height)
    local src = image(path)
    if not src or height < 18 then return end
    local sw, sh = src:getWidth(), src:getHeight()
    local dh = math.floor(height * 1.65)
    local dw = math.max(1, math.floor(sw * dh / sh))
    local limit = math.floor(height * 0.72)
    if dw > limit and dw > 0 then
        dh = math.floor(dh * limit / dw)
        dw = limit
    end
    local key = path .. "\0k" .. dw .. "x" .. dh
    local scaled = place_cache[key]
    if scaled == nil then
        scaled = smooth(src, dw, dh)
        place_cache[key] = scaled
    end
    local dx = x + width - math.floor(dw * 0.48)
    local dy = y + math.floor(height / 2) - math.floor(dh * 0.09)
    blit(bb, scaled, dx, dy)
end

--- 覆盖图压进面板的像素。和屋檐同一百分比，没写按 22。
---@param height number
---@return number
local function tuck(height)
    local value = skin()
    local pct = value and tonumber(value.roof_overlap)
    if not pct or pct ~= pct or pct < 0 then pct = 22 end
    if pct > 90 then pct = 90 end
    return math.floor(height * pct / 100)
end

local function paint_cover(bb, path, x, y, width, height, edge)
    local cover = fit_width(path, width)
    if not cover then return end
    local ch = cover:getHeight()
    local overlap = tuck(ch)
    local cy = edge == "top" and (y - ch + overlap) or (y + height - overlap)
    local dx = x + math.floor((width - cover:getWidth()) / 2)
    if edge == "top" and cy < 0 then
        local sy = -cy
        if sy < ch then
            blit_region(bb, cover, dx, 0, 0, sy, cover:getWidth(), ch - sy)
        end
        return
    end
    blit(bb, cover, dx, cy)
end

local function paint_box(self, bb, x, y)
    local spec = self._chrome
    if type(spec) == "table" then
        local w, h = self.box_w, self.box_h
        if spec.bg and type(w) == "number" then
            local frame = frame_for(spec.bg, w, h, false, spec.knot and 0.50 or nil)
            if frame then
                blit(bb, frame, x, y)
                paint_child(self, bb, x, y)
            end
        end
        if spec.top then paint_cover(bb, spec.top, x, y, w, h, "top") end
        if spec.bottom then paint_cover(bb, spec.bottom, x, y, w, h, "bottom") end
        if spec.knot then paint_knot(bb, spec.knot, x, y, w, h) end
    end
    if self._input_bg and type(self.box_w) == "number" then
        local frame = frame_for(self._input_bg, self.box_w, self.box_h, false)
        if frame then
            blit(bb, frame, x, y)
            paint_child(self, bb, x, y)
        end
    end
    if self._image_frame and type(self.box_w) == "number" then
        local frame = frame_for(self._image_frame, self.box_w, self.box_h, true)
        if frame then blit(bb, frame, x, y) end
    end
end

--- 全屏页不是这种小弹窗。提示、动作表、设置弹窗各自认自己的键，其余弹窗认 modal_*。
local function kindOf(modal)
    if modal.covers_fullscreen then return nil end
    if modal.close_on_tap and modal.text ~= nil and modal.items == nil and modal.fields == nil then
        return "toast"
    end
    if type(modal.items) == "function" then return "settings" end
    if type(modal.items) == "table" and modal.page then return "sheet" end
    return "modal"
end

local function specOf(kind)
    local value = skin()
    if not value then return nil end
    if kind == "modal" then
        local bg, bottom = pathOf(value.modal_bg), pathOf(value.modal_bottom)
        local pad = pxOf(value.modal_pad)
        if not bg and not bottom and pad <= 0 then return nil end
        return { bg = bg, top = pathOf(value.roof), bottom = bottom, pad = pad, own = bg ~= nil or bottom ~= nil }
    end
    local bg = pathOf(value[kind .. "_bg"])
    local top = pathOf(value[kind .. "_top"])
    local bottom = pathOf(value[kind .. "_bottom"])
    local knot = pathOf(value[kind .. "_knot"])
    local pad = pxOf(value[kind .. "_pad"])
    if not bg and not top and not bottom and not knot and pad <= 0 then return nil end
    return { bg = bg, top = top, bottom = bottom, knot = knot, pad = pad, own = bg or top or bottom or knot }
end

--- 提示有自己的牌匾时，按文字收成一块，字居中，底透出牌匾。
local function fit_toast(modal, spec)
    local Text = require("ui.themes.widgets.text")
    local Box = require("ui.themes.widgets.box")
    local Theme = require("ui.themes")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local line = Text.line("body", modal.text)
    local tw = line:getSize().w
    local maxw = modal:innerWidth()
    local inner = math.min(maxw, math.max(tw + 200, 380))
    local pad = Theme.px(modal.theme.space.lg) + (spec.pad or 0)
    local value = skin()
    local group = VerticalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = inner },
        Text.box("body", modal.text, inner, {
            transparent = true,
            align = "center",
            color = value and value.ink or nil,
        }),
    }
    -- 牌匾自己有边。沿用弹窗阴影会在框下多出一条灰。
    local style = {}
    for key, item in pairs(modal.theme.dialog) do style[key] = item end
    style.shadow = 0
    style.border = 0
    return Box:new{
        style = style,
        padding = pad,
        width = inner + pad * 2,
        group,
    }
end

local function hook_dialog()
    local Modal = require("ui.themes.widgets.modal")
    local Box = require("ui.themes.widgets.box")
    if Modal._chrome then return end
    Modal._chrome = true
    local orig = Modal.setDialog
    function Modal:setDialog(opts)
        orig(self, opts)
        local kind = kindOf(self) or ""
        local spec = specOf(kind)
        if not spec then return end
        if kind == "toast" and spec.bg and self.text then
            local fitted = fit_toast(self, spec)
            fitted._chrome = spec
            fitted._chrome_own = true
            self:setPanel(fitted)
            return
        end
        local box = self[1]
        local pad = spec.pad or 0
        if pad > 0 and box and box[1] and type(box.box_w) == "number" then
            box = Box:new{
                style = box.style,
                padding = (box.padding or 0) + pad,
                width = box.box_w + pad * 2,
                height = box.box_h + pad * 2,
                box[1],
            }
            self:setPanel(box)
        end
        if not box then return end
        box._chrome = spec
        box._chrome_own = spec.own and true or nil
    end
end

local function hook_titlebar()
    local TitleBar = require("ui.themes.widgets.titlebar")
    if TitleBar._chrome then return end
    TitleBar._chrome = true
    local orig = TitleBar.widget
    local orig_height = TitleBar.height
    local Wrap = Widget:extend{ pad = 0, path = nil }
    function Wrap:init()
        local size = self[1]:getSize()
        self.dimen = Geom:new{ w = size.w + self.pad * 2, h = size.h + self.pad * 2 }
    end
    function Wrap:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local frame = self.path and frame_for(self.path, self.dimen.w, self.dimen.h, false)
        if frame then blit(bb, frame, x, y) end
        self[1]:paintTo(bb, x + self.pad, y + self.pad)
    end
    function TitleBar.height()
        local h = orig_height()
        local value = skin()
        return h + pxOf(value and value.titlebar_pad) * 2
    end
    function TitleBar.widget(opts)
        local value = skin()
        local pad = pxOf(value and value.titlebar_pad)
        local picture = pathOf(value and value.titlebar_bg)
        if pad <= 0 and not picture then return orig(opts) end
        local copy = {}
        for key, item in pairs(opts) do copy[key] = item end
        if pad > 0 then copy.width = math.max(1, (opts.width or 0) - pad * 2) end
        return Wrap:new{ pad = pad, path = picture, orig(copy) }
    end
end

local function outerBoxes(node, acc)
    if type(node) ~= "table" then return end
    if type(node.box_w) == "number" and type(node.box_h) == "number"
        and node.box_w >= 48 and node.box_h >= 36 and node.paintTo then
        acc[#acc + 1] = node
        return
    end
    for _i, child in ipairs(node) do outerBoxes(child, acc) end
end

local function hook_tabs()
    local Tabbar = require("ui.themes.widgets.tabbar")
    if Tabbar._chrome_img then return end
    Tabbar._chrome_img = true
    local orig = Tabbar.widget
    function Tabbar.widget(opts)
        local widget = orig(opts)
        local value = skin()
        if not value or type(opts.tabs) ~= "table" then return widget end
        local on_img, off_img, bg = pathOf(value.tab_on), pathOf(value.tab_off), pathOf(value.tab_bg)
        if not on_img and not off_img and not bg then return widget end
        local mode = value.tab_fit == "fill" and "fill" or "fit"
        if on_img or off_img or bg then
            local boxes = {}
            outerBoxes(widget, boxes)
            if #boxes == #opts.tabs then
                for i, box in ipairs(boxes) do
                    local active = opts.tabs[i] and opts.tabs[i].id == opts.active
                    local picture = (active and on_img) or off_img
                    local previous = box.paintTo
                    box.paintTo = function(self, bb, x, y)
                        if picture then
                            paint_fit(bb, picture, x, y, self.box_w, self.box_h, mode)
                            paint_child(self, bb, x, y)
                            return
                        end
                        if bg then
                            paint_child(self, bb, x, y)
                            return
                        end
                        previous(self, bb, x, y)
                    end
                end
            end
        end
        if bg then
            local previous = widget.paintTo
            widget.paintTo = function(self, bb, x, y)
                local size = self.dimen and self.dimen.w and self.dimen.w > 0 and self.dimen or self:getSize()
                paint_fit(bb, bg, x, y, size.w, size.h, mode)
                previous(self, bb, x, y)
            end
        end
        return widget
    end
end

--- 相框壁纸左下角的图案（熊猫）会盖住贴边的上一页键。量出图案右缘，翻页条靠上时让开。
local corner_cache
local function corner_span()
    if corner_cache then return corner_cache.right, corner_cache.top end
    local function none()
        corner_cache = { right = 0, top = 99999 }
        return 0, 99999
    end
    local ok, conf = pcall(function()
        return require("utils.settings").get("features.wallpaper")
    end)
    local path = ok and type(conf) == "table" and conf.wallpaper_enabled ~= false
        and conf.wallpaper_dialog ~= false and conf.wallpaper_image_dialog
    if type(path) ~= "string" or path == "" then return none() end
    local src_ok, src = pcall(function() return RenderImage:renderImageFile(path, false) end)
    if not src_ok or not src then return none() end
    local w, h = src:getWidth(), src:getHeight()
    local paper = src:getPixel(math.floor(w / 2), math.floor(h / 2)):getColorRGB32()
    local function busy(x, y)
        local c = src:getPixel(x, y):getColorRGB32()
        if (c.alpha or 255) < 200 then return false end
        local dr = c.r - paper.r
        local dg = c.g - paper.g
        local db = c.b - paper.b
        return dr * dr + dg * dg + db * db > 50 * 50
    end
    local margin = 40
    local right, top = 0, h
    for y = math.floor(h * 0.62), h - margin, 6 do
        for x = margin, math.floor(w * 0.5), 6 do
            if busy(x, y) then
                if x > right then right = x end
                if y < top then top = y end
            end
        end
    end
    src:free()
    local screen = require("device").screen
    local sw, sh = screen:getWidth(), screen:getHeight()
    if w > 0 and h > 0 and (w ~= sw or h ~= sh) then
        right = math.floor(right * sw / w)
        top = math.floor(top * sh / h)
    end
    corner_cache = { right = right, top = top }
    return right, top
end

local function clear_corner(widget)
    local orig = widget.paintTo
    widget.paintTo = function(self, bb, x, y)
        local row = self[1]
        if type(row) == "table" and not row._corner_done then
            local ok, right, top = pcall(corner_span)
            if not ok then right, top = 0, 99999 end
            local size = row:getSize()
            local screen_w = bb:getWidth()
            -- 底边整幅都是花纹时，右缘会量到屏幕中部。按这个让位，翻页条就不再横贯全屏。
            if screen_w > 0 and right > screen_w * 0.3 then right = 0 end
            if size and right > 0 and y + size.h > top and x < right then
                local shift = right + 12 - x
                local btn_w = row[1] and row[1]:getSize().w or 0
                if shift > 8 and shift < size.w - btn_w * 2 - 48 then
                    table.insert(row, 1, require("ui/widget/horizontalspan"):new{ width = shift })
                    local center = row[3]
                    if center and center.dimen then
                        center.dimen.w = math.max(48, center.dimen.w - shift)
                    end
                    row:resetLayout()
                end
            end
            row._corner_done = true
        end
        return orig(self, bb, x, y)
    end
end

local function hook_pager()
    local Pager = require("ui.themes.widgets.pager")
    if Pager._chrome then return end
    Pager._chrome = true
    local orig = Pager.widget
    function Pager.widget(opts)
        local widget = orig(opts)
        local value = skin()
        if not value then return widget end
        local prev = pathOf(value.pager_prev)
        local prev_off = pathOf(value.pager_prev_off) or prev
        local nxt = pathOf(value.pager_next)
        local nxt_off = pathOf(value.pager_next_off) or nxt
        if not prev and not prev_off and not nxt and not nxt_off then return widget end
        local row = widget[1]
        if type(row) ~= "table" then return widget end
        local Image = require("ui.themes.widgets.image")
        local function swap(button, on_pic, off_pic)
            if not button then return end
            local picture = button.enabled == false and off_pic or on_pic
            local box = picture and button[1]
            if not box or type(box.box_w) ~= "number" then return end
            -- 翻页图按图标尺寸画。撑满按钮会变成一块又大又粗的箭头。
            local t = require("ui.themes").current()
            local side = require("ui.themes").px(t.control.icon)
            side = math.max(8, math.min(side, box.box_w, box.box_h))
            local icon = Image.widget{ src = picture, width = side, height = side, stretch = false, style = {}, fallback = "" }
            icon._image_frame = nil
            box[1] = icon
        end
        swap(row[1], prev, prev_off)
        swap(row[#row], nxt, nxt_off)
        clear_corner(widget)
        return widget
    end
end

local function hook_input()
    local Input = require("ui.themes.widgets.input")
    if Input._chrome_bg then return end
    Input._chrome_bg = true
    local orig = Input.init
    function Input:init(...)
        orig(self, ...)
        local picture = pathOf(skin() and skin().input_bg)
        if not picture then return end
        for _i, frame in ipairs(self.frames or {}) do frame._input_bg = picture end
    end
end

local function hook_image()
    local ThemeImage = require("ui.themes.widgets.image")
    if ThemeImage._chrome then return end
    ThemeImage._chrome = true
    local orig = ThemeImage.widget
    function ThemeImage.widget(opts)
        local box = orig(opts)
        local picture = pathOf(skin() and skin().image_frame)
        if picture and type(box) == "table" then box._image_frame = picture end
        return box
    end
end

local function hook_box()
    local Box = require("ui.themes.widgets.box")
    if Box._chrome_hook then return end
    Box._chrome_hook = true
    local orig = Box.paintTo
    function Box:paintTo(bb, x, y)
        orig(self, bb, x, y)
        paint_box(self, bb, x, y)
    end
end

function M.install()
    hook_box()
    hook_dialog()
    hook_titlebar()
    hook_tabs()
    hook_pager()
    hook_input()
    hook_image()
end

return M
