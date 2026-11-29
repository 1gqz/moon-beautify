--[[--
彩色主题色：色板 + 自定义 RGB（写入月读 ui.theme_preset / ui.theme_color）。
仅影响彩色模式；灰度设备可改但不显示效果。

@module moonbeautify.ui.chrome_page
--]]

local Row = require("ui.themes.widgets.row")
local List = require("ui.themes.widgets.list")
local Input = require("ui.themes.widgets.input")
local Toast = require("ui.themes.widgets.toast")
local MoonSettings = require("utils.settings")
local Theme = require("ui.themes")
local _ = require("moonbeautify.l10n")

local Chrome = {}

local function uiConf()
    return MoonSettings.get("ui")
end

local function statusLabel()
    local conf = uiConf()
    local ok, Palettes = pcall(require, "ui.themes.palettes")
    if ok and Palettes and type(conf.theme_preset) == "string" and conf.theme_preset ~= "" then
        local p = Palettes.find(conf.theme_preset)
        if p then return _(p.name) end
        return conf.theme_preset
    end
    local rgb = tonumber(conf.theme_color) or 0x0756AD
    return string.format("#%06X", rgb % 0x1000000)
end

local function applyChrome(preset, color)
    local ChromePart = require("moonbeautify.themes.chrome_part")
    ChromePart.apply({
        theme_preset = preset,
        theme_color = color,
    })
end

local function pickCustom(desktop)
    local conf = uiConf()
    local cur = string.format("%06X", (tonumber(conf.theme_color) or 0xE67E22) % 0x1000000)
    Input:new{
        title = _("自定义主题色"),
        fields = {
            { label = _("颜色（6 位十六进制）"), text = cur, hint = "E67E22" },
        },
        validate = function(text)
            local hex = tostring(text or ""):gsub("^#", ""):gsub("%s", "")
            if not hex:match("^%x%x%x%x%x%x$") then
                Toast.show(_("请输入 6 位十六进制颜色，例如 E67E22"))
                return false
            end
            return true
        end,
        callback = function(text)
            local hex = tostring(text or ""):gsub("^#", ""):gsub("%s", "")
            local rgb = tonumber(hex, 16)
            applyChrome(nil, rgb)
            if desktop then pcall(function() desktop:updateView() end) end
        end,
    }:show()
end

--- 设置页一行
function Chrome.row(desktop, iw)
    local colorful = Theme.colorful and Theme.colorful()
    return Row.widget({
        width = iw,
        kind = "nav",
        icon = "palette",
        title = _("主题色"),
        subtitle = colorful
            and _("彩色模式下按钮、图标、标题、导航的配色")
            or _("仅彩色设备生效；可先选好，开彩色后显示"),
        status = statusLabel(),
        status_on = true,
        chevron = true,
        callback = function()
            local items = {}
            local ok, Palettes = pcall(require, "ui.themes.palettes")
            if ok and Palettes then
                for _i, p in ipairs(Palettes.list or {}) do
                    items[#items + 1] = {
                        value = "preset:" .. p.id,
                        text = _(p.name),
                    }
                end
            end
            items[#items + 1] = { value = "custom", text = _("自定义…") }
            local conf = uiConf()
            local current
            if type(conf.theme_preset) == "string" and conf.theme_preset ~= "" then
                current = "preset:" .. conf.theme_preset
            else
                current = "custom"
            end
            List:new{
                title = _("主题色"),
                items = items,
                current = current,
                centered = true,
                on_select = function(value)
                    if value == "custom" then
                        pickCustom(desktop)
                        return
                    end
                    local id = tostring(value):match("^preset:(.+)$")
                    if id then
                        applyChrome(id, conf.theme_color)
                        if desktop then pcall(function() desktop:updateView() end) end
                    end
                end,
            }:show()
        end,
    })
end

return Chrome
