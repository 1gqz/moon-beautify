--[[--
控件皮肤。月华是美化组件，皮肤是主题包里的一项配置，宫墙只是其中一套。

ext.beautify.skin 有内容才画。颜色、圆角、屋檐图都从这张表读，
路径是主题 assets 换好的绝对路径或 ./ 相对路径，不读插件自带 assets。
没配的键沿用用户当前的界面风格。ui_theme 本身不改。

  page/ink/accent/muted/faint/disabled/gold/cream/track/border/dialog/card/selected
  radius / dialog_radius / progress_height / tile / mark
  roof         弹窗屋檐图
  roof_pad     顶部让位：内容从顶上再让出的物理像素，0 不让
  roof_overlap 顶部压进面板的百分比，没写按 22
  tab_halo     底栏选中圆章后面的亮色，没写不画
  night        夜间色：{ page=…, ink=… }，只写要换的颜色，夜间覆盖同名白天色。
               月读夜间不反色，写什么色屏幕就显示什么色；没写的颜色夜间沿用白天色
  card_line    true 时小卡片描一圈 accent、内圈 gold
  btn_primary  主按钮牌匾
  btn_normal   次按钮牌匾
  tab_roof     底栏一整条屋檐，铺在底栏顶上
  tab_selected 底栏选中格的角花框。中心是平的，图标和文字画在上面
  switch  true 时行尾画胶囊开关
  input   皮肤写了 cream / gold 时，输入框用米色底和金边，不再是白底黑边
  tab     "roof" 底栏一条屋檐加选中格角花框；"fill" 选中格铺 accent
  title   "ink" 时标题用 ink，不跟彩色主题色
  slider  true 时滑块拇指改成实心圆
  marks   true 时复选框和单选改成圆角方块 / 圆点，不再用字体图标

@module moonbeautify.core.patches.yuehua
--]]

local RenderImage = require("ui/renderimage")
local Night = require("moonbeautify.render.night")
local Blitbuffer = require("ffi/blitbuffer")
local Theme = require("ui.themes")
local Box = require("ui.themes.widgets.box")

-- paintRoundedRectRGB32 逐像素填圆，半径 90 要半秒以上。逐行 paintRect 走 C，边缘不做抗锯齿。
local function fillDisc(bb, x, y, w, h, color, r)
    for row = 0, r - 1 do
        local dy = r - row - 0.5
        local inset = r - math.floor(math.sqrt(r * r - dy * dy) + 0.5)
        bb:paintRectRGB32(x + inset, y + row, w - 2 * inset, 1, color)
        bb:paintRectRGB32(x + inset, y + h - 1 - row, w - 2 * inset, 1, color)
    end
    bb:paintRectRGB32(x, y + r, w, h - 2 * r, color)
end
local Slice = require("moonbeautify.render.slice")
local stamp = require("moonbeautify.render.bg").stamp

local M = {}
local orig_current
local hook_slider
local hook_button

local store
local function skin()
    store = store or require("moonbeautify.core.store")
    local ok, value = pcall(store.skin)
    return ok and value or nil
end

local function num(key)
    local value = skin()
    value = value and value[key]
    if type(value) == "number" then return value end
    return nil
end

local function flag(key)
    local value = skin()
    return value ~= nil and value[key] == true
end

local face

--- 皮肤里的颜色优先。没写就用当前界面风格的同名色，不另塞一套。
---@param ... string
---@return number|nil
local function color_of(...)
    for i = 1, select("#", ...) do
        local n = num(select(i, ...))
        if n then return n end
    end
    local tokens = face()
    local colors = tokens and tokens.color
    if not colors then return nil end
    for i = 1, select("#", ...) do
        local n = colors[select(i, ...)]
        if n ~= nil then return n end
    end
end

--- 屋檐压进面板的像素。百分比没写按 22，显式 0 就是不压。
---@param height number
---@return number
local function roof_tuck(height)
    local value = skin()
    local pct = value and tonumber(value.roof_overlap)
    if not pct or pct ~= pct or pct < 0 then pct = 22 end
    if pct > 90 then pct = 90 end
    return math.floor(height * pct / 100)
end

--- 正数物理像素，没写或非法当 0。
---@param key string
---@return number
local function px(key)
    local value = skin()
    local n = value and tonumber(value[key]) or 0
    if not n or n ~= n or n <= 0 then return 0 end
    return math.floor(n)
end

