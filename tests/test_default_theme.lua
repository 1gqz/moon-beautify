local T = require("helper")
local Theme = require("moonbeautify.themes.theme")

T.test("default theme: 应用后清掉美化键，保留本机状态键", function()
    package.loaded["ui.fonts"] = {
        set = function() return true end,
        applyCurrent = function() end,
    }
    Theme.setRoot(T.tmpdir())
    T.conf.skin = { accent = 1 }
    T.conf.tab_icons = { home = "/x.png" }
    T.conf.last_dir = "/keep"
    local ok, err = Theme.applyDefault()
    package.loaded["ui.fonts"] = nil
    T.ok(ok, tostring(err))
    T.eq(T.conf.skin, nil)
    T.eq(T.conf.tab_icons, nil)
    T.eq(T.conf.last_dir, "/keep")
    T.eq(T.conf.active_theme, Theme.DEFAULT)
    T.ok(#Theme.list() == 1, "默认主题应出现在主题列表")
    Theme.setRoot(nil)
end)
