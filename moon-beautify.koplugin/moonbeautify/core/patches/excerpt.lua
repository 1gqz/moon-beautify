--[[--
首页书摘。皮肤配了 excerpt 图时，用这张卡片代替原来的纯文字。

图是宫墙摘录那张：梅花、山水、框。正文、引号、署名画在图上，
句子还是全库随机划线。没配图就沿用月读原来的排法。

@module moonbeautify.core.patches.excerpt
--]]

local Geom = require("ui/geometry")
local RenderImage = require("ui/renderimage")
local Night = require("moonbeautify.render.night")
local stamp = require("moonbeautify.render.bg").stamp
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Theme = require("ui.themes")
local Text = require("ui.themes.widgets.text")

local M = {}

local frames = {}

local function skin()
    local ok, value = pcall(function()
        return require("moonbeautify.core.store").skin()
    end)
    return ok and value or nil
end

local function frame_path()
    local value = skin()
    local path = value and value.excerpt
    if type(path) ~= "string" or path == "" then return nil end
    return path
end

local function image(path)
    if type(path) ~= "string" or path == "" then return nil end
    local rev = stamp(path)
    local hit = frames[path]
    if type(hit) == "table" and hit.rev == rev then return hit.bb end
    if type(hit) == "table" and hit.bb and hit.bb.free then hit.bb:free() end
    local ok, bb = pcall(function()
        return RenderImage:renderImageFile(path, false)
    end)
    if not ok or not bb then
        frames[path] = nil
        return nil
    end
    frames[path] = { rev = rev, bb = bb }
    return bb
end

local scaled = {}

local function frame_for(path, width, height)
    local src = image(path)
    if not src or width < 16 or height < 16 then return nil end
    local key = path .. "\0" .. stamp(path) .. "\0" .. width .. "x" .. height
    local hit = scaled[key]
    if hit then return hit end
    local sw, sh = src:getWidth(), src:getHeight()
    local scale = math.min(width / sw, height / sh)
    local dw = math.max(1, math.floor(sw * scale))
    local dh = math.max(1, math.floor(sh * scale))
    local out = src:scale(dw, dh)
    scaled[key] = out
    return out
end

local function align(bb, src)
    if Night.hardware() then return end   -- 反色屏幕上图由 Night.dim 先反一遍，交给 blit 再反回来
    if bb.getInverse and src.getInverse and src.setInverse and src.invertRect
        and bb:getInverse() ~= src:getInverse() then
        src:invertRect(0, 0, src:getWidth(), src:getHeight())
        src:setInverse(bb:getInverse())
    end
end

local function blit(bb, src, x, y)
    align(bb, src)
    local w, h = src:getWidth(), src:getHeight()
    local ok = pcall(function() bb:alphablitFrom(Night.dim(src), x, y, 0, 0, w, h) end)
    if not ok then pcall(function() bb:blitFrom(src, x, y, 0, 0, w, h) end) end
end

--- 署名：来源优先，否则 —— 作者 · 书名。
---@param quote table
---@return string
local function attribution(quote)
    if type(quote.source) == "string" and quote.source ~= "" then
        if quote.source:match("^——") then return quote.source end
        return "—— " .. quote.source
    end
    local author = type(quote.author) == "string" and quote.author or ""
    local title = type(quote.title) == "string" and quote.title or ""
    if author ~= "" and title ~= "" then return "—— " .. author .. " · " .. title end
    if author ~= "" then return "—— " .. author end
    if title ~= "" then return "—— " .. title end
    return ""
end

--- 物理像素换回字号。Theme.face 还会再乘一次界面缩放。
---@param px number
---@return number
local function logical(px)
    local unit = math.max(1, Theme.px(100))
    return math.max(14, math.floor(px * 100 / unit))
end

local Frame = WidgetContainer:extend{
    w = 0,
    h = 0,
    path = "",
    places = nil,
}

function Frame:init()
    self.dimen = Geom:new{ w = self.w, h = self.h }
end

function Frame:getSize()
    return self.dimen
end

function Frame:paintTo(bb, x, y)
    local card = frame_for(self.path, self.w, self.h)
    local ox, oy, dw, dh = 0, 0, self.w, self.h
    if card then
        dw, dh = card:getWidth(), card:getHeight()
        ox = math.floor((self.w - dw) / 2)
        oy = math.floor((self.h - dh) / 2)
        blit(bb, card, x + ox, y + oy)
    end
    for _i, place in ipairs(self.places or {}) do
        local widget = place.widget
        local size = widget:getSize()
        local px = x + ox + math.floor(place.fx * dw)
        local py = y + oy + math.floor(place.fy * dh)
        if place.right then
            px = x + ox + math.floor((place.fx + place.fw) * dw) - size.w
        end
        widget:paintTo(bb, px, py)
    end
end