local function clone(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for key, item in pairs(value) do out[key] = clone(item) end
    return out
end

local cached, cached_sig

local function signature(value, id)
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys)
    local parts = { id }
    for _i, key in ipairs(keys) do
        parts[#parts + 1] = key .. "=" .. tostring(value[key])
    end
    return table.concat(parts, "\0")
end

--- 在当前风格上盖皮肤。没写的键保持原样，所以别的主题可以只换一张屋檐。
local function apply_skin(base, value)
    local tokens = clone(base)
    tokens.id = base.id
    local function put(group, key, color)
        if color ~= nil and type(tokens[group]) == "table" then tokens[group][key] = color end
    end
    put("color", "page", num("page"))
    put("color", "ink", num("ink"))
    put("color", "muted", num("muted"))
    put("color", "faint", num("faint"))
    put("color", "disabled", num("disabled"))
    local accent = num("accent")
    if accent then
        put("color", "accent", accent)
        tokens.button.primary.bg = accent
        tokens.button.primary.ink = 0xFFFFFF
        tokens.button.primary.border_color = num("gold") or accent
        put("dialog", "border_color", accent)
        put("card", "border_color", num("gold") or accent)
        put("progress", "fill", accent)
        put("progress", "border_color", accent)
    end
    if num("cream") then tokens.button.normal.bg = num("cream") end
    if num("ink") then tokens.button.normal.ink = num("ink") end
    if num("border") then
        tokens.button.normal.border_color = num("border")
        tokens.control.border = math.max(tokens.control.border or 0, 2)
    end
    if num("gold") then tokens.button.primary.border_color = num("gold") end
    if num("muted") then tokens.button.ghost.ink = num("muted") end
    put("dialog", "bg", num("dialog"))
    put("card", "bg", num("card"))
    put("progress", "track", num("track"))
    put("selected", "bg", num("selected"))
    if num("ink") then put("selected", "ink", num("ink")) end
    if value.mark ~= nil then tokens.selected.mark = value.mark end
    if num("radius") then tokens.control.radius = num("radius") end
    if num("dialog_radius") then tokens.dialog.radius = num("dialog_radius") end
    if num("progress_height") then tokens.progress.height = num("progress_height") end
    if type(value.tile) == "string" then tokens.tile.shape = value.tile end
    return tokens
end

local seen_value, seen_rev, seen_id

--- Theme.current 每次画控件都会调到这里，所以先用「同一张皮肤表 + 同一个配置版本 + 同一风格」
--- 直接命中；版本变了才算签名，签名也没变就沿用旧结果。
function face()
    local value = skin()
    if not value then return nil end
    local id = Theme.id()
    local rev = store.rev
    if cached and seen_value == value and seen_rev == rev and seen_id == id then
        return cached
    end
    local sig = signature(value, id)
    seen_value, seen_rev, seen_id = value, rev, id
    if cached and cached_sig == sig then
        cached.id = id
        return cached
    end
    cached = apply_skin(orig_current(), value)
    cached_sig = sig
    return cached
end

local function hook_theme()
    if Theme._skin_hook then return end
    Theme._skin_hook = true
    orig_current = Theme.current
    local seen_slider
    local seen_button
    function Theme.current()
        -- 滑块模块是月读自己第一次 require 时才进包缓存。提前 require 会被月读的加载器
        -- 再 loadfile 一次，钩子挂在被丢掉的那份上。这里盯着当前那份。
        local slider = package.loaded["features.panel.widget.slider"]
        if slider ~= seen_slider then
            seen_slider = slider
            hook_slider()
        end
        local button = package.loaded["ui.themes.widgets.button"]
        if button ~= seen_button then
            seen_button = button
            hook_button()
        end
        return face() or orig_current()
    end
end

local function align(bb, src)
    if Night.hardware() then return end   -- 反色屏幕上图由 Night.dim 先反一遍，交给 blit 再反回来
    if bb.getInverse and src.getInverse and src.setInverse and src.invertRect
        and bb:getInverse() ~= src:getInverse() then
        src:invertRect(0, 0, src:getWidth(), src:getHeight())
        src:setInverse(bb:getInverse())
    end
end

local function blit(bb, src, dx, dy, sx, sy, sw, sh)
    align(bb, src)
    sx = sx or 0
    sy = sy or 0
    sw = sw or (src:getWidth() - sx)
    sh = sh or (src:getHeight() - sy)
    local ok = pcall(function() bb:alphablitFrom(Night.dim(src), dx, dy, sx, sy, sw, sh) end)
    if not ok then pcall(function() bb:blitFrom(src, dx, dy, sx, sy, sw, sh) end) end
end

local function load_image(path)
    local ok, bb = pcall(function()
        return RenderImage:renderImageFile(path, false)
    end)
    if ok and bb then return bb end
    return nil
end

local images = {}
local roof_cache = {}
local finial_cache = {}

local function image(path)
    if type(path) ~= "string" or path == "" then return nil end
    local rev = stamp(path)
    local hit = images[path]
    if type(hit) == "table" and hit.rev == rev then return hit.bb end
    if type(hit) == "table" and hit.bb and hit.bb.free then hit.bb:free() end
    local bb = load_image(path)
    if not bb then
        images[path] = nil
        return nil
    end
    images[path] = { rev = rev, bb = bb }
    return bb
end

local function roof_image()
    local value = skin()
    return value and image(value.roof) or nil
end

--- 底梁对齐框宽，卷边伸到框外，把左右角盖住。
--- 只量最下面的实心梁，翘起的檐尖不参与，否则尖贴在框角上，角还是露着。
local function finial_span(src, path)
    local hit = finial_cache[path .. "\0" .. stamp(path)]
    if hit then return hit[1], hit[2] end
    local w, h = src:getWidth(), src:getHeight()
    local min_l, max_r, n = w, -1, 0
    local y0 = math.floor(h * 0.80)
    for y = y0, h - 1 do
        local left, right
        for x = 0, w - 1 do
            local px = src:getPixel(x, y)
            if px.alpha == nil or px.alpha > 20 then left = x break end
        end
        if left then
            for x = w - 1, left, -1 do
                local px = src:getPixel(x, y)
                if px.alpha == nil or px.alpha > 20 then right = x break end
            end
            if left >= 8 and (w - 1 - right) >= 8 and (right - left) > w * 0.5 then
                if left < min_l then min_l = left end
                if right > max_r then max_r = right end
                n = n + 1
            end
        end
    end
    if n < 3 then min_l, max_r = 0, w - 1 end
    finial_cache[path .. "\0" .. stamp(path)] = { min_l, max_r }
    return min_l, max_r
end

--- 按卷边跨度放大到面板宽。返回图和相对面板左边的偏移（负值是檐口伸出框外）。
local function roof_for(width)
    local src = roof_image()
    local path = skin() and skin().roof or ""
    if not src or width < 80 then return nil end
    local sw, sh = src:getWidth(), src:getHeight()
    local ok, left, right = pcall(finial_span, src, path)
    if not ok then left, right = 0, sw - 1 end
    local span = math.max(1, right - left + 1)
    local dw = math.floor(sw * width / span)
    local dh = math.max(8, math.floor(sh * dw / sw))
    local dx = -math.floor(left * dw / sw)
    local key = path .. "\0" .. stamp(path) .. "\0" .. dw
    local hit = roof_cache[key]
    if hit then return hit[1], hit[2] end
    local scaled = src:scale(dw, dh)
    roof_cache[key] = { scaled, dx }
    return scaled, dx
end

local width_cache = {}

local function fit_width(path, width)
    local src = image(path)
    if not src or width < 16 then return nil end
    local key = path .. "\0" .. stamp(path) .. "\0w" .. width
    local hit = width_cache[key]
    if hit then return hit end
    local sw, sh = src:getWidth(), src:getHeight()
    local height = math.max(6, math.floor(sh * width / sw))
    local scaled = src:scale(width, height)
    width_cache[key] = scaled
    return scaled
end

local function hook_dialog()
    local Box = require("ui.themes.widgets.box")
    if Box._yuehua then return end
    Box._yuehua = true
    local orig = Box.paintTo
    Box.paintTo = function(self, bb, x, y)
        orig(self, bb, x, y)
        local plaque = self.style and self.style._plaque
        if plaque == "primary" or plaque == "normal" then
            local value = skin()
            local path = value and (plaque == "primary" and value.btn_primary or value.btn_normal)
            local bw, bh = self.box_w, self.box_h
            local frame = type(path) == "string" and Slice.frame(image(path), path, bw, bh)
            if frame then
                -- 次按钮牌匾是浅米色，夜间字也是浅色，要压得更深字才读得出来
                Night.with(plaque == "normal" and 0.3 or nil, function() blit(bb, frame, x, y) end)
                local child = self[1]
                if child and child.paintTo then
                    local cs = child:getSize()
                    child:paintTo(bb,
                        x + math.floor((bw - cs.w) / 2),
                        y + math.floor((bh - cs.h) / 2))
                end
            end
        end
        local tokens = face()
        -- 小卡片描边是皮肤开关。整屏设置页用的也是 card，按尺寸跳过。
        if flag("card_line") and tokens and self.style == tokens.card then
            local cw, ch = self.box_w, self.box_h
            local screen_w = require("device").screen:getWidth()
            if type(cw) == "number" and type(ch) == "number"
                and cw >= 96 and ch >= 48 and cw < screen_w * 0.92 and ch < 220 then
                local accent = num("accent")
                local radius = math.min(Theme.px(self.style.radius or 0), math.floor(math.min(cw, ch) / 2))
                if accent then
                    pcall(function()
                        Box.paintRing(bb, true, x, y, cw, ch, 2, Theme.color(accent), radius, true)
                    end)
                end
                local gold = num("gold")
                local inset = 5
                if gold and cw > inset * 2 + 8 and ch > inset * 2 + 8 then
                    pcall(function()
                        Box.paintRing(bb, true, x + inset, y + inset, cw - inset * 2, ch - inset * 2,
                            1, Theme.color(gold), math.max(0, radius - inset), true)
                    end)
                end
            end
        end
        if not tokens or self.style ~= tokens.dialog then return end
        local w, h = self.box_w, self.box_h
        if type(w) ~= "number" or type(h) ~= "number" or w < 160 or h < 100 then return end
        -- 这个框自己有背景或底覆盖时，金线和屋檐改由 chrome 按这一个控件来画。
        if self._chrome_own then return end
        local gold = num("gold")
        local inset = math.max(4, math.floor(math.min(w, h) * 0.018))
        local radius = math.min(Theme.px(self.style.radius or 0), math.floor(math.min(w, h) / 2))
        local inner = math.max(0, radius - inset)
        if gold and w > inset * 2 + 8 and h > inset * 2 + 8 then
            pcall(function()
                Box.paintRing(bb, true, x + inset, y + inset, w - inset * 2, h - inset * 2,
                    1, Theme.color(gold), inner, true)
            end)
        end
        local roof, dx = roof_for(w)
        if not roof then return end
        local rh = roof:getHeight()
        local overlap = roof_tuck(rh)
        -- 下沿钉在面板顶上。高弹窗顶上没地方时裁掉图的上沿，不能整张往下挪，
        -- 否则卷边会滑到框的两侧，角就露出来。
        local ry = y - rh + overlap
        local sy = 0
        if ry < 0 then
            sy = -ry
            ry = 0
        end
        if sy < rh then
            pcall(blit, bb, roof, x + dx, ry, 0, sy, roof:getWidth(), rh - sy)
        end
    end
    -- 搜索框贴着屏幕顶。屋檐画在面板上面，不把面板往下让，熊猫就被切掉。
    local Modal = require("ui.themes.widgets.modal")
    if Modal._yuehua_roof then return end
    Modal._yuehua_roof = true
    local orig_set = Modal.setPanel
    function Modal:setPanel(panel)
        orig_set(self, panel)
        if self.anchor ~= "top" then return end
        local value = skin()
        if not (value and type(value.roof) == "string" and value.roof ~= "") then return end
        local box = self[1]
        local width = box and (box.box_w or (box.getSize and box:getSize().w))
        if type(width) ~= "number" then return end
        local fitted = roof_for(width)
        if not fitted then return end
        local rh = fitted:getHeight()
        self.panel_y = (self.panel_y or 0) + rh - roof_tuck(rh)
    end
end

local function hook_tabs()
    local Tabbar = require("ui.themes.widgets.tabbar")
    if Tabbar._yuehua then return end
    Tabbar._yuehua = true
    local Box = require("ui.themes.widgets.box")
    local orig = Tabbar.widget
    local orig_height = Tabbar.height
    -- 圆章底栏按当前页签数算格子宽。widget 先记下个数，height 用同一个数。
    local icon_tabs = 7
    local cached_caption
    local function caption_h()
        local t = Theme.current()
        local size = (t.font.caption or 12) + 2
        if cached_caption and cached_caption.size == size then return cached_caption.h end
        local TextWidget = require("ui/widget/textwidget")
        local sample = TextWidget:new{
            text = "首页",
            face = Theme.face("cfont", size),
        }
        local h = sample:getSize().h
        sample:free()
        cached_caption = { size = size, h = h }
        return h
    end
    local function icon_metrics()
        local value = skin()
        if not value or value.tab ~= nil or not (num("cream") or num("page")) then return nil end
        local screen_w = require("device").screen:getWidth()
        local cell = math.floor(screen_w / math.max(1, icon_tabs))
        -- tab_pad 是设置里的额外内边距。没写就还是格子的 2%，写了再往里收。
        local extra = math.floor(tonumber(value.tab_pad) or 0)
        if extra < 0 then extra = 0 end
        local pad = math.max(4, math.floor(cell * 0.02)) + extra
        local box_w = math.max(1, cell - pad * 2)
        -- 圆章是正圆，格子按边长留，图在里面等比放。
        local box_h = box_w
        local t = Theme.current()
        local gap = Theme.px(t.space.xs)
        local rule = math.max(1, Theme.px(t.row.divider))
        return box_w, box_h, gap, caption_h(), rule
    end
    -- 屋檐画在底栏里面。高度按整屏宽算，和铺满底栏的那条一致。
    function Tabbar.height()
        local h = orig_height()
        local value = skin()
        if value and value.tab == "roof" and type(value.tab_roof) == "string" then
            local src = image(value.tab_roof)
            if src then
                local screen_w = require("device").screen:getWidth()
                return h + math.floor(src:getHeight() * screen_w / math.max(1, src:getWidth()))
            end
        end
        local _box_w, box_h, gap, label, rule = icon_metrics()
        if box_h then
            if value and value.tab_text == false then return rule + box_h + gap end
            return rule + box_h + gap + label + gap
        end
        return h
    end
    -- 选中格是满格朱红，四角贴角花。九宫格拉这张图会把角花拉成一条，格子里就剩一小块红。
    local corner_cache = {}
    local function corner_set(path, size)
        if size < 10 then return nil end
        local key = path .. "\0" .. size
        local hit = corner_cache[key]
        if hit ~= nil then return hit or nil end
        local src = image(path)
        if not src then
            corner_cache[key] = false
            return nil
        end
        local sw, sh = src:getWidth(), src:getHeight()
        local cw = math.max(8, math.floor(sw * 0.26))
        local ch = math.max(8, math.floor(sh * 0.46))
        local dw, dh = size, math.max(8, math.floor(size * ch / cw))
        local function cut(sx, sy)
            local tmp = Blitbuffer.new(cw, ch, src:getType())
            tmp:blitFrom(src, 0, 0, sx, sy, cw, ch)
            local scaled = (cw == dw and ch == dh) and tmp or tmp:scale(dw, dh)
            if scaled ~= tmp then tmp:free() end
            return scaled
        end
        local set = { cut(0, 0), cut(sw - cw, 0), cut(0, sh - ch), cut(sw - cw, sh - ch) }
        corner_cache[key] = set
        return set
    end
    local function dress(widget, selected_bg, roof_path, frame_path, accent)
        local band = { h = 0 }
        local function walk(node)
            if type(node) ~= "table" then return end
            local style = node.style
            if style and node.paintTo == Box.paintTo and not node._yuehua_tab
                and (style.border or 0) == 0 and type(style.bg) == "number"
                and type(node.box_w) == "number" and type(node.box_h) == "number"
                and node.box_w >= 24 and node.box_h >= 24 and node.box_w <= node.box_h * 6 then
                node._yuehua_tab = true
                local on = style.bg == selected_bg
                node.paintTo = function(self, bb, x, y)
                    local bw, bh = self.box_w, self.box_h
                    local top = band.h
                    if top > bh - 18 then top = math.floor(bh * 0.28) end
                    local fill = num("cream") or num("page")
                    if fill then
                        pcall(function()
                            Box.paintRounded(bb, true, x, y, bw, bh, Theme.color(fill), 0)
                        end)
                    end
                    local iy, ih = y + top, math.max(1, bh - top)
                    if on and accent then
                        pcall(function()
                            Box.paintRounded(bb, true, x, iy, bw, ih, Theme.color(accent), 4)
                        end)
                        local pieces = type(frame_path) == "string"
                            and corner_set(frame_path, math.floor(math.min(bw, ih) * 0.36))
                        if pieces then
                            local dw = pieces[1]:getWidth()
                            local dh = pieces[1]:getHeight()
                            pcall(blit, bb, pieces[1], x, iy)
                            pcall(blit, bb, pieces[2], x + bw - dw, iy)
                            pcall(blit, bb, pieces[3], x, iy + ih - dh)
                            pcall(blit, bb, pieces[4], x + bw - dw, iy + ih - dh)
                        end
                    end
                    local child = self[1]
                    if child and child.paintTo then
                        local cs = child:getSize()
                        child:paintTo(bb,
                            x + math.floor((bw - cs.w) / 2),
                            iy + math.floor((ih - cs.h) / 2))
                    end
                end
            end
            for _i, child in ipairs(node) do walk(child) end
        end
        walk(widget)
        local paint = widget.paintTo
        widget.paintTo = function(self, bb, x, y)
            local w = self.dimen and self.dimen.w or require("device").screen:getWidth()
            local roof = fit_width(roof_path, w)
            band.h = roof and roof:getHeight() or 0
            paint(self, bb, x, y)
            if roof then pcall(blit, bb, roof, x, y) end
        end
    end
    function Tabbar.widget(opts)
        local value = skin()
        local tokens = face()
        if value and value.tab_text == false then opts.show_labels = false end
        if not value or not tokens then return orig(opts) end
        if value.tab == "roof" and type(value.tab_roof) == "string" and num("accent") then
            local labels, plain = opts.show_labels, opts.plain
            opts.show_labels, opts.plain = value.tab_text ~= false, true
            local ink = tokens.selected.ink
            tokens.selected.ink = 0xFFFFFF
            local ok, widget = pcall(orig, opts)
            tokens.selected.ink = ink
            opts.show_labels, opts.plain = labels, plain
            if not ok then error(widget, 0) end
            dress(widget, tokens.selected.bg, value.tab_roof, value.tab_selected, num("accent"))
            return widget
        end
        -- 不盖屋檐，也不另铺纸色。底栏透出壁纸，圆章按格子宽度撑满。
        if value.tab == nil and (num("cream") or num("page")) then
            if type(opts.tabs) == "table" and #opts.tabs > 0 then icon_tabs = #opts.tabs end
            local box_w, box_h = icon_metrics()
            local Icon = require("ui.themes.widgets.icon")
            local Image = require("ui/themes/widgets/image")
            local ImageUtil = require("utils.image")
            local Geom = require("ui/geometry")
            local CenterContainer = require("ui/widget/container/centercontainer")
            local VerticalGroup = require("ui/widget/verticalgroup")
            local VerticalSpan = require("ui/widget/verticalspan")
            local TextWidget = require("ui/widget/textwidget")
            local Text = require("ui.themes.widgets.text")
            local orig_label = Icon.label
            local orig_widget = Icon.widget
            -- 不显示文字时底栏走 Icon.widget，路径在 name 上，不在 file 上。
            local function image_path(spec)
                if type(spec) ~= "table" then return nil end
                local name = spec.file or spec.name
                if type(name) == "string" and name:find("/", 1, true) and ImageUtil.suffix(name) then
                    return name
                end
            end
            local function medallion(path, active)
                -- 选中时按钮收一圈，露出后面的金边。未选中铺满。
                local halo = active and math.max(8, math.floor(box_w * 0.06)) or 0
                local inner = math.max(1, box_w - halo * 2)
                local holder = CenterContainer:new{
                    dimen = Geom:new{ w = box_w, h = box_h },
                    Image.widget{
                        src = path, width = inner, height = inner,
                        stretch = false, style = {}, fallback = "",
                    },
                }
                if not active then return holder end
                local paint = holder.paintTo
                holder.paintTo = function(self, bb, x, y)
                    -- 选中圈的颜色由皮肤给。没写就不画，不拿一套固定的金去套所有主题。
                    local gold = num("tab_halo")
                    local edge = num("border") or num("gold")
                    if gold then
                        local radius = math.floor(math.min(box_w, box_h) / 2)
                        -- 描边是外圈：先铺描边色的大圆，再在里面铺圆章色的小圆。
                        local bw = math.max(2, math.floor(box_w * 0.018))
                        if edge then
                            fillDisc(bb, x, y, box_w, box_h, Theme.color(edge), radius)
                            fillDisc(bb, x + bw, y + bw, box_w - 2 * bw, box_h - 2 * bw,
                                Theme.color(gold), radius - bw)
                        else
                            fillDisc(bb, x, y, box_w, box_h, Theme.color(gold), radius)
                        end
                    end
                    paint(self, bb, x, y)
                end
                return holder
            end
            -- 不显示文字时底栏走 Icon.widget，一次一格，按页签顺序。选中与否不在参数里。
            local tab_i = 0
            function Icon.widget(spec)
                tab_i = tab_i + 1
                local path = image_path(spec)
                if not path or not box_w then return orig_widget(spec) end
                local tab = opts.tabs[tab_i]
                return medallion(path, tab ~= nil and tab.id == opts.active)
            end
            function Icon.label(spec)
                local path = image_path(spec)
                if not path or not box_w then return orig_label(spec) end
                local active = spec.face == "cfont"
                local icon = medallion(path, active)
                if value.tab_text == false or not spec.text then return icon end
                local fg = active and (num("gold") or num("cream")) or (num("cream") or num("page"))
                local text = Text.tint(TextWidget:new{
                    text = spec.text,
                    face = Theme.face(spec.face or "xx_smallinfofont", spec.font_size or 12),
                    fgcolor = Theme.color(fg),
                    max_width = spec.max_width,
                })
                local group = VerticalGroup:new{ align = "center" }
                group[1] = icon
                group[2] = VerticalSpan:new{ width = spec.gap or Theme.px(4) }
                group[3] = text
                return group
            end
            local labels, plain = opts.show_labels, opts.plain
            opts.show_labels, opts.plain = value.tab_text ~= false, true
            local bg, mark = tokens.selected.bg, tokens.selected.mark
            tokens.selected.bg = tokens.color.page
            tokens.selected.mark = 0
            local ok, widget = pcall(orig, opts)
            tokens.selected.bg, tokens.selected.mark = bg, mark
            opts.show_labels, opts.plain = labels, plain
            Icon.label = orig_label
            Icon.widget = orig_widget
            if not ok then error(widget, 0) end
            -- 选中格多一个 border=0，壁纸只摘「只有 bg」的格子，浅粉底色会留在圆章后面。
            -- 直接清空，不改成页面色再指望壁纸来摘。
            local function walk(node)
                if type(node) ~= "table" then return end
                local style = node.style
                if style and style.border == 0 and style.bg ~= nil and node.box_w then
                    node.style = {}
                    node.bg_alpha = nil
                end
                for _i, child in ipairs(node) do walk(child) end
            end
            walk(widget)
            return widget
        end
        if value.tab ~= "fill" or not num("accent") then return orig(opts) end
        local bg, ink = tokens.selected.bg, tokens.selected.ink
        tokens.selected.bg, tokens.selected.ink = num("accent"), 0xFFFFFF
        local ok, widget = pcall(orig, opts)
        tokens.selected.bg, tokens.selected.ink = bg, ink
        if not ok then error(widget, 0) end
        return widget
    end
end

local function hook_text()
    local Text = require("ui.themes.widgets.text")
    if Text._yuehua then return end
    Text._yuehua = true
    local function ink_title(role, opts)
        local value = skin()
        if not value or value.title ~= "ink" or not num("ink") or (role ~= "title" and role ~= "hero") then
            return opts
        end
        if opts and opts.color ~= nil then return opts end
        local copy = {}
        if opts then
            for key, item in pairs(opts) do copy[key] = item end
        end
        copy.color = num("ink")
        return copy
    end
    -- 书名这类又粗又宽、还被写成强调色的正文。页签的强调色是短的，不动。
    local function ink_wide(role, opts)
        local value = skin()
        local accent = num("accent")
        local ink = num("ink")
        if not value or value.title ~= "ink" or not accent or not ink then return opts end
        if role ~= "body" or not opts or opts.bold ~= true or opts.color ~= accent then return opts end
        if type(opts.width) ~= "number" or opts.width < 200 then return opts end
        local copy = {}
        for key, item in pairs(opts) do copy[key] = item end
        copy.color = ink
        return copy
    end
    local orig_line, orig_box = Text.line, Text.box
    function Text.line(role, text, opts)
        return orig_line(role, text, ink_wide(role, ink_title(role, opts)))
    end
    function Text.box(role, text, width, opts)
        return orig_box(role, text, width, ink_wide(role, ink_title(role, opts)))
    end
end

local function dress_fields(input)
    local bg = num("cream")
    local gold = num("gold")
    local wood = num("border")
    if not bg and not gold then return end
    for i, frame in ipairs(input.frames or {}) do
        local style = frame.style
        if type(style) == "table" then
            if bg then style.bg = bg end
            if gold then
                style.border_color = i == input.focus_idx and gold or (wood or gold)
                style.border = math.max(2, style.border or 0)
            end
        end
    end
end

local function hook_input()
    local Input = require("ui.themes.widgets.input")
    local InputText = require("ui/widget/inputtext")
    if not InputText._yuehua_bg then
        InputText._yuehua_bg = true
        local orig_box = InputText.initTextBox
        function InputText:initTextBox(...)
            orig_box(self, ...)
            local bg = num("cream")
            if not bg then return end
            local box = self.text_widget
            if box and box.text_widget then box = box.text_widget end
            if not box or not box._updateLayout then return end
            box.bgcolor = Theme.color(bg)
            -- 夜间字段底是深色，输入的字要改浅，不然黑字看不见
            local ok_n, host_night = pcall(function() return require("utils.night").on() end)
            if ok_n and host_night then
                box.fgcolor = Theme.color(num("cream_ink") or 0xF5EBD8)
            end
            box:_updateLayout()
        end
    end
    if Input._yuehua then return end
    Input._yuehua = true
    local orig_init = Input.init
    function Input:init(...)
        orig_init(self, ...)
        dress_fields(self)
    end
    local orig_focus = Input.onSwitchFocus
    function Input:onSwitchFocus(input)
        orig_focus(self, input)
        dress_fields(self)
    end
    -- 多字段加键盘时，面板比键盘上方的空档高。先把最高的输入框压到能放下，
    -- 再把面板底边对齐键盘。标题和按钮都留在屏幕里。
    local orig_place = Input.place
    function Input:place()
        orig_place(self)
        local input = self.inputs and self.inputs[self.focus_idx]
        if not input or not input:isKeyboardVisible() then return end
        local kb = input:getKeyboardDimen()
        local panel = self[1]
        if not kb or not kb.h or not panel or not panel.getSize then return end
        local limit = self.dimen.h - kb.h - Theme.px(self.theme.space.sm)
        if limit < 160 then return end
        if not self._kb_fit then
            self._kb_fit = true
            local overflow = panel:getSize().h - limit
            local tall, tall_h = nil, 0
            for _i, frame in ipairs(self.frames or {}) do
                local fh = frame.box_h or frame:getSize().h
                if fh > tall_h then tall, tall_h = frame, fh end
            end
            -- 多行框可以压成一行。单行框不动。压完仍超，再收面板内边距。
            local floor_h = tall and (tall.padding or 0) * 2 + 40 or 0
            if tall and overflow > 0 and tall_h > floor_h then
                local cut = math.min(overflow, tall_h - floor_h)
                tall.box_h = tall_h - cut
                tall.height = tall.box_h
                if tall.dimen then tall.dimen.h = tall.box_h + (tall.shadow or 0) end
                local input_w = tall[1]
                if type(input_w) == "table" then
                    local ih = tall.box_h - (tall.padding or 0) * 2
                    if ih < 36 then ih = 36 end
                    input_w.height = ih
                    -- 只改 height 不会重画。文本框是 init 时按原高度建的，得重建才会变矮。
                    if input_w.initTextBox then input_w:initTextBox() end
                end
                if panel.box_h then panel.box_h = panel.box_h - cut end
                if panel.dimen then panel.dimen.h = panel.dimen.h - cut end
                overflow = overflow - cut
            end
            if overflow > 0 and panel.padding and panel.padding > 8 then
                local drop = math.min(panel.padding - 8, math.ceil(overflow / 2))
                panel.padding = panel.padding - drop
                if panel.box_h then panel.box_h = panel.box_h - drop * 2 end
                if panel.dimen then panel.dimen.h = panel.dimen.h - drop * 2 end
            end
            local function reset(node, depth)
                if type(node) ~= "table" or depth > 8 then return end
                if node.resetLayout then node:resetLayout() end
                node._size = nil
                for _i, child in ipairs(node) do reset(child, depth + 1) end
            end
            reset(panel, 0)
        end
        local height = panel:getSize().h
        local kb_top = self.dimen.h - kb.h
        local y = math.max(0, kb_top - height)
        -- 键盘顶上有一条不画底的缝，后面的页面会从这里露出来。面板已经顶到键盘时伸进这条缝。
        local cover = kb_top + 16
        local stretched = false
        local bottom = y + height
        if not self._kb_cover and bottom < cover and panel.box_h then
            self._kb_cover = true
            local extra = cover - bottom
            panel.box_h = panel.box_h + extra
            if panel.dimen then panel.dimen.h = panel.dimen.h + extra end
            stretched = true
        end
        if y == self.panel_y and not stretched then return end
        self.panel_y = y
        require("ui/uimanager"):setDirty(self, "ui")
    end
end

local function hook_switch()
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local Blitbuffer = require("ffi/blitbuffer")
    -- 胶囊是半圆角。RGB 圆角在 blitbuffer 里走逐像素 Lua，一颗大约 12ms。
    -- 开和关各画进一张小图，之后每帧只贴图。
    local sprites = {}
    local function paint_switch(bb, x, y, w, h, on, track, border)
        local radius = math.floor(h / 2)
        local color = Theme.color(track)
        if type(track) ~= "number" or track > 0xFF then
            Box.paintRounded(bb, true, x, y, w, h, color, radius)
        else
            bb:paintRoundedRect(x, y, w, h, color, radius)
        end
        if not on and border then
            pcall(function()
                Box.paintRing(bb, true, x, y, w, h, 1, Theme.color(border), radius, true)
            end)
        end
        local knob = h - Theme.px(4)
        if knob < 2 then return end
        local kx = on and (x + w - knob - Theme.px(2)) or (x + Theme.px(2))
        local ky = y + math.floor((h - knob) / 2)
        Box.paintRounded(bb, true, kx, ky, knob, knob, Theme.color(0xFFFFFF), math.floor(knob / 2))
    end
    local Switch = Widget:extend{ on = false }
    function Switch:init()
        self.dimen = Geom:new{ w = Theme.px(40), h = Theme.px(22) }
    end
    function Switch:paintTo(bb, x, y)
        local w, h = self.dimen.w, self.dimen.h
        local on_color = color_of("accent")
        local off_color = color_of("cream", "page")
        if not on_color or not off_color or w < 2 or h < 2 then return end
        local track = self.on and on_color or off_color
        local border = (not self.on) and (num("border") or num("ink")) or 0
        local inverse = bb.getInverse and bb:getInverse() or 0
        local key = w .. "x" .. h .. ":" .. (self.on and "1" or "0")
            .. ":" .. track .. ":" .. tostring(border) .. ":" .. tostring(inverse)
        local sprite = sprites[key]
        if not sprite then
            sprite = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
            if inverse == 1 then sprite:setInverse(true) end
            paint_switch(sprite, 0, 0, w, h, self.on == true, track, border ~= 0 and border or nil)
            sprites[key] = sprite
        end
        local ok = pcall(function() bb:alphablitFrom(Night.dim(sprite), x, y, 0, 0, w, h) end)
        if not ok then
            paint_switch(bb, x, y, w, h, self.on == true, track, border ~= 0 and border or nil)
        end
    end

    local Row = require("ui.themes.widgets.row")
    if Row._yuehua then return end
    Row._yuehua = true
    local orig = Row.widget
    function Row.widget(opts)
        if flag("switch") and opts.toggle ~= nil and type(opts.status) ~= "table" then
            local copy = {}
            for key, value in pairs(opts) do copy[key] = value end
            copy.toggle = nil
            copy.status = Switch:new{ on = opts.toggle == true }
            copy.status_on = nil
            if copy.chevron == nil then copy.chevron = false end
            return orig(copy)
        end
        return orig(opts)
    end
end

function hook_slider()
    local Slider = package.loaded["features.panel.widget.slider"]
    if type(Slider) ~= "table" or Slider._yuehua then return end
    Slider._yuehua = true
    local orig = Slider.paintTrack
    function Slider:paintTrack(bb, x, y)
        orig(self, bb, x, y)
        if not flag("slider") then return end
        local accent, cream = num("accent"), num("cream") or num("page")
        if not accent or not cream then return end
        local w, h = self.bar_w, self.dimen.h
        if not w or not h or w <= 0 or h <= 0 then return end
        local span = self.max - self.min
        local ratio = 0
        if span > 0 then
            ratio = (self.value - self.min) / span
            if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
        end
        local thumb = math.min(self.thumb_r, math.floor(h / 2))
        local left, right = x + thumb, x + w - thumb
        if right < left then
            local mid = x + math.floor(w / 2)
            left, right = mid, mid
        end
        local cx = math.floor(left + ratio * (right - left) + 0.5)
        local cy = y + math.floor(h / 2)
        local ring = math.max(1, Theme.px(2))
        fillDisc(bb, cx - thumb, cy - thumb, 2 * thumb + 1, 2 * thumb + 1, Theme.color(accent), thumb)
        local inner = math.max(1, thumb - ring)
        fillDisc(bb, cx - inner, cy - inner, 2 * inner + 1, 2 * inner + 1, Theme.color(cream), inner)
    end
end

local MARKS = {
    check_box = "check",
    check_box_outline_blank = "box",
    radio_button_checked = "radio",
    radio_button_unchecked = "radio_off",
}

local function stroke(bb, x0, y0, x1, y1, color, thick)
    local steps = math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1)
    local r = math.max(1, math.floor(thick / 2))
    for i = 0, steps do
        local t = i / steps
        bb:paintCircle(
            math.floor(x0 + (x1 - x0) * t + 0.5),
            math.floor(y0 + (y1 - y0) * t + 0.5),
            r, color)
    end
