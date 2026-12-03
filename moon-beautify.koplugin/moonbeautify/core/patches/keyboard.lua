--[[--
输入法键盘背景 + 按键皮肤/透明度。

两个 hook 点：
  1) CenterContainer.paintTo（整个键盘绘制）：铺背景图
  2) 按键内部 FrameContainer.paintTo（key[1]）：皮肤图 / 关白底 / 半透明提亮。
     必须挂在 FrameContainer 而不是 VirtualKey：点击高亮时 KOReader 用
     widgetRepaint(self[1]) 只重绘按键自身，绕过 VirtualKey.paintTo。
键与键之间的分隔由主题底图和键皮负责，不再画系统黑边框。
候选条是月读 Strip 自己铺的灰底，这里只在它铺底的那一下换成主题底图，
两端翻页键铺功能键皮。不改候选条的词和点击。
bb 是 BlitBuffer 的 cdata。paintRect 在元表上，写到 bb 上会直接崩。
LuaJIT 把 cdata 的 __index 收成了 C 函数，元表也换不了。
画的时候传一个替身：只拦截 paintRect，其余方法仍打到原来的 bb。
不碰 widget 树结构：候选词条依赖 kb[1][1][1][1] 固定链、kb.layout 导航。

@module moonbeautify.core.patches.keyboard
--]]

local Store = require("moonbeautify.core.store")
local Blitbuffer = require("ffi/blitbuffer")
local RenderImage = require("ui/renderimage")
local Night = require("moonbeautify.render.night")

local function hostNight()
    local ok, mod = pcall(require, "utils.night")
    return ok and type(mod) == "table" and mod.on() or false
end

