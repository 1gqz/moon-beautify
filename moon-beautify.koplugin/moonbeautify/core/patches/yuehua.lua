--[[--
控件皮肤。月华是美化组件，皮肤是主题包里的一项配置，宫墙只是其中一套。

ext.beautify.skin 有内容才画。颜色、圆角、屋檐图、进度头都从这张表读，
路径是主题 assets 换好的绝对路径或 ./ 相对路径，不读插件自带 assets。
没配的键沿用用户当前的界面风格。ui_theme 本身不改。

  page/ink/accent/muted/faint/disabled/gold/cream/track/border/dialog/card/selected
  radius / dialog_radius / progress_height / tile / mark
  roof         弹窗屋檐图
  btn_primary  主按钮牌匾
  btn_normal   次按钮牌匾
  tab_roof     底栏一整条屋檐，铺在底栏顶上
  tab_selected 底栏选中格的角花框。中心是平的，图标和文字画在上面
  knob         进度条尽头的图。只盖在高度够大的条上，列表细条不盖
  switch  true 时行尾画胶囊开关
  input   true 时输入框改成胶囊描边
  tab     "roof" 底栏一条屋檐加选中格角花框；"fill" 选中格铺 accent
  title   "ink" 时标题用 ink，不跟彩色主题色
  slider  true 时滑块拇指改成实心圆
  marks   true 时复选框和单选改成圆角方块 / 圆点，不再用字体图标

@module moonbeautify.core.patches.yuehua
--]]

local RenderImage = require("ui/renderimage")
local Blitbuffer = require("ffi/blitbuffer")
local Theme = require("ui.themes")

local M = {}
local orig_current
local hook_slider
local hook_button

local function skin()
    local ok, conf = pcall(function()
        return require("moonbeautify.core.store").conf()
    end)
    local value = ok and type(conf) == "table" and conf.skin or nil
    if type(value) ~= "table" or next(value) == nil then return nil end
    return value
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
    if num("progress_fill") then put("progress", "fill", num("progress_fill")) end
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
    put("progress", "track", num("progress_track") or num("track"))
    put("selected", "bg", num("selected"))
    if num("ink") then put("selected", "ink", num("ink")) end
    if value.mark ~= nil then tokens.selected.mark = value.mark end
    if num("radius") then tokens.control.radius = num("radius") end
    if num("dialog_radius") then tokens.dialog.radius = num("dialog_radius") end
    if num("progress_height") then tokens.progress.height = num("progress_height") end
    if type(value.tile) == "string" then tokens.tile.shape = value.tile end
    return tokens
end

local function face()
    local value = skin()
    if not value then return nil end
    local id = Theme.id()
    local sig = signature(value, id)
    if cached and cached_sig == sig then
        cached.id = id
        return cached
    end
    cached = apply_skin(orig_current(), value)
    cached_sig = sig
    return cached
end

local function hook_theme()
    if Theme._palace_skin then return end
    Theme._palace_skin = true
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
    if bb.getInverse and src.getInverse and src.setInverse and src.invertRect
        and bb:getInverse() ~= src:getInverse() then
        src:invertRect(0, 0, src:getWidth(), src:getHeight())
        src:setInverse(bb:getInverse())
    end
end

local function blit(bb, src, dx, dy)
    align(bb, src)
    local w, h = src:getWidth(), src:getHeight()
    local ok = pcall(function() bb:alphablitFrom(src, dx, dy, 0, 0, w, h) end)
    if not ok then pcall(function() bb:blitFrom(src, dx, dy, 0, 0, w, h) end) end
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

local function image(path)
    if type(path) ~= "string" or path == "" then return nil end
    local hit = images[path]
    if hit ~= nil then return hit or nil end
    local bb = load_image(path)
    images[path] = bb or false
    return bb
end

local function roof_image()
    local value = skin()
    return value and image(value.roof) or nil
end