end

local function hook_marks()
    local Icon = require("ui.themes.widgets.icon")
    if Icon._yuehua then return end
    Icon._yuehua = true
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Mark = Widget:extend{ kind = "box", size = 22 }
    function Mark:init()
        local box = Theme.px(self.size)
        self.dimen = Geom:new{ w = box, h = box }
    end
    function Mark:paintTo(bb, x, y)
        local box = self.dimen.w
        local pad = math.max(1, math.floor(box * 0.12))
        local side = box - pad * 2
        if side < 4 then return end
        local accent = color_of("accent")
        local cream = color_of("cream", "page")
        local border = color_of("border", "ink")
        if not accent or not cream then return end
        local radius = math.max(2, math.floor(side * 0.22))
        local on = self.kind == "check" or self.kind == "radio"
        if self.kind == "radio" or self.kind == "radio_off" then
            local c = math.floor(box / 2)
            local r = math.floor(side / 2)
            fillDisc(bb, x + c - r, y + c - r, 2 * r + 1, 2 * r + 1, Theme.color(on and accent or cream), r)
            if not on and border then
                bb:paintCircle(x + c, y + c, r, Theme.color(border), math.max(1, Theme.px(1)))
            end
            if on then
                local dot = math.max(1, math.floor(r * 0.38))
                fillDisc(bb, x + c - dot, y + c - dot, 2 * dot + 1, 2 * dot + 1, Theme.color(0xFFFFFF), dot)
            end
            return
        end
        local fill = on and accent or cream
        Box.paintRounded(bb, true, x + pad, y + pad, side, side, Theme.color(fill), radius)
        if not on and border then
            pcall(function()
                Box.paintRing(bb, true, x + pad, y + pad, side, side, 1, Theme.color(border), radius, true)
            end)
        end
        if on then
            local white = Theme.color(0xFFFFFF)
            local x1 = x + pad + math.floor(side * 0.22)
            local y1 = y + pad + math.floor(side * 0.52)
            local x2 = x + pad + math.floor(side * 0.42)
            local y2 = y + pad + math.floor(side * 0.72)
            local x3 = x + pad + math.floor(side * 0.78)
            local y3 = y + pad + math.floor(side * 0.30)
            stroke(bb, x1, y1, x2, y2, white, math.max(2, math.floor(side * 0.12)))
            stroke(bb, x2, y2, x3, y3, white, math.max(2, math.floor(side * 0.12)))
        end
    end
    local orig = Icon.widget
    function Icon.widget(opts)
        local kind = opts and MARKS[opts.name]
        if flag("marks") and kind and not opts.file and opts.size then
            local box = Theme.px(opts.size)
            return CenterContainer:new{
                dimen = Geom:new{ w = box, h = box },
                Mark:new{ kind = kind, size = opts.size },
            }
        end
        return orig(opts)
    end
