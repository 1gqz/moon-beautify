--[[--
夜间压暗：月读夜间模式不反色，插件自己画的图（屋檐、弹窗底、页签图、纹理）要自己压暗。
dim(src) 夜间返回压暗后的副本（RGB 按月读的夜间系数缩，alpha 不动），白天原样返回。
副本按源位图弱引用缓存，源释放时一起回收；昼夜切换不用清缓存。
--]]

local ffi = require("ffi")
local Blitbuffer = require("ffi/blitbuffer")

local Night = {}

local copies = setmetatable({}, { __mode = "k" })
local flipped = setmetatable({}, { __mode = "k" })

local host_mod
local function host()
    if host_mod == nil then
        local ok, mod = pcall(require, "utils.night")
        host_mod = ok and type(mod) == "table" and mod or false
    end
    return host_mod or nil
end

local screen
local function inverted_screen()
    if screen == nil then
        local ok, dev = pcall(require, "device")
        screen = ok and type(dev) == "table" and dev.screen or false
    end
    return screen and screen.night_mode == true or false
end

--- 阅读器 / 文件管理器里的夜间：KOReader 整屏反色，画什么都会被反一次（红变青，图变底片）。
--- 月读桌面自己画夜间色，屏幕不反色，不走这里。反色的屏幕上，颜色和图都要先反一遍才显示成原样。
---@return boolean
function Night.hardware()
    local night = host()
    if night and night.on() then return false end
    return inverted_screen()
end

local function invertColors(bb)
    local w, h = bb:getWidth(), bb:getHeight()
    if bb:getType() ~= Blitbuffer.TYPE_BBRGB32 then
        bb:invertRect(0, 0, w, h)
        return
    end
    local data = ffi.cast("uint8_t*", bb.data)
    local stride = tonumber(bb.stride)
    for y = 0, h - 1 do
        local row = y * stride
        for x = 0, w - 1 do
            local i = row + x * 4
            for c = 0, 2 do data[i + c] = 255 - data[i + c] end
        end
    end
end

local function darken(bb, keep)
    local w, h = bb:getWidth(), bb:getHeight()
    if bb:getType() ~= Blitbuffer.TYPE_BBRGB32 then
        bb:darkenRect(0, 0, w, h, 1 - keep)
        return
    end
    local data = ffi.cast("uint8_t*", bb.data)
    local stride = tonumber(bb.stride)
    for y = 0, h - 1 do
        local row = y * stride
        for x = 0, w - 1 do
            local i = row + x * 4
            for c = 0, 2 do data[i + c] = math.floor(data[i + c] * keep) end
        end
    end
end

-- 偏白、偏黑的像素互换明暗，其余的压暗。键皮、牌匾的浅底变深，深色字线变浅，彩色不会黑掉。
local function swapContrast(bb, keep)
    local w, h = bb:getWidth(), bb:getHeight()
    local kind = bb:getType()
    local bpp = kind == Blitbuffer.TYPE_BBRGB32 and 4 or kind == Blitbuffer.TYPE_BBRGB24 and 3 or nil
    if not bpp then
        darken(bb, keep)
        return
    end
    local data = ffi.cast("uint8_t*", bb.data)
    local stride = tonumber(bb.stride)
    for y = 0, h - 1 do
        local row = y * stride
        for x = 0, w - 1 do
            local i = row + x * bpp
            local lo = math.min(data[i], data[i + 1], data[i + 2])
            local hi = math.max(data[i], data[i + 1], data[i + 2])
            if lo >= 140 then
                -- 浅米色直接取反会发蓝，按比例缩成暖深色
                -- 纯白键面压得更深；带暖色的底保留一点色相
                local f = (hi - lo) < 12 and 0.14 or 0.34
                for c = 0, 2 do data[i + c] = math.floor(data[i + c] * f) end
            elseif hi <= 70 then
                for c = 0, 2 do data[i + c] = 255 - data[i + c] end
            else
                for c = 0, 2 do data[i + c] = math.floor(data[i + c] * keep) end
            end
        end
    end
end

local scoped
local SWAP = "swap"

--- 临时用「偏白偏黑反色、其余压暗」处理跑 fn。
---@param fn function
function Night.swap(fn)
    local saved = scoped
    scoped = SWAP
    local ok, err = pcall(fn)
    scoped = saved
    if not ok then error(err, 0) end
end

--- 临时换一个压暗系数跑 fn。输入法的浅色键皮要压得比普通图更深，键帽的浅色字才读得出来。
---@param keep number|nil 保留亮度比例，nil 用月读默认
---@param fn function
function Night.with(keep, fn)
    local saved = scoped
    scoped = keep
    local ok, err = pcall(fn)
    scoped = saved
    if not ok then error(err, 0) end
end

local function variant(map, src, key, build)
    local by = map[src]
    if not by then
        by = {}
        map[src] = by
    end
    local hit = by[key]
    if hit then return hit end
    local ok, copy = pcall(function() return src:copy() end)
    if not ok or not copy then return nil end
    build(copy)
    by[key] = copy
    return copy
end

---@param src BlitBuffer
---@return BlitBuffer
function Night.dim(src)
    local night = host()
    if not src then return src end
    if Night.hardware() then
        if not scoped then
            return variant(flipped, src, "flip", invertColors) or src
        end
        return variant(flipped, src, scoped, function(copy)
            if scoped == SWAP then
                swapContrast(copy, 0.42)
            else
                darken(copy, scoped)
            end
            invertColors(copy)
        end) or src
    end
    if not night or not night.on() then return src end
    local keep = scoped or night.FACTOR or 0.6
    if keep == SWAP then
        return variant(copies, src, SWAP, function(copy) swapContrast(copy, 0.42) end) or src
    end
    return variant(copies, src, keep, function(copy) darken(copy, keep) end) or src
end

return Night
