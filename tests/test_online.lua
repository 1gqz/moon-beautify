local T = require("helper")
local Theme = require("moonbeautify.themes.theme")
local Online = require("moonbeautify.themes.online")

T.test("online: 主题页只收合法 uid，分类和封面地址收口", function()
    local items, total = Online.parsePage({
        count = 3,
        data = {
            {
                uid = "t_abc", name = "青绿", author = "甲", pack_version = "1.0.0",
                category = "full", size_bytes = 2048, size_label = "2 KB",
                preview_url = "/api/v1/store/themes/t_abc/preview",
            },
            { uid = "../x", name = "坏" },
            { uid = "t_def", name = "", filename = "" },
            {
                uid = "t_fff", name = "桌布", category = "nope",
                preview_url = "https://cdn.example/a.jpg",
            },
        },
    })
    T.eq(total, 3)
    T.eq(#items, 2)
    T.eq(items[1].uid, "t_abc")
    T.eq(items[1].category, "full")
    T.eq(items[1].size, 2048)
    T.eq(items[1].preview, Online.BASE .. "/api/v1/store/themes/t_abc/preview")
    T.eq(items[2].category, "other")
    T.eq(items[2].preview, "https://cdn.example/a.jpg")
    T.eq(Online.parsePage("not-json"), nil)
    T.eq(Online.parsePage({ data = {} }), {})
end)

T.test("online: 按分类分组，未知分类归到其他，全部含全部", function()
    local groups = Online.byCategory({
        { uid = "t_1", name = "甲", category = "wallpaper" },
        { uid = "t_2", name = "乙", category = "full" },
        { uid = "t_3", name = "丙", category = "all" },
    })
    T.eq(#groups.all, 3)
    T.eq(#groups.wallpaper, 1)
    T.eq(groups.wallpaper[1].name, "甲")
    T.eq(#groups.full, 1)
    T.eq(#groups.other, 1)
    T.eq(groups.other[1].name, "丙")
    T.eq(#groups.ime, 0)
end)

T.test("online: 本机同名主题算已下载", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    T.eq(Online.installedName({ name = "青绿" }), nil)
    assert(T.sh("mkdir -p " .. string.format("%q", root .. "/青绿")))
    T.write(root .. "/青绿/theme.lua", "return { name = '青绿' }\n")
    T.eq(Online.installedName({ name = "青绿" }), "青绿")
    T.eq(Online.installedName({ name = "青绿/../x" }), nil)
    T.eq(Online.installedName(nil), nil)
end)

T.test("online: 版本号按数字比较，商店更新才算可更新", function()
    T.eq(Online.compareVersion("1.0.0", "1.1.0"), -1)
    T.eq(Online.compareVersion("1.10", "1.9"), 1)
    T.eq(Online.compareVersion("v2", "2.0.0"), 0)
    T.eq(Online.compareVersion("beta", "1.0"), nil)
    local root = T.tmpdir()
    Theme.setRoot(root)
    assert(T.sh("mkdir -p " .. string.format("%q", root .. "/青绿")))
    T.write(root .. "/青绿/theme.lua", "return { name = '青绿', pack_version = '1.0.0' }\n")
    T.eq(Online.hasUpdate({ pack_version = "1.1.0" }, "青绿"), true)
    T.eq(Online.hasUpdate({ pack_version = "1.0.0" }, "青绿"), false)
    T.eq(Online.hasUpdate({ pack_version = "" }, "青绿"), false)
    T.eq(Online.hasUpdate({ pack_version = "2.0.0" }, nil), false)
end)