--- 屋檐按面板宽度等比铺。卷边画在图的两端，贴着框角。再加宽会把卷边甩出框外。
local function roof_for(width)
    local src = roof_image()
    local path = skin() and skin().roof or ""
    if not src or width < 80 then return nil end
    local sw, sh = src:getWidth(), src:getHeight()
    local dw = width
    local dh = math.max(8, math.floor(sh * dw / sw))
    local key = path .. "\0" .. dw
    local hit = roof_cache[key]
    if hit then return hit end
    local scaled = src:scale(dw, dh)
    roof_cache[key] = scaled
    return scaled
end

local knob_cache = {}

local function knob_for(size)
    local path = skin() and skin().knob
    local src = image(path)
    if not src or size < 8 then return nil end
    local key = path .. "\0" .. size
    local hit = knob_cache[key]
    if hit then return hit end
    local scaled = src:scale(size, size)
    knob_cache[key] = scaled
    return scaled
end

--- 牌匾裁切再拼。四角（云纹和圆角）按短边等比贴，不拉扁。
--- 直边和中间只取源图正中两像素：花纹不在这块里，拉开也只是纯色。
local frame_cache = {}

local function frame_for(path, width, height)
    local src = image(path)
    if not src or width < 40 or height < 18 then return nil end
    local key = path .. "\0" .. width .. "x" .. height
    local hit = frame_cache[key]
    if hit then return hit end
    local sw, sh = src:getWidth(), src:getHeight()
    local function fit_cap(side, limit)
        local cap = math.max(8, math.floor(side * 0.42))
        return math.min(cap, math.floor((limit - 4) / 2))
    end
    local cap_src = math.min(fit_cap(math.min(sw, sh), sw), fit_cap(math.min(sw, sh), sh))
    local cap = math.min(fit_cap(math.min(width, height), width), fit_cap(math.min(width, height), height))
    if cap_src < 4 or cap < 4 then return nil end
    local out = Blitbuffer.new(width, height, src:getType())
    local function piece(dx, dy, pw, ph, sx, sy, piece_w, piece_h)
        if pw < 1 or ph < 1 or piece_w < 1 or piece_h < 1 then return end
        local tmp = Blitbuffer.new(piece_w, piece_h, src:getType())
        tmp:blitFrom(src, 0, 0, sx, sy, piece_w, piece_h)
        local scaled = (piece_w == pw and piece_h == ph) and tmp or tmp:scale(pw, ph)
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
    piece(cap, cap, mid_w, mid_h, mx, my, 2, 2)
    frame_cache[key] = out
    return out
end

local width_cache = {}