end

function hook_button()
    local Button = package.loaded["ui.themes.widgets.button"]
    if type(Button) ~= "table" or Button._yuehua then return end
    Button._yuehua = true
    local orig = Button.init
    function Button:init(...)
        orig(self, ...)
        local value = skin()
        local box = self[1]
        if not value or not self.text or not box or not box.style then return end
        local w, h = box.box_w, box.box_h
        -- 工具条上的下拉和短按钮不是稿子里的牌匾。牌匾只留给对话框那种大按钮。
        if self.size == "small" or self.trailing then return end
        if type(w) ~= "number" or type(h) ~= "number" or h < 36 or w < h * 1.6 then return end
        local plaque
        if self.variant == "primary" and type(value.btn_primary) == "string" then
            plaque = "primary"
        elseif self.variant == "normal" and type(value.btn_normal) == "string" then
            plaque = "normal"
        end
        if not plaque then return end
        box.style._plaque = plaque
        box.style.radius = 12
        -- 牌匾四角有纹样。内部边距把字收进纹样里面，外框尺寸不动。
        local extra = math.floor(tonumber(value[plaque == "primary" and "btn_primary_pad" or "btn_normal_pad"]) or 0)
        if extra > 0 and box[1] then
            local t = Theme.current()
            local v = t.button[self.variant]
            local ink = self.enabled and v.ink or t.color.disabled
            box[1] = self:content(t, ink, math.max(1, w - extra * 2))
        end
    end
