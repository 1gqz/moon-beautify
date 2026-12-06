--[[--
皮肤牌匾的九宫格。弹窗框和按钮牌匾共用这一份。

角按短边等比缩小，直边和中间取源图正中两像素。缩放走 MuPDF 原生滤波，避免 Lua 逐像素绘制。
hollow 时不铺中间，给图片留出内容。缓存键带文件修改时间，同路径换图会重算。

@module moonbeautify.render.slice
--]]

local lfs = require("libs/libkoreader-lfs")
local Blitbuffer = require("ffi/blitbuffer")

local Slice = {}
local cache = {}
local cache_bytes, cache_tick = 0, 0
local CACHE_BUDGET = 2 * 1024 * 1024

local function remember(key, bb)
    local bytes = tonumber(bb.stride) * bb:getHeight()
    if bytes > CACHE_BUDGET then return end
    while cache_bytes + bytes > CACHE_BUDGET do
        local oldest
        for k, item in pairs(cache) do
            if not oldest or item.used < cache[oldest].used then oldest = k end
        end
        cache_bytes = cache_bytes - cache[oldest].bytes
        cache[oldest] = nil
    end
    cache[key] = { bb = bb, bytes = bytes, used = cache_tick }
    cache_bytes = cache_bytes + bytes
end

function Slice.smooth(src, width, height)
    local sw, sh = src:getWidth(), src:getHeight()
    if sw == width and sh == height then return src end
    return require("ffi/mupdf").scaleBlitBuffer(src, width, height)
end

--- src 由调用方解码。path 只用来取修改时间，避免同路径换图仍命中旧牌匾。
function Slice.frame(src, path, width, height, hollow, cap_frac)
    if not src or width < 40 or height < 18 then return nil end
    if type(cap_frac) ~= "number" then cap_frac = 0.42 end
    local rev = lfs.attributes(path, "modification") or 0
    local key = tostring(path) .. "\0" .. rev .. "\0" .. width .. "x" .. height
        .. (hollow and "\0h" or "") .. cap_frac
    cache_tick = cache_tick + 1
    local hit = cache[key]
    if hit then hit.used = cache_tick return hit.bb end
    local sw, sh = src:getWidth(), src:getHeight()
    local function fit_cap(side, limit)
        local cap = math.max(8, math.floor(side * cap_frac))
        return math.min(cap, math.floor((limit - 2) / 2))
    end
    local cap_src = math.min(fit_cap(math.min(sw, sh), sw), fit_cap(math.min(sw, sh), sh))
    local cap = math.min(fit_cap(math.min(width, height), width), fit_cap(math.min(width, height), height))
    if cap_src < 4 or cap < 4 then
        return nil
    end
    local out = Blitbuffer.new(width, height, src:getType())
    local function piece(dx, dy, pw, ph, sx, sy, piece_w, piece_h)
        if pw < 1 or ph < 1 or piece_w < 1 or piece_h < 1 then return end
        local tmp = Blitbuffer.new(piece_w, piece_h, src:getType())
        tmp:blitFrom(src, 0, 0, sx, sy, piece_w, piece_h)
        local scaled = (piece_w == pw and piece_h == ph) and tmp or Slice.smooth(tmp, pw, ph)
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
    remember(key, out)
    return out
end

return Slice