local function lightenLabels(root)
    local Blitbuffer = require("ffi/blitbuffer")
    local light = Blitbuffer.ColorRGB32(0xF5, 0xEB, 0xD8, 0xFF)
    local saved = {}
    local function walk(node, depth)
        if type(node) ~= "table" or depth > 6 then return end
        -- TextWidget 的黑字是类默认值，实例上没有字段，所以不能用 rawget 判断
        if type(node.fgcolor) == "cdata" and node.text ~= nil then
            saved[#saved + 1] = { node, rawget(node, "fgcolor") }
            node.fgcolor = light
        end
        for _, child in ipairs(node) do walk(child, depth + 1) end
    end
    walk(root, 0)
    return function()
        for _, e in ipairs(saved) do e[1].fgcolor = e[2] end
    end
end
local stamp = require("moonbeautify.render.bg").stamp

local M = {}
local mascot_cache = {}

local function align(bb, src)
    if Night.hardware() then return end   -- 反色屏幕上图由 Night.dim 先反一遍，交给 blit 再反回来
    if bb.getInverse and src.getInverse and src.setInverse and src.invertRect
        and bb:getInverse() ~= src:getInverse() then
        src:invertRect(0, 0, src:getWidth(), src:getHeight())
        src:setInverse(bb:getInverse())
    end
end

--- 吉祥物按目标尺寸出一张，结果按路径和尺寸缓存。
local function mascotAt(path, w, h, mirror)
    local key = path .. "\0" .. stamp(path) .. "\0" .. w .. "x" .. h .. (mirror and "\0m" or "")
    local hit = mascot_cache[key]
    if hit then return hit end
    local ok, src = pcall(function()
        return RenderImage:renderImageFile(path, false)
    end)
    if not ok or not src then return nil end
    local bb = src
    if src:getWidth() ~= w or src:getHeight() ~= h then
        bb = src:scale(w, h)
        if bb ~= src then src:free() end
    end
    if mirror then
        local flipped = Blitbuffer.new(w, h, bb:getType())
        flipped:blitFrom(bb, 0, 0, 0, 0, w, h)
        for x = 0, w - 1 do
            flipped:blitFrom(bb, w - 1 - x, 0, x, 0, 1, h)
        end
        bb:free()
        bb = flipped
    end
    mascot_cache[key] = bb
    return bb
end

--- 候选条没词时，中间空档放吉祥物。有候选词就让位，不压字。
local function paintInSlack(bb, strip, path)
    local cells = strip.cells
    if type(cells) ~= "table" then return end
    for _i, cell in ipairs(cells) do
        if cell.word then return end
    end
    local x0, x1, sy, sh
    for _i, cell in ipairs(cells) do
        if cell.tw or cell.word then
            if x0 then break end
        else
            local r = cell.dimen
            if r and r.w and r.w > 0 and r.h and r.h > 0 then
                if not x0 then
                    x0, sy, sh = r.x, r.y, r.h
                end
                x1 = r.x + r.w
            end
        end
    end
    if not x0 or not x1 or x1 - x0 < sh * 2 then return end
    local nw, nh = require("moonbeautify.render.bg").nativeSize(path)
    if not nw or not nh or nh < 1 then return end
    local span = x1 - x0
    local ph = math.max(8, math.floor(sh * 0.92))
    local pw = math.floor(ph * nw / nh)
    local cap = span - 16
    if pw > cap then
        pw = math.max(8, cap)
        ph = math.max(8, math.floor(pw * nh / nw))
    end
    local sprite = mascotAt(path, pw, ph, false)
    if not sprite then return end
    align(bb, sprite)
    local ix = x0 + math.floor((span - pw) / 2)
    local iy = sy + math.floor((sh - ph) / 2)
    bb:alphablitFrom(Night.dim(sprite), ix, iy, 0, 0, pw, ph)
end

function M.install()
    local VK = require("ui/widget/virtualkeyboard")
    if VK._beautify_ime_bg then return end
    VK._beautify_ime_bg = true

    local Regions = require("moonbeautify.core.ime_regions")
    local function imeItem()
        local item = Store.conf().ime_bg
        return type(item) == "table" and item or nil
    end
    local function hasBg(item)
        return item and type(item.src) == "string" and item.src ~= ""
    end
    local function keyAlpha(item)
        local a = item and tonumber(item.key_alpha) or 0
        if a > 100 then a = 100 end
        if a < 0 then a = 0 end
        return a
    end

    local stripHooked = false
    local function hookStrip()
        if stripHooked then return end
        local ok, Strip = pcall(require, "features.ime.strip")
        if not ok or type(Strip) ~= "table" or type(Strip.paintTo) ~= "function" then return end
        stripHooked = true
        -- 候选条贴左边时 dimen.x 是 0。月读用 `not d.x` 判断「还没布局」，
        -- 0 被当成没布局，◀ ▶ 和候选词的点击全部丢掉。
        local orig_event = Strip.handleEvent
        if type(orig_event) == "function" then
            function Strip:handleEvent(event)
                local d = self.dimen
                if not (d and d.x == 0 and self.painted) then
                    return orig_event(self, event)
                end
                d.x = 0.5
                local ok, ret = pcall(orig_event, self, event)
                d.x = 0
                if not ok then error(ret) end
                return ret
            end
        end
        --- 候选翻页优先用单独选的 nav。没选时，功能键皮旁边如果有 ime_nav.png 就用那张。
        local function navSkinOf(item, func_skin)
            local nav = Regions.skin(item, "nav")
            if nav then return nav.src, nav.focus end
            if type(func_skin) ~= "table" or type(func_skin.src) ~= "string" then return nil end
            local alt = func_skin.src:gsub("ime_func%.png$", "ime_nav.png")
            if alt ~= func_skin.src then
                local f = io.open(alt, "rb")
                if f then
                    f:close()
                    return alt, func_skin.focus
                end
            end
            return func_skin.src, func_skin.focus
        end
        local orig = Strip.paintTo
        function Strip:paintTo(bb, x, y)
            local item = imeItem()
            local skin = Regions.skin(item, "func")
            local nav_src, nav_focus = navSkinOf(item, skin)
            local origPaint = type(bb) == "cdata" and bb.paintRect or nil
            if (not hasBg(item) and not skin and not nav_src) or type(origPaint) ~= "function" then
                return orig(self, bb, x, y)
            end
            local d = self.dimen
            local Bg = require("moonbeautify.render.bg")
            local function paintRect(_, px, py, w, h, color, setter)
                -- 整条底：换成键盘底图。两端 ◀ ▶ 用无爪印的键面，箭头还是原来的字。
                if d and w == d.w and h == d.h then
                    if hasBg(item) then
                        pcall(function()
                            Night.swap(function()
                                Bg.layer(item.src, w, h, nil, nil, item.focus):paintTo(bb, px, py)
                            end)
                        end)
                    else
                        origPaint(bb, px, py, w, h, color, setter)
                    end
                    if nav_src then
                        local cells = self.cells
                        local nav = cells and { cells[1], cells[#cells] } or {}
                        for _n, cell in ipairs(nav) do
                            local r = cell and cell.dimen
                            if r and r.w and r.w > 0 and r.h and r.h > 0 then
                                pcall(function()
                                    Night.swap(function()
                                        Bg.layer(nav_src, r.w, r.h, nil, nil, nav_focus, nil, true):paintTo(bb, r.x, r.y)
                                    end)
                                end)
                            end
                        end
                    end
                    return
                end
                -- 底部分割线是系统灰边，主题自己负责分隔。
                if d and h == 1 and w == d.w then return end
                return origPaint(bb, px, py, w, h, color, setter)
            end
            -- 不可翻页的 ◀ ▶ 用系统灰画。灰在淡朱键面上跳，改成墨色。
            local warm = require("ffi/blitbuffer").ColorRGB32(108, 80, 66, 255)
            local function grayArrow(color)
                if type(color) ~= "cdata" or type(color.getColor8) ~= "function" then return false end
                local ok, c = pcall(function() return color:getColor8() end)
                local a = ok and c and c.a
                return a ~= nil and a > 0x80 and a < 0xE0
            end
            local proxy = setmetatable({}, {
                __index = function(_, key)
                    if key == "paintRect" then return paintRect end
                    if key == "colorblitFrom" then
                        return function(_, source, dx, dy, ox, oy, bw, bh, color)
                            if grayArrow(color) then
                                -- 夜间键面已经被压暗，墨色箭头会糊进底里，跟键帽一样用浅色
                                local arrow = hostNight()
                                    and require("ffi/blitbuffer").ColorRGB32(0xF5, 0xEB, 0xD8, 0xFF)
                                    or warm
                                local painted = pcall(function()
                                    bb:colorblitFromRGB32(source, dx, dy, ox, oy, bw, bh, arrow)
                                end)
                                if painted then return end
                            end
                            return bb:colorblitFrom(source, dx, dy, ox, oy, bw, bh, color)
                        end
                    end
                    local v = bb[key]
                    if type(v) ~= "function" then return v end
                    return function(_, ...) return v(bb, ...) end
                end,
            })
            -- 夜间候选字原本是黑字，压在深色条上看不见
            local fixed = {}
            if hostNight() then
                local light = require("ffi/blitbuffer").ColorRGB32(0xF5, 0xEB, 0xD8, 0xFF)
                for _i, cell in ipairs(self.cells or {}) do
                    local fg = cell.fg
                    if type(fg) == "cdata" and fg:getColor8().a < 0x40 then
                        fixed[#fixed + 1] = { cell, fg }
                        cell.fg = light
                    end
                end
            end
            local painted, perr = pcall(orig, self, proxy, x, y)
            for _i, e in ipairs(fixed) do e[1].fg = e[2] end
            if not painted then error(perr, 0) end
            local mascot = item and item.mascot
            if type(mascot) == "string" and mascot ~= "" then
                pcall(paintInSlack, bb, self, mascot)
            end
        end
    end

    -- 不在 VirtualKeyboard:paintTo 里另铺一张底图。
    -- 这个函数拿到的是窗口坐标 (0,0)，dimen 在键盘落到屏幕底之前也停在原点。
    -- 按这俩坐标铺，底图会盖住上半个弹窗，只剩按钮一条缝。
    -- 底图由下面的键盘内容区在自己的绘制坐标上铺。

    local orig_addKeys = VK.addKeys
    VK.addKeys = function(self, ...)
        hookStrip()
        orig_addKeys(self, ...)
        local item = imeItem()
        if hasBg(item) or Regions.anySkin(item) then
            local frame = self[1] and self[1][1]
            if type(frame) == "table" then frame.bordersize = 0 end
        end
        -- 关掉按键点击闪烁：invert() 会画出 focus 高亮（白格子），并在 e-ink 上
        -- 经 yieldToEPDC 保持那一帧，导致"按完格子发白"。有背景或按键美化时逐个关，
        -- 不改 KOReader 全局的 flash_keyboard 设置。
        pcall(function()
            local item = imeItem()
            if not (hasBg(item) or Regions.anySkin(item) or keyAlpha(item) > 0) then return end
            local vg = self[1] and self[1][1] and self[1][1][1] and self[1][1][1][1]
            if type(vg) ~= "table" then return end
            for _i, row in ipairs(vg) do
                if type(row) == "table" then
                    for _j, key in ipairs(row) do
                        if type(key) == "table" then key.flash_keyboard = false end
                    end
                end
            end
        end)
        pcall(function()
            local center = self[1] and self[1][1] and self[1][1][1]
            if not (center and center.paintTo and center.dimen) then return end

            -- 1) 整个键盘绘制时铺背景图
            if not center._beautify_bg then
                center._beautify_bg = true
                local orig_paint = center.paintTo
                center.paintTo = function(widget, bb, x, y)
                    local item = imeItem()
                    local w, h = widget.dimen.w, widget.dimen.h
                    local screen_h = bb:getHeight()
                    -- 只在键盘已经贴到底边时铺。y 还在屏幕上半，说明这次绘制坐标是窗口原点，铺上去会盖住弹窗。
                    if hasBg(item) and w and h and w > 0 and h > 0 and screen_h > 0 and y >= screen_h - h - 32 then
                        pcall(function()
                            Night.swap(function()
                                require("moonbeautify.render.bg").layer(item.src, w, h, nil, nil, item.focus):paintTo(bb, x, y)
                            end)
                            local veil = tonumber(item.veil) or 0
                            if veil > 0 and not hostNight() then bb:lightenRect(x, y, w, h, veil / 100) end
                        end)
                    end
                    return orig_paint(widget, bb, x, y)
                end
            end

            -- 2) 逐个 hook 按键内部 FrameContainer：按分区铺不同键皮。
            --    Color 是 cdata：一律用 rawget + type 判断，不用 == / ~=。
            local vg = center[1]
            if type(vg) ~= "table" then return end
            for _i, row in ipairs(vg) do
                if type(row) == "table" then
                    for _j, key in ipairs(row) do
                        local frame = type(key) == "table" and key[1]
                        if type(frame) == "table" and frame.paintTo and type(rawget(frame, "background")) == "cdata"
                                and not frame._beautify_keyalpha then
                            frame._beautify_keyalpha = true
                            local orig_frame_paint = frame.paintTo
                            frame.paintTo = function(widget, bb, fx, fy)
                                local item = imeItem()
                                local region = Regions.of(key)
                                local skin = Regions.skin(item, region)
                                local alpha = keyAlpha(item)
                                local bg = rawget(widget, "background")
                                -- FrameContainer 的 dimen 是 paintTo 里才写上的。键盘通常只画一次，
                                -- 第一次 dimen 还是 nil，键皮被跳过，只剩键盘底图从缝里露出来。
                                local d = widget.dimen
                                if not (d and d.w and d.w > 0 and d.h and d.h > 0) then
                                    d = widget:getSize()
                                end
                                if (skin or alpha > 0) and type(bg) == "cdata" and d and d.w > 0 and d.h > 0 then
                                    if skin then
                                        pcall(function()
                                            Night.swap(function()
                                                require("moonbeautify.render.bg").layer(
                                                    skin.src, d.w, d.h, nil, nil, skin.focus, nil, true
                                                ):paintTo(bb, fx, fy)
                                            end)
                                        end)
                                    end
                                    if alpha > 0 then
                                        local white = (100 - alpha) / 100 * 0.4
                                        if white > 0 and not hostNight() then
                                            pcall(function() bb:lightenRect(fx, fy, d.w, d.h, white) end)
                                        end
                                    end
                                    -- 关白底。不画内边框：格子线由主题底图和键皮负责。
                                    local saved_bg = bg
                                    widget.background = false
                                    -- 夜间键皮变深，键帽字（系统画黑色）要改成浅色
                                    local restore = hostNight() and lightenLabels(widget) or nil
                                    local ok, err = pcall(orig_frame_paint, widget, bb, fx, fy)
                                    if restore then restore() end
                                    widget.background = saved_bg
                                    if not ok then error(err) end
                                else
                                    return orig_frame_paint(widget, bb, fx, fy)
                                end
                            end
                        end
                    end
                end
            end
        end)
    end
end

return M
