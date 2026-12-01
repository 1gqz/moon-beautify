--[[--
皮肤牌匾的九宫格。弹窗框和按钮牌匾共用这一份。

角按短边等比缩小，直边和中间取源图正中两像素。最近邻会把云纹打成台阶，角用双线性。
hollow 时不铺中间，给图片留出内容。缓存键带文件修改时间，同路径换图会重算。

@module moonbeautify.render.slice
--]]

local lfs = require("libs/libkoreader-lfs")
local Blitbuffer = require("ffi/blitbuffer")

local Slice = {}
local cache = {}

function Slice.smooth(src, width, height)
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

--- src 由调用方解码。path 只用来取修改时间，避免同路径换图仍命中旧牌匾。
function Slice.frame(src, path, width, height, hollow, cap_frac)
    if not src or width < 40 or height < 18 then return nil end
    if type(cap_frac) ~= "number" then cap_frac = 0.42 end
    local rev = lfs.attributes(path, "modification") or 0
    local key = tostring(path) .. "\0" .. rev .. "\0" .. width .. "x" .. height
        .. (hollow and "\0h" or "") .. cap_frac
    local hit = cache[key]
    if hit ~= nil then return hit or nil end
    local sw, sh = src:getWidth(), src:getHeight()
    local function fit_cap(side, limit)
        local cap = math.max(8, math.floor(side * cap_frac))
        return math.min(cap, math.floor((limit - 2) / 2))
    end
    local cap_src = math.min(fit_cap(math.min(sw, sh), sw), fit_cap(math.min(sw, sh), sh))
    local cap = math.min(fit_cap(math.min(width, height), width), fit_cap(math.min(width, height), height))
    if cap_src < 4 or cap < 4 then
        cache[key] = false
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
    cache[key] = out
    return out
end

return Slice
