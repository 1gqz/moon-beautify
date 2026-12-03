--[[--
彩色 / 灰度设备统一像素读写。

吧唧、花边、倾斜相框以前一律 getColor8() 写 BB8A——彩色屏上也像「遗照」。
这里按 Screen:isColorEnabled() 选 BBRGB32 或 BB8A，采样与写入走同一套接口。

@module moonbeautify.render.color
--]]

local ffi = require("ffi")
local Blitbuffer = require("ffi/blitbuffer")

local Color = {}

local T_RGB32 = Blitbuffer.TYPE_BBRGB32
local T_8A = Blitbuffer.TYPE_BB8A
local floor = math.floor

local C8 = Blitbuffer.Color8
local C8A = Blitbuffer.Color8A
local RGB = Blitbuffer.ColorRGB32

--- 当前是否按彩色渲染（跟 KOReader color_rendering / 彩墨开关走）
local screen
function Color.enabled()
    if screen == nil then
        local ok, dev = pcall(require, "device")
        screen = ok and type(dev) == "table" and dev.screen or false
    end
    return screen and screen.isColorEnabled and screen:isColorEnabled() or false
end

--- 缓冲类型：彩色 BBRGB32，灰度 BB8A（保留透明）
function Color.bbType()
    return Color.enabled() and Blitbuffer.TYPE_BBRGB32 or Blitbuffer.TYPE_BB8A
end

--- 缓存键后缀，避免彩/灰切换后命中错误缓冲
function Color.modeKey()
    return Color.enabled() and "c" or "g"
end

local function clamp(v)
    if v < 0 then return 0 end
    if v > 255 then return 255 end
    return math.floor(v)
end

--- 亮度偏移（倒角用）：各通道加减同一 delta
function Color.shade(r, g, b, delta)
    return clamp(r + delta), clamp(g + delta), clamp(b + delta)
end

--- 从源图采样；彩色返回 r,g,b,a，灰度也返回四元组（r=g=b=灰）
---@param sbb table
---@param x number
---@param y number
---@return number, number, number, number
function Color.sample(sbb, x, y)
    local w, h = sbb:getWidth(), sbb:getHeight()
    if x < 0 then x = 0 elseif x > w - 1 then x = w - 1 end
    if y < 0 then y = 0 elseif y > h - 1 then y = h - 1 end
    x, y = floor(x), floor(y)
    local color = Color.enabled()
    -- 逐像素调用，常见的两种缓冲直接读内存，不走 getPixel + pcall（慢一两个数量级）
    if sbb:getRotation() == 0 and sbb:getInverse() == 0 then
        local kind = sbb:getType()
        if kind == T_RGB32 and color then
            local data = ffi.cast("uint8_t*", sbb.data)
            local i = y * tonumber(sbb.stride) + x * 4
            return data[i], data[i + 1], data[i + 2], data[i + 3]
        elseif kind == T_8A then
            local data = ffi.cast("uint8_t*", sbb.data)
            local i = y * tonumber(sbb.stride) + x * 2
            local g = data[i]
            return g, g, g, data[i + 1]
        end
    end
    local px = sbb:getPixel(x, y)
    if color then
        local ok, c = pcall(function() return px:getColorRGB32() end)
        if ok and c then
            local a = 255
            if c.getAlpha then
                local ok_a, av = pcall(function() return c:getAlpha() end)
                if ok_a and av then a = av end
            elseif c.alpha ~= nil then
                a = c.alpha
            end
            return c:getR(), c:getG(), c:getB(), a
        end
    end
    local g = px:getColor8().a
    local a = 255
    local ok, ca = pcall(function() return px:getColor8A() end)
    if ok and ca and ca.alpha ~= nil then a = ca.alpha end
    return g, g, g, a
end

