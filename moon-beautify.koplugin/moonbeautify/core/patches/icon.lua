--[[--
图标字体换成图片：name 看起来是图片路径（含 / 且后缀是图片）就画图，否则走原字体图标。

@module moonbeautify.core.patches.icon
--]]

local Theme = require("ui/themes")
local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local TextWidget = require("ui/widget/textwidget")

local Image = require("ui/themes/widgets/image")
local Text = require("ui.themes.widgets.text")
local ImageUtil = require("utils.image")

local M = {}

--- 名字是不是图片路径：带目录分隔符且后缀是已知图片。
---@param name any
---@return boolean
local function isImagePath(name)
    return type(name) == "string" and name:find("/", 1, true) ~= nil and ImageUtil.suffix(name) ~= nil
end

--- 图标槽换成图片：方盒居中，保比例。
---@param path string
---@param size number 逻辑字号
---@return table
local function imageIcon(path, size)
    local box = Theme.px(size)
    return CenterContainer:new{
        dimen = Geom:new{ w = box, h = box },
        Image.widget{ src = path, width = box, height = box, stretch = false, style = {}, fallback = "" },
    }
end

function M.install()
    local Icon = require("ui.themes.widgets.icon")
    if Icon._beautify then return end
    Icon._beautify = true

    local origWidget = Icon.widget
    Icon.widget = function(opts)
        if isImagePath(opts and opts.name) then return imageIcon(opts.name, opts.size or 24) end
        return origWidget(opts)
    end

    local origLabel = Icon.label

    --- 图片路径 + 文字的组合标签；text 缺失时只画图标
    ---@param opts table
    ---@return table
    local function labelWidget(opts)
        if not opts.text then return imageIcon(opts.name, opts.size or 24) end
        local color = opts.color or Theme.color(Theme.current().color.accent)
        local column = opts.direction == "column"
        local icon = imageIcon(opts.name, opts.size or 24)
        local text = Text.tint(TextWidget:new{
            text = opts.text,
            face = Theme.face(opts.face or "xx_smallinfofont", opts.font_size or 12),
            fgcolor = opts.text_color or color,
            max_width = opts.max_width,
        })
        local group = (column and VerticalGroup or HorizontalGroup):new{ align = "center" }
        group[1] = opts.trailing and text or icon
        group[2] = (column and VerticalSpan or HorizontalSpan):new{ width = opts.gap or Theme.px(4) }
        group[3] = opts.trailing and icon or text
        return group
    end

    Icon.label = function(opts)
        if not isImagePath(opts and opts.name) then return origLabel(opts) end
        -- 组合标签出错（字段变化等）就退回原生文字标签，不能让桌面画不出来
        local ok, result = pcall(labelWidget, opts)
        if ok and result then return result end
        return origLabel(opts)
    end
end

return M
