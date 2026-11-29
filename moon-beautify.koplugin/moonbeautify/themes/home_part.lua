--- 首页布局部件：把月读 desktop.pages.home.home_widgets 当成可分享的部件。
--- 存的是钉页放置表（id / page / order / height / margin），不是组件内部细节。
local MoonSettings = require("utils.settings")

local M = {}

local ID = "desktop.pages.home"
local KEY = "home_widgets"

local copy = require("moonbeautify.themes.parts").copy
local equal = require("moonbeautify.themes.parts").equal

local function conf()
    local ok, c = pcall(MoonSettings.get, ID)
    if ok and type(c) == "table" then return c end
    return nil
end

--- 取当前首页放置表。nil = 尚未初始化，不当成已配置布局。
function M.capture()
    local c = conf()
    local out = {}
    if not c then return out end
    if type(c[KEY]) == "table" then
        out[KEY] = copy(c[KEY])
    end
    return out
end

--- 整表覆盖写回。主题包定义布局，不跟用户旧放置表拼。
function M.apply(partConf)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    if partConf[KEY] == nil then
        c[KEY] = nil
    else
        c[KEY] = copy(partConf[KEY])
    end
    MoonSettings.save(ID, c)
    return true
end

function M.matches(partConf)
    if type(partConf) ~= "table" then return false end
    local c = conf()
    if not c then return false end
    return equal(c[KEY], partConf[KEY])
end

--- 明确写过放置表（含空表=用户清空）才值得进主题；nil 表示还没用过，不收。
function M.shareable(partConf)
    return type(partConf) == "table" and type(partConf[KEY]) == "table"
end

return M
