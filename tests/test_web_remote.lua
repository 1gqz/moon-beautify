local T = require("helper")
local Theme = require("moonbeautify.themes.theme")
local Remote = require("moonbeautify.web.remote")

local function await(method, action, params)
    local status, result
    Remote.handle(method, action, params or {}, function(s, r)
        status, result = s, r
    end)
    return status, result
end

T.test("web.remote: list 带 has_cover，preview+cover 可取图", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/cover.png"
    T.write(img, "COVER")
    T.conf.badge_src = img
    T.ok(Theme.save("预览主题", { author = "tester", pack_version = "1.0" }))

    local status, body = await("GET", "list")
    T.eq(status, 200)
    T.eq(#body.themes, 1)
    T.eq(body.themes[1].name, "预览主题")
    T.eq(body.themes[1].has_cover, true)

    status, body = await("POST", "preview", { name = "预览主题" })
    T.eq(status, 200)
    T.ok(body.token and #body.token > 0, "应签发 token")

    local file = Remote.download("cover_" .. body.token)
    T.ok(file and file.path, "cover_token 应能下载")
    T.eq(file.ctype, "image/png")
    T.eq(T.read(file.path), "COVER")
    -- token 一次性
    T.eq(Remote.download("cover_" .. body.token), nil)

    status, body = await("POST", "preview", { name = "没有这个" })
    T.eq(status, 404)
end)

T.test("web.remote: 分享用设备上的个人令牌", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    T.ok(Theme.save("月团", { author = "tester", pack_version = "1.0" }))

    local saved_loaded = package.loaded["features.marketplace.relay"]
    local saved_preload = package.preload["features.marketplace.relay"]
    local function restore()
        package.loaded["features.marketplace.relay"] = saved_loaded
        package.preload["features.marketplace.relay"] = saved_preload
    end

    package.loaded["features.marketplace.relay"] = nil
    package.preload["features.marketplace.relay"] = function() error("absent") end
    local status, body = await("POST", "share", { name = "月团" })
    T.eq(status, 409)

    local got
    package.loaded["features.marketplace.relay"] = nil
    package.preload["features.marketplace.relay"] = function()
        return {
            shareTheme = function(name, done)
                got = name
                done(nil)
            end,
        }
    end
    status, body = await("POST", "share", { name = "月团" })
    T.eq(status, 200)
    T.eq(body.ok, true)
    T.eq(got, "月团")

    package.loaded["features.marketplace.relay"] = {
        shareTheme = function(_name, done) done("login") end,
    }
    status, body = await("POST", "share", {})
    T.eq(status, 400)
    status, body = await("POST", "share", { name = "没有" })
    T.eq(status, 404)
    status, body = await("POST", "share", { name = "月团" })
    T.eq(status, 409)

    package.loaded["features.marketplace.relay"] = {
        shareTheme = function(_name, done) done("市场里已经有了") end,
    }
    status, body = await("POST", "share", { name = "月团" })
    T.eq(status, 422)
    T.eq(body.error, "市场里已经有了")

    restore()
end)