local function fit_width(path, width)
    local src = image(path)
    if not src or width < 16 then return nil end
    local key = path .. "\0w" .. width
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
            local frame = type(path) == "string" and frame_for(path, bw, bh)
            if frame then
                pcall(blit, bb, frame, x, y)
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
        -- 统计卡、小卡：稿子是朱红外框、金内线。整屏设置页用的也是 card，按尺寸跳过。
        if tokens and self.style == tokens.card then
            local cw, ch = self.box_w, self.box_h
            local screen_w = require("device").screen:getWidth()
            if type(cw) == "number" and type(ch) == "number"
                and cw >= 96 and ch >= 48 and cw < screen_w * 0.92 and ch < 220 then
                local accent = num("accent")
                local radius = math.min(Theme.px(self.style.radius or 0), math.floor(math.min(cw, ch) / 2))
                if accent then
                    pcall(function()
                        bb:paintBorderRGB32(x, y, cw, ch, 2, Theme.color(accent), radius, true)
                    end)
                end
                local gold = num("gold")
                local inset = 5
                if gold and cw > inset * 2 + 8 and ch > inset * 2 + 8 then
                    pcall(function()
                        bb:paintBorderRGB32(x + inset, y + inset, cw - inset * 2, ch - inset * 2,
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
                bb:paintBorderRGB32(x + inset, y + inset, w - inset * 2, h - inset * 2,
                    1, Theme.color(gold), inner, true)
            end)
        end
        local roof = roof_for(w)
        if not roof then return end
        local rh, rw = roof:getHeight(), roof:getWidth()
        -- 梁的下沿压住面板顶边，熊猫留在框外。贴顶输入框会把面板下移这段高度。
        local overlap = math.max(8, math.floor(rh * 0.22))
        local ry = y - rh + overlap
        if ry < 0 then ry = 0 end
        pcall(blit, bb, roof, x + math.floor((w - rw) / 2), ry)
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
        self.panel_y = (self.panel_y or 0) + rh - math.max(8, math.floor(rh * 0.22))
    end
end

local function hook_progress()
    local Progress = require("ui.themes.widgets.progress")
    if Progress._yuehua then return end
    Progress._yuehua = true
    local orig = Progress.paintTo
    Progress.paintTo = function(self, bb, x, y)
        orig(self, bb, x, y)
        if not skin() or type(skin().knob) ~= "string" then return end
        local w, h = self.dimen.w, self.dimen.h
        -- 稿子里熊猫只在单独的大进度条上。列表和在读卡是细条，高度就这一个，盖上去就不像稿子。
        -- 进度弹窗的条是细的，但那就是用户要换的点位，单独放行。
        if not self._yuehua_knob and (w < 160 or h < 40) then return end
        local size = h >= 40 and math.floor(h * 1.8) or math.max(22, math.floor(h * 2.4))
        local knob = knob_for(size)
        if not knob then return end
        local fill = math.floor(w * (self.percent or 0) / 100)
        local left = math.floor(size / 2)
        local cx = x + math.max(left, math.min(w - left, fill))
        local cy = y + math.floor(h / 2)
        pcall(blit, bb, knob, cx - left, cy - left)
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
                            bb:paintRoundedRectRGB32(x, y, bw, bh, Theme.color(fill), 0)
                        end)
                    end
                    local iy, ih = y + top, math.max(1, bh - top)
                    if on and accent then
                        pcall(function()
                            bb:paintRoundedRectRGB32(x, iy, bw, ih, Theme.color(accent), 4)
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
            local function medallion(path)
                -- 四周留一圈，选中格才能垫出比按钮更大的圆盘。
                local halo = math.max(8, math.floor(box_w * 0.07))
                local inner = math.max(1, box_w - halo * 2)
                return CenterContainer:new{
                    dimen = Geom:new{ w = box_w, h = box_h },
                    Image.widget{
                        src = path, width = inner, height = inner,
                        stretch = false, style = {}, fallback = "",
                    },
                }
            end
            function Icon.widget(spec)
                local path = image_path(spec)
                if not path or not box_w then return orig_widget(spec) end
                return medallion(path)
            end
            function Icon.label(spec)
                local path = image_path(spec)
                if not path or not box_w then return orig_label(spec) end
                local icon = medallion(path)
                if value.tab_text == false or not spec.text then return icon end
                local text = Text.tint(TextWidget:new{
                    text = spec.text,
                    face = Theme.face(spec.face or "xx_smallinfofont", spec.font_size or 12),
                    fgcolor = spec.text_color or spec.color,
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
            -- 选中格原来铺一整块底色，红墙上就是一块浅粉。改成只在按钮后面垫一个更大的圆盘。
            local function paint_selected(self, bb, x, y)
                if self.dimen then self.dimen.x, self.dimen.y = x, y end
                local child = self[1]
                if not child or not child.paintTo then return end
                local bw, bh = self.box_w, self.box_h
                local cs = child:getSize()
                local ix = x + math.floor((bw - cs.w) / 2)
                local iy = y + math.floor((bh - cs.h) / 2)
                local plate = math.min(cs.w, cs.h, bw, bh)
                local px = x + math.floor((bw - plate) / 2)
                local py = iy + math.floor((cs.h - plate) / 2)
                local radius = math.floor(plate / 2)
                local cream = num("cream") or num("page")
                local ink = num("ink")
                if cream then
                    pcall(function()
                        bb:paintRoundedRectRGB32(px, py, plate, plate, Theme.color(cream), radius)
                    end)
                end
                if ink then
                    pcall(function()
                        bb:paintBorderRGB32(px, py, plate, plate,
                            math.max(3, math.floor(plate * 0.03)), Theme.color(ink), radius, true)
                    end)
                end
                child:paintTo(bb, ix, iy)
            end
            local function walk(node)
                if type(node) ~= "table" then return end
                local style = node.style
                if style and node.paintTo == Box.paintTo and style.border == 0 and style.bg ~= nil then
                    node.paintTo = paint_selected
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
    if not flag("input") then return end
    local bg = num("cream") or num("page")
    local border = num("border") or num("ink")
    if not bg or not border then return end
    for _i, frame in ipairs(input.frames or {}) do
        local style = frame.style
        if type(style) == "table" then
            style.bg = bg
            style.border_color = border
            style.border = math.max(2, style.border or 0)
            local h = frame.box_h or 0
            if h > 0 then style.radius = math.floor(h / 2) end
        end
    end
end

local function hook_input()
    local Input = require("ui.themes.widgets.input")
    if Input._yuehua then return end
    Input._yuehua = true
    local orig_init = Input.init
    function Input:init(...)
        orig_init(self, ...)
        if flag("input") then dress_fields(self) end
    end
    local orig_focus = Input.onSwitchFocus
    function Input:onSwitchFocus(input)
        orig_focus(self, input)
        if flag("input") then dress_fields(self) end
    end
end

local function hook_switch()
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local Switch = Widget:extend{ on = false }
    function Switch:init()
        self.dimen = Geom:new{ w = Theme.px(40), h = Theme.px(22) }
    end
    function Switch:paintTo(bb, x, y)
        local w, h = self.dimen.w, self.dimen.h
        local on_color = num("accent") or 0xC64A2E
        local off_color = num("cream") or num("page") or 0xFFF8EE
        local track = self.on and on_color or off_color
        local color = Theme.color(track)
        local radius = math.floor(h / 2)
        if track > 0xFF then
            bb:paintRoundedRectRGB32(x, y, w, h, color, radius)
        else
            bb:paintRoundedRect(x, y, w, h, color, radius)
        end
        if not self.on then
            local border = num("border") or num("ink")
            if border then
                pcall(function()
                    bb:paintBorderRGB32(x, y, w, h, 1, Theme.color(border), radius, true)
                end)
            end
        end
        local knob = h - Theme.px(4)
        local kx = self.on and (x + w - knob - Theme.px(2)) or (x + Theme.px(2))
        local ky = y + math.floor((h - knob) / 2)
        bb:paintRoundedRectRGB32(kx, ky, knob, knob, Theme.color(0xFFFFFF), math.floor(knob / 2))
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
        bb:paintCircle(cx, cy, thumb, Theme.color(accent))
        bb:paintCircle(cx, cy, math.max(1, thumb - ring), Theme.color(cream))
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
        local accent = num("accent") or 0xC64A2E
        local cream = num("cream") or num("page") or 0xFFF8EE
        local border = num("border") or num("ink") or 0x8B5A3C
        local radius = math.max(2, math.floor(side * 0.22))
        local on = self.kind == "check" or self.kind == "radio"
        if self.kind == "radio" or self.kind == "radio_off" then
            local c = math.floor(box / 2)
            local r = math.floor(side / 2)
            bb:paintCircle(x + c, y + c, r, Theme.color(on and accent or cream))
            if not on and border then
                bb:paintCircle(x + c, y + c, r, Theme.color(border), math.max(1, Theme.px(1)))
            end
            if on then
                bb:paintCircle(x + c, y + c, math.max(1, math.floor(r * 0.38)), Theme.color(0xFFFFFF))
            end
            return
        end
        local fill = on and accent or cream
        bb:paintRoundedRectRGB32(x + pad, y + pad, side, side, Theme.color(fill), radius)
        if not on and border then
            pcall(function()
                bb:paintBorderRGB32(x + pad, y + pad, side, side, 1, Theme.color(border), radius, true)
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

function M.install()
    hook_theme()
    hook_text()
    hook_dialog()
    hook_progress()
    hook_tabs()
    hook_input()
    hook_switch()
    hook_marks()
end

return M