local function build(self, path)
    local opts = self.opts or {}
    local width = math.floor(opts.width or 0)
    local height = math.floor(opts.height or 0)
    if width < 16 or height < 16 then return nil end
    self.current = self.current or self:sample()
    local quote = self.current or {}
    local theme = Theme.current()
    local src = image(path)
    -- 字号和换行宽度跟画出来的卡片走，不跟槽走。槽比卡片宽时，按槽宽排的字会盖住梅花和山水。
    local card_w, card_h = width, height
    if src then
        local scale = math.min(width / src:getWidth(), height / src:getHeight())
        card_w = math.max(1, math.floor(src:getWidth() * scale))
        card_h = math.max(1, math.floor(src:getHeight() * scale))
    end
    local mark_px = math.floor(card_h * 0.20)
    local body_px = math.floor(card_h * 0.078)
    local attr_px = math.floor(card_h * 0.052)
    local pad = 0
    local skin_value = skin()
    if skin_value then
        pad = math.floor(tonumber(skin_value.excerpt_pad) or 0)
        if pad < 0 then pad = 0 end
    end
    local shift = math.min(0.15, pad / math.max(1, card_w))
    local text_w = math.max(8, math.floor(card_w * 0.56) - pad * 2)
    local mark = Text.line("hero", "「", {
        face = Text.face("hero", logical(mark_px)),
        color = theme.color.accent,
        bold = true,
    })
    local body = Text.box("body", quote.text or "", text_w, {
        max_lines = 2,
        align = "left",
        transparent = true,
        bold = false,
        color = theme.color.ink,
        face = Text.face("body", logical(body_px)),
    })
    local places = {
        { widget = mark, fx = 0.06 + shift, fy = 0.12 },
        { widget = body, fx = 0.20 + shift, fy = 0.18 },
    }
    local kids = { mark, body }
    local attr = attribution(quote)
    if attr ~= "" then
        local attr_w = math.floor(card_w * 0.46)
        local line = Text.box("caption", attr, attr_w, {
            max_lines = 1,
            align = "right",
            transparent = true,
            bold = true,
            color = theme.color.ink,
            face = Text.face("caption", logical(attr_px)),
        })
        -- 右缘停在 0.76，再往右是梅花。
        places[#places + 1] = { widget = line, fx = 0.30, fy = 0.54, fw = math.max(0.2, 0.46 - shift), right = true }
        kids[#kids + 1] = line
    end
    local frame = Frame:new{
        w = width, h = height, path = path, places = places,
    }
    for _i, kid in ipairs(kids) do
        frame[#frame + 1] = kid
    end
    local ctx = self.ctx
    if not (quote.source_id and quote.stable_id) then return frame end
    return require("ui.themes.widgets.tap").wrap(frame, function()
        local book = require("book.books_db").get(quote.source_id, quote.stable_id) or {
            source_id = quote.source_id,
            stable_id = quote.stable_id,
            title = quote.title,
            authors = quote.author,
        }
        require("desktop.pages.home.excerpt").openBook(ctx, book)
    end)
end

--- 月读之后会用自己的加载器再载一份书摘模块，装补丁时钩到的那份会被换掉。
--- 排首页时对着当前这份再钩一次。
local function arm()
    local Excerpt = package.loaded["desktop.pages.home.excerpt"]
    if type(Excerpt) ~= "table" or Excerpt._palace then return end
    Excerpt._palace = true
    local orig_height = Excerpt.heightRange
    local orig_create = Excerpt.createWidget

    function Excerpt:heightRange(ctx, opts)
        local path = frame_path()
        local src = path and image(path)
        local width = opts and tonumber(opts.width)
        if not src or not width or width < 16 then
            return orig_height(self, ctx, opts)
        end
        local want = math.floor(src:getHeight() * width / src:getWidth())
        return { height = math.max(1, want) }
    end

    function Excerpt:createWidget()
        local path = frame_path()
        if not path or not image(path) then return orig_create(self) end
        return build(self, path) or orig_create(self)
    end
end

function M.install()
    arm()
    local layout = package.loaded["desktop.pages.home.layout"]
    if type(layout) ~= "table" then
        pcall(function() layout = require("desktop.pages.home.layout") end)
    end
    if type(layout) == "table" and type(layout.build) == "function" and not layout._excerpt_armed then
        layout._excerpt_armed = true
        local orig = layout.build
        layout.build = function(...)
            arm()
            return orig(...)
        end
    end
    -- find 才是把书摘模块载进月读缓存的地方。钩子必须打在它返回的那份类上，
    -- 提前 arm 时模块还不存在，月读随后换进来的新表就没钩上。
    local registry = package.loaded["desktop.pages.home.registry"]
    if type(registry) ~= "table" then
        pcall(function() registry = require("desktop.pages.home.registry") end)
    end
    if type(registry) == "table" and type(registry.find) == "function" and not registry._excerpt_armed then
        registry._excerpt_armed = true
        local orig = registry.find
        function registry.find(id, ...)
            local class = orig(id, ...)
            if id == "excerpt" then arm() end
            return class
        end
    end
end

return M