--- 逐像素循环用的视图：先把指针、步长、宽高取好，循环里不再走方法调用。
--- 缓冲类型认不出（或有旋转 / 反色标志）时 raw 为 nil，采样与写入退回 Color.sample / Color.put。
---@param bb table
---@return table
function Color.view(bb)
    local v = { bb = bb, w = bb:getWidth(), h = bb:getHeight() }
    if bb:getRotation() == 0 and bb:getInverse() == 0 then
        local kind = bb:getType()
        v.stride = tonumber(bb.stride)
        if kind == T_RGB32 then
            v.raw, v.bpp = ffi.cast("uint8_t*", bb.data), 4
        elseif kind == T_8A then
            v.raw, v.bpp = ffi.cast("uint8_t*", bb.data), 2
        end
    end
    v.color = Color.enabled()
    return v
end

---@param v table Color.view 的结果
---@return number, number, number, number r, g, b, a
function Color.sampleV(v, x, y)
    local w, h = v.w, v.h
    if x < 0 then x = 0 elseif x > w - 1 then x = w - 1 end
    if y < 0 then y = 0 elseif y > h - 1 then y = h - 1 end
    local raw = v.raw
    if raw then
        x, y = floor(x), floor(y)
        if v.bpp == 4 then
            if v.color then
                local i = y * v.stride + x * 4
                return raw[i], raw[i + 1], raw[i + 2], raw[i + 3]
            end
        else
            local i = y * v.stride + x * 2
            local g = raw[i]
            return g, g, g, raw[i + 1]
        end
    end
    return Color.sample(v.bb, x, y)
end

---@param v table Color.view 的结果
function Color.putV(v, x, y, r, g, b, a)
    local raw = v.raw
    if not raw then return Color.put(v.bb, x, y, r, g, b, a) end
    x, y = floor(x), floor(y)
    if x < 0 or x >= v.w or y < 0 or y >= v.h then return end
    if a == nil then a = 255 end
    if a <= 0 then return end
    if r < 0 then r = 0 elseif r > 255 then r = 255 end
    if g < 0 then g = 0 elseif g > 255 then g = 255 end
    if b < 0 then b = 0 elseif b > 255 then b = 255 end
    r, g, b = floor(r), floor(g), floor(b)
    if v.bpp == 4 then
        local i = y * v.stride + x * 4
        raw[i], raw[i + 1], raw[i + 2], raw[i + 3] = r, g, b, a
    else
        local i = y * v.stride + x * 2
        raw[i] = floor(0.299 * r + 0.587 * g + 0.114 * b)
        raw[i + 1] = a >= 255 and 255 or a
    end
end

--- 写像素；彩色写 RGB32，灰度写 Color8 / Color8A
---@param bb table
---@param x number
---@param y number
---@param r number
---@param g number
---@param b number
---@param a number|nil
function Color.put(bb, x, y, r, g, b, a)
    x, y = floor(x), floor(y)
    local bw, bh = bb:getWidth(), bb:getHeight()
    if x < 0 or x >= bw or y < 0 or y >= bh then return end
    a = a == nil and 255 or a
    if a <= 0 then return end
    r, g, b = clamp(r), clamp(g), clamp(b)
    local kind = bb:getType()
    if bb:getRotation() == 0 and bb:getInverse() == 0 and (kind == T_RGB32 or kind == T_8A) then
        local data = ffi.cast("uint8_t*", bb.data)
        local stride = tonumber(bb.stride)
        if kind == T_RGB32 then
            local i = y * stride + x * 4
            data[i], data[i + 1], data[i + 2], data[i + 3] = r, g, b, a
        else
            local i = y * stride + x * 2
            data[i] = clamp(0.299 * r + 0.587 * g + 0.114 * b)
            data[i + 1] = a >= 255 and 255 or a
        end
        return
    end
    if kind == Blitbuffer.TYPE_BBRGB32 then
        bb:setPixel(x, y, RGB(r, g, b, a))
        return
    end
    local gray = clamp(0.299 * r + 0.587 * g + 0.114 * b)
    if a >= 255 then
        bb:setPixel(x, y, C8(gray))
    else
        bb:setPixel(x, y, C8A(gray, a))
    end
end

--- 按灰度亮度写（光环 / 特效点）
function Color.putGray(bb, x, y, v, a)
    v = clamp(v)
    Color.put(bb, x, y, v, v, v, a)
end

return Color
