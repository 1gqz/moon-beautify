--[[--
装饰层：顶层图片的按需渲染缓存 + 混合工具。

- Deco.frame：把一张图片画在组件内容之上。透明 PNG 保留镂空，不透明图片整张盖住组件。
- 显示方式与组件背景一致：统一按取景选区铺满；没有选区就按整图铺满。
- 渲染结果按（路径 + 选区 + 尺寸 + 彩/灰）缓存，同一素材反复画不重新解码。
- 彩色设备保留 RGB；灰度设备仍走带 alpha 的灰阶缓冲。

@module moonbeautify.render.deco
--]]

local Blitbuffer = require("ffi/blitbuffer")
local RenderImage = require("ui/renderimage")
local Night = require("moonbeautify.render.night")
local Widget = require("ui/widget/widget")
local Geom = require("ui/geometry")
local Color = require("moonbeautify.render.color")

local Bg = require("moonbeautify.render.bg")
local nativeSize = Bg.nativeSize

local Deco = {}

-- 渲染缓存：素材不算大，强引用即可
local cache = {}

--- 把解码出的 bb 规范化成当前设备缓冲类型（彩色 BBRGB32 / 灰度 BB8A）。
--- MuPDF 解码 RGBA PNG 得到的是预乘 BBRGB32，blitFrom 对它是直接拷贝
--- （透明处变纯黑），所以这里统一按像素带 alpha 重写。
---@param bb table 解码结果
---@param w number 输出宽
---@param h number 输出高
---@return table|nil
local function normalize(bb, w, h)
    if not bb then return nil end
    local bw, bh = bb:getWidth(), bb:getHeight()
    local out = Blitbuffer.new(w, h, Color.bbType())
    local sv, ov = Color.view(bb), Color.view(out)
    for y = 0, h - 1 do
        if y < bh then
            for x = 0, w - 1 do
                if x < bw then
                    local r, g, b, a = Color.sampleV(sv, x, y)
                    -- 源图没有透明通道时 sample 给 a=255；有透明则按原 alpha
                    if a > 0 then
                        Color.putV(ov, x, y, r, g, b, a)
                    end
                end
            end
        end
    end
    bb:free()
    return out
end

--- 从已按选区放大解码的源里，居中取 w×h（同类型 alphablitFrom）。
local function placeCrop(src, w, h, sx, sy, sww, shh)
    local out = Blitbuffer.new(w, h, Color.bbType())
    local ox = math.max(0, math.floor((sww - w) / 2))
    local oy = math.max(0, math.floor((shh - h) / 2))
    local bx = math.max(0, math.min(sx + ox, src:getWidth() - w))
    local by = math.max(0, math.min(sy + oy, src:getHeight() - h))
    local ok = pcall(function() out:alphablitFrom(src, 0, 0, bx, by, w, h) end)
    if not ok then pcall(function() out:blitFrom(src, 0, 0, bx, by, w, h) end) end
    src:free()
    return out
end

--- 把图片按取景选区渲染成 w×h，缓存后返回。
---@param path string
---@param w number
---@param h number
---@param focus table|nil { x, y, w, h } 选区（0..1，相对原图）
---@return table|nil blitbuffer
function Deco.render(path, w, h, focus)
    w, h = math.floor(w), math.floor(h)
    if type(path) ~= "string" or path == "" or w < 1 or h < 1 then return nil end
    if type(focus) ~= "table" or not tonumber(focus.w) or not tonumber(focus.h) then
        focus = { x = 0, y = 0, w = 1, h = 1 }
    end
    local fx = math.max(0, math.min(1, tonumber(focus.x) or 0))
    local fy = math.max(0, math.min(1, tonumber(focus.y) or 0))
    local fw = math.max(0.01, math.min(1 - fx, tonumber(focus.w) or 1))
    local fh = math.max(0.01, math.min(1 - fy, tonumber(focus.h) or 1))
    local fkey = "#focus" .. fx .. "," .. fy .. "," .. fw .. "," .. fh
    local key = path .. "@" .. Bg.stamp(path) .. "#" .. fkey .. "#" .. w .. "x" .. h .. "#" .. Color.modeKey()
    local hit = cache[key]
    if hit then return hit end
    local iw, ih = nativeSize(path)
    if not iw or iw < 1 or ih < 1 then return nil end
    local sx, sy = math.floor(fx * iw), math.floor(fy * ih)
    local sww, shh = math.max(1, math.floor(fw * iw)), math.max(1, math.floor(fh * ih))
    local sc = math.max(w / sww, h / shh)
    local cap = math.min(4096 / iw, 4096 / ih)
    if sc > cap then sc = cap end
    local dw, dh = math.max(1, math.ceil(iw * sc)), math.max(1, math.ceil(ih * sc))
    local ok, decoded = pcall(function() return RenderImage:renderImageFile(path, false, dw, dh) end)
    if not ok or not decoded then return nil end
    local norm = normalize(decoded, dw, dh)
    if not norm then return nil end
    local dsx = math.floor(sx * sc)
    local dsy = math.floor(sy * sc)
    local dsw = math.max(1, math.floor(sww * sc))
    local dsh = math.max(1, math.floor(shh * sc))
    local out = placeCrop(norm, w, h, dsx, dsy, dsw, dsh)
    cache[key] = out
    return out
end

--- 顶层图控件：把图片按取景选区画在「内容之上」
local Frame = Widget:extend{}
Frame.is_deco_frame = true

function Frame:getSize()
    return self.dimen
end

function Frame:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    pcall(function()
        local src = Deco.render(self.src, self.dimen.w, self.dimen.h, self.focus)
        if not src then return end
        bb:alphablitFrom(Night.dim(src), x, y, 0, 0, self.dimen.w, self.dimen.h)
    end)
end

function Deco.frame(src, w, h, focus)
    return Frame:new{ dimen = Geom:new{ w = w, h = h }, src = src, focus = focus }
end

function Deco.clear()
    for _k, v in pairs(cache) do
        pcall(function() v:free() end)
    end
    cache = {}
end

return Deco
