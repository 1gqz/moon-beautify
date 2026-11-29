--- 彩色部件：月读 ui.theme_preset / ui.theme_color（主题色）+ ui.color_saturation（彩屏补饱和）。
--- 色板 id 与自定义 RGB 二选一：有 preset 用色板；preset 空则用 theme_color。
--- 彩色显示开关是设备级（KOReader color_rendering），不进主题：灰度机做的主题不能把彩屏关成黑白。
local MoonSettings = require("utils.settings")

local M = {}

local ID = "ui"

local KEYS = { "theme_preset", "theme_color", "color_saturation" }
local KEY_SET = {}
for _i, key in ipairs(KEYS) do KEY_SET[key] = true end

local copy = require("moonbeautify.themes.parts").copy

local function conf()
    local ok, c = pcall(MoonSettings.get, ID)
    if ok and type(c) == "table" then return c end
    return nil
end

function M.capture()
    local c = conf()
    local out = {}
    if not c then return out end
    for _i, key in ipairs(KEYS) do
        if c[key] ~= nil then out[key] = copy(c[key]) end
    end
    return out
end

function M.apply(partConf)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    local preset = partConf.theme_preset
    c.theme_preset = type(preset) == "string" and preset ~= "" and preset or nil
    if partConf.theme_color ~= nil then
        c.theme_color = tonumber(partConf.theme_color) or partConf.theme_color
    end
    -- 老主题没存饱和度：保持用户自己的档位
    if partConf.color_saturation ~= nil then c.color_saturation = partConf.color_saturation end
    MoonSettings.save(ID, c)
    return true
end

function M.matches(partConf)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    for key, value in pairs(partConf) do
        if KEY_SET[key] and c[key] ~= value then return false end
    end
    return true
end

--- 有色板或合法自定义色就值得进主题
function M.shareable(partConf)
    if type(partConf) ~= "table" then return false end
    if type(partConf.theme_preset) == "string" and partConf.theme_preset ~= "" then return true end
    return tonumber(partConf.theme_color) ~= nil
end

return M
