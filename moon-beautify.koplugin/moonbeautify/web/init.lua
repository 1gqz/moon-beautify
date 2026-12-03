--[[--
远程管理「主题管理」页：经月读 web.routes 挂点登记 /themes.html 与 /api/themes/*。

@module moonbeautify.web
--]]

local Web = {}

local installed = false

function Web.install()
    if installed then return true end
    local ok, Ext = pcall(require, "utils.extension")
    if not ok or not Ext or not Ext.add then
        pcall(function()
            require("utils.log").warn("moonbeautify web: no utils.extension")
        end)
        return false
    end
    -- 旧月读没有 web.routes 挂点时跳过，不拖垮扩展加载
    if not (Ext.POINTS and Ext.POINTS["web.routes"]) then
        pcall(function()
            require("utils.log").warn("moonbeautify web: no web.routes point")
        end)
        return false
    end

    -- 已有同名路由就别重复登记（moon_source 兜底再调一次时）
    for _i, item in ipairs(Ext.list("web.routes")) do
        if item.name == "themes" then
            installed = true
            return true
        end
    end

    local dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
    local ok_add, err = pcall(Ext.add, "web.routes", {
        name = "themes",
        dir = dir,
        assets = { "themes.html", "themes.js", "themes.css" },
        page = {
            href = "/themes.html",
            title = "主题",
            title_long = "主题管理",
            tile = "tile-purple",
            desc = "上传月华美化主题包，查看、下载和删除已装主题。",
            -- material palette
            icon = "M12 3c-4.97 0-9 4.03-9 9s4.03 9 9 9c.83 0 1.5-.67 1.5-1.5 0-.39-.15-.74-.39-1.01-.23-.26-.38-.61-.38-.99 0-.83.67-1.5 1.5-1.5H16c2.76 0 5-2.24 5-5 0-4.42-4.03-8-9-8zm-5.5 9c-.83 0-1.5-.67-1.5-1.5S5.67 9 6.5 9 8 9.67 8 10.5 7.33 12 6.5 12zm3-4C8.67 8 8 7.33 8 6.5S8.67 5 9.5 5s1.5.67 1.5 1.5S10.33 8 9.5 8zm5 0c-.83 0-1.5-.67-1.5-1.5S13.67 5 14.5 5s1.5.67 1.5 1.5S15.33 8 14.5 8zm3 4c-.83 0-1.5-.67-1.5-1.5S16.67 9 17.5 9s1.5.67 1.5 1.5-.67 1.5-1.5 1.5z",
        },
        l10n = "moonbeautify.l10n.web",
        upload = { upload = 80 * 1024 * 1024 },
        handle = function(method, action, params, cb)
            require("moonbeautify.web.remote").handle(method, action, params, cb)
        end,
        download = function(action)
            return require("moonbeautify.web.remote").download(action)
        end,
    })
    if not ok_add then
        pcall(function()
            require("utils.log").warn("moonbeautify web: Ext.add failed", err)
        end)
        return false
    end
    installed = true
    pcall(function()
        require("utils.log").info("moonbeautify web: themes route registered", dir)
    end)
    return true
end

return Web
