--- 锁屏壁纸部件：把月读 features.lockscreen 的配置当成一个可分享的部件。
--- 配置本身不在 ext.beautify 里，应用/备份/还原都走 MoonSettings。
local lfs = require("libs/libkoreader-lfs")
local MoonSettings = require("utils.settings")

local M = {}

local ID = "features.lockscreen"

-- 这些是运行时缓存/派生值：存进包里会让目标机跳过重新合成，apply 时反而要清掉。
local SKIP_CAPTURE = {
    lock_screen_day = true,
    lock_screen_transparent = true,
}

-- 上次应用时引用图片的修改时间和大小。不进主题，也不参与 matches。
local ASSET_SIG = "moonbeautify_asset_sig"

local FALLBACK_KEYS = {
    "lock_screen", "lock_screen_background", "lock_screen_component",
    "lock_screen_position", "lock_screen_wide", "lock_screen_bill_period",
    "lock_screen_poster_style", "lock_screen_poster_sort", "lock_screen_insight_page",
    "lock_screen_custom_message",
    "lock_screen_day", "lock_screen_transparent", "lock_screen_quote_index",
    "lock_screen_custom_image", "lock_screen_folder", "lock_screen_split",
    "lock_screen_typo_style", "lock_screen_typo_font", "lock_screen_typo_font_name",
    "lock_screen_panel", "lock_screen_card_opacity",
}

local FALLBACK_DEFAULTS = {
    lock_screen = "ko",
    lock_screen_background = "bing",
    lock_screen_component = "current",
    lock_screen_position = "center-center",
    lock_screen_wide = true,
    lock_screen_bill_period = "7d",
    lock_screen_poster_style = "vertical",
    lock_screen_poster_sort = "recent_read",
    lock_screen_poster_source = "",
    lock_screen_insight_page = "random",
    lock_screen_custom_message = "读书不觉已春深，一寸光阴一寸金。",
}

local KEYS, KEY_SET = {}, {}
local function addKey(key)
    if type(key) ~= "string" or key == "" or KEY_SET[key] then return end
    KEY_SET[key] = true
    KEYS[#KEYS + 1] = key
end

local okSpec, spec = pcall(function() return require("features.lockscreen.setting") end)
if okSpec and type(spec) == "table" then
    for key in pairs(spec.defaults or {}) do addKey(key) end
    for _, key in ipairs(spec.keys or {}) do addKey(key) end
else
    for _, key in ipairs(FALLBACK_KEYS) do addKey(key) end
end

local copy = require("moonbeautify.themes.parts").copy

local function conf()
    local ok, c = pcall(MoonSettings.get, ID)
    if ok and type(c) == "table" then return c end
    return nil
end

local function defaults()
    if okSpec and type(spec) == "table" and type(spec.defaults) == "table" then
        return spec.defaults
    end
    return FALLBACK_DEFAULTS
end

--- 取当前锁屏配置（缓存/派生值不进包）。
--- defaults 细节一并写入快照，主题不能只剩一张自定义图。
function M.capture()
    local c = conf()
    local out = {}
    if not c then return out end
    for _, key in ipairs(KEYS) do
        if not SKIP_CAPTURE[key] and c[key] ~= nil then
            out[key] = copy(c[key])
        end
    end
    for key, value in pairs(defaults()) do
        if not SKIP_CAPTURE[key] and out[key] == nil then
            out[key] = copy(value)
        end
    end
    return out
end

local function fileTag(path)
    if type(path) ~= "string" or path == "" then return "-" end
    local attr = lfs.attributes(path)
    if not attr or (attr.mode ~= "file" and attr.mode ~= "directory") then return "-" end
    return tostring(attr.modification) .. ":" .. tostring(attr.size)
end

--- 目标里引用的锁屏图。路径不变时靠它发现原地换图。
local function assetSig(partConf)
    return fileTag(partConf.lock_screen_custom_image) .. "|" .. fileTag(partConf.lock_screen_folder)
end

--- 按 KEYS 清掉目标没有的键、再补 defaults 之后，会不会和当前值一样。
--- matches 只看目标里写了的键，旧的可选项会把它骗过。
local function settled(partConf, c)
    local defs = defaults()
    for _, key in ipairs(KEYS) do
        if not SKIP_CAPTURE[key] then
            local want = partConf[key]
            if want == nil then want = defs[key] end
            if c[key] ~= want then return false end
        end
    end
    for key, value in pairs(defs) do
        if not KEY_SET[key] and not SKIP_CAPTURE[key] and value ~= nil and c[key] == nil then
            return false
        end
    end
    return c[ASSET_SIG] == assetSig(partConf)
end

--- 把一份锁屏配置写回月读并触发重新合成。
--- 老主题缺 defaults 键时补回去，避免锁屏页读到 nil。
--- force：调用方要求重新合成，配置和图片都没变也写。
function M.apply(partConf, force)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    -- 写入会清掉合成缓存，Kindle 上白白重绘 5 秒以上
    if not force and settled(partConf, c) then return true end
    for _, key in ipairs(KEYS) do
        c[key] = copy(partConf[key])
    end
    for key, value in pairs(defaults()) do
        if c[key] == nil then c[key] = copy(value) end
    end
    c[ASSET_SIG] = assetSig(partConf)
    MoonSettings.save(ID, c)

    -- setMode 会递增 revision、清掉 KOReader 原生 screensaver 覆盖；refresh 再按新配置合成。
    pcall(function()
        local Settings = require("features.lockscreen.settings")
        if Settings.setMode then
            Settings.setMode(c.lock_screen == "compose" and "compose" or "ko")
        end
    end)
    pcall(function()
        local Lock = require("features.lockscreen")
        if Lock.refresh then Lock.refresh(nil, true, "moonbeautify") end
    end)
    return true
end

--- 当前配置是否与部件一致（只比部件里明确写了的键）
function M.matches(partConf)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    for key, value in pairs(partConf) do
        if KEY_SET[key] and not SKIP_CAPTURE[key] and c[key] ~= value then
            return false
        end
    end
    return true
end

--- 值得存进主题：只有月读合成锁屏（compose）才有内容，ko 模式不生成空部件
function M.shareable(partConf)
    return partConf.lock_screen == "compose"
end

return M