end

--- 夜间书封右上角「已读」：月读的字形检测按白字算，夜间缎带是浅色，会把整块菱形当成字。
--- 这里只改字形检测，配色仍和月读其他角标一致。白天走月读原版。
local function hook_ribbon()
    local ok, Book = pcall(require, "ui.widgets.book")
    if not ok or type(Book) ~= "table" or Book._yuehua_ribbon then return end
    Book._yuehua_ribbon = true
    local Text = require("ui.themes.widgets.text")
    local gt = require("gettext")
    local orig = Book.readRibbon
    local K = 0.70710678

    local function rotatedInk(ribbon)
        local ts = ribbon.text:getSize()
        local src = Blitbuffer.new(ts.w, ts.h)
        src:fill(Blitbuffer.COLOR_BLACK)
        local white = Text.line("caption", gt("已读"), { color = Blitbuffer.COLOR_WHITE })
        white:paintTo(src, 0, 0)
        white:free()
        local function inked(px, py) return src:getPixel(px, py):getColor8().a > 128 end
        local x0, y0, x1, y1 = ts.w, ts.h, -1, -1
        for j = 0, ts.h - 1 do
            for i = 0, ts.w - 1 do
                if inked(i, j) then
                    x0, y0 = math.min(x0, i), math.min(y0, j)
                    x1, y1 = math.max(x1, i), math.max(y1, j)
                end
            end
        end
        if x1 < x0 then src:free() return {} end
        local sw, sh = x1 - x0 + 1, y1 - y0 + 1
        local dw = math.ceil((sw + sh) * K)
        local size, band = ribbon.dimen.w, ribbon.band
        local ox = math.floor(size / 2 + band / 4 - dw / 2)
        local oy = math.floor(size / 2 - band / 4 - dw / 2)
        local scx, scy, dcx = (sw - 1) / 2, (sh - 1) / 2, (dw - 1) / 2
        local dots = {}
        for j = 0, dw - 1 do
            for i = 0, dw - 1 do
                local fx, fy = i - dcx, j - dcx
                local sx = math.floor(fx * K + fy * K + scx + 0.5) + x0
                local sy = math.floor(-fx * K + fy * K + scy + 0.5) + y0
                if sx >= x0 and sy >= y0 and sx < x0 + sw and sy < y0 + sh and inked(sx, sy) then
                    dots[#dots + 1], dots[#dots + 2] = ox + i, oy + j
                end
            end
        end
        src:free()
        return dots
    end

    function Book.readRibbon(cw)
        local ribbon = orig(cw)
        local orig_paint = ribbon.paintTo
        function ribbon:paintTo(bb, x, y)
            if not require("utils.night").on() then return orig_paint(self, bb, x, y) end
            if not self.night_dots then self.night_dots = rotatedInk(self) end
            local colors = Theme.current().color
            local ink = Blitbuffer.Color8(colors.ink)
            local size, band = self.dimen.w, self.band
            for dy = 0, size - 1 do
                local x1 = math.min(dy + band, size)
                if x1 > dy then bb:paintRect(x + dy, y + dy, x1 - dy, 1, ink) end
            end
            local paper = Blitbuffer.Color8(colors.page)
            local dots = self.night_dots
            for i = 1, #dots, 2 do
                bb:setPixelClamped(x + dots[i], y + dots[i + 1], paper)
            end
        end
        return ribbon
    end
end

--- 夜间 HTML 正文：MuPDF 画的是白纸黑字。夜间把黑字翻成浅色，纸白保持白色（透明叠加时月读会跳过它，露出下面的底）。
--- 挂在 KOReader 的 HtmlBoxWidget 上：月读的 Html 控件、查词、更新说明都经过它。
local function hook_html()
    local ok, Box = pcall(require, "ui/widget/htmlboxwidget")
    if not ok or type(Box) ~= "table" or Box._yuehua_night then return end
    Box._yuehua_night = true
    local ffi = require("ffi")
    local night_bbs = setmetatable({}, { __mode = "k" })

    local function invertInk(bb)
        local kind = bb:getType()
        local bpp = kind == Blitbuffer.TYPE_BBRGB32 and 4 or kind == Blitbuffer.TYPE_BBRGB24 and 3
            or kind == Blitbuffer.TYPE_BB8 and 1 or nil
        if not bpp then return false end
        local data = ffi.cast("uint8_t*", bb.data)
        local stride = tonumber(bb.stride)
        local nch = bpp == 1 and 1 or 3
        for y = 0, bb:getHeight() - 1 do
            local row = y * stride
            for x = 0, bb:getWidth() - 1 do
                local i = row + x * bpp
                local paper = true
                for c = 0, nch - 1 do
                    if data[i + c] < 0xF0 then paper = false end
                end
                if not paper then
                    for c = 0, nch - 1 do
                        -- 反相后压到纸白阈值以下，浅字才不会被当成纸
                        data[i + c] = math.floor((255 - data[i + c]) * 0.9)
                    end
                end
            end
        end
        return true
    end

    local orig = Box._render
    function Box:_render(...)
        local on_ok, on = pcall(function() return require("utils.night").on() end)
        on = on_ok and on or false
        -- 缓存的位图昼夜不对就丢掉重画
        if self.bb and (night_bbs[self.bb] == true) ~= on and self.freeBb then self:freeBb() end
        local result = orig(self, ...)
        local bb = self.bb
        if on and bb and night_bbs[bb] == nil then
            night_bbs[bb] = invertInk(bb) and true or false
        end
        return result
    end
end

function M.install()
    hook_theme()
    hook_text()
    hook_dialog()
    hook_tabs()
    hook_input()
    hook_switch()
    hook_marks()
    hook_ribbon()
    hook_html()
end

return M
