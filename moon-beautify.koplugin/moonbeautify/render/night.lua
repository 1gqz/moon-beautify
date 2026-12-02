--[[--
夜间压暗：月读夜间模式不反色，插件自己画的图（屋檐、弹窗底、页签图、纹理）要自己压暗。
dim(src) 夜间返回压暗后的副本（RGB 按月读的夜间系数缩，alpha 不动），白天原样返回。
副本按源位图弱引用缓存，源释放时一起回收；昼夜切换不用清缓存。
--]]

local ffi = require("ffi")
local Blitbuffer = require("ffi/blitbuffer")

local Night = {}

local copies = setmetatable({}, { __mode = "k" })

local function host()
    local ok, mod = pcall(require, "utils.night")
    if ok and type(mod) == "table" then return mod end
    return nil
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

---@param src BlitBuffer
---@return BlitBuffer
function Night.dim(src)
    local night = host()
    if not src or not night or not night.on() then return src end
    local hit = copies[src]
    if hit then return hit end
    local ok, copy = pcall(function() return src:copy() end)
    if not ok or not copy then return src end
    darken(copy, night.FACTOR or 0.6)
    copies[src] = copy
    return copy
end

return Night
