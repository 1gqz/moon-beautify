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

T.test("online: 下载完成后等待后台导入，取消会转发并忽略迟到结果", function()
    local names = { "utils.mem", "utils.paths", "http.request", "http.timeout" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = package.loaded[name] end
    local original = Theme.importZipAsync
    local root = T.tmpdir()
    local downloaded, imported, dest
    local download_cancelled, import_cancelled = false, false
    package.loaded["utils.mem"] = { canAfford = function() return true end }
    package.loaded["utils.paths"] = {
        tmpDir = function() return root end, ensureDir = function() return true end,
    }
    package.loaded["http.timeout"] = { net = function(n) return n end }
    package.loaded["http.request"] = { download = function(_, path, cb)
        dest = path
        T.write(path .. ".part", "zip")
        downloaded = function(ok, err)
            if ok then assert(os.rename(path .. ".part", path)) end
            cb(ok, err)
        end
        return { cancel = function() download_cancelled = true end }
    end }
    Theme.importZipAsync = function(path, cb)
        T.eq(path, dest)
        imported = cb
        return { cancel = function() import_cancelled = true end }
    end
    local ok, err = xpcall(function()
        local result
        local function done(success, name) result = { success, name } end
        Online.download({ uid = "t_abc", size = 123 }, nil, done)
        downloaded(true)
        T.eq(result, nil)
        T.ok(imported)
        imported(true, "A")
        T.eq(result, { true, "A" })
        T.eq(T.read(dest), nil)
        result = nil
        local handle = Online.download({ uid = "t_abc" }, nil, done)
        downloaded(true)
        handle.cancel()
        T.eq(download_cancelled, true)
        T.eq(import_cancelled, true)
        T.eq(T.read(dest), nil, "取消导入必须删除完整 ZIP")
        imported(true, "late")
        T.eq(result, nil)
        download_cancelled, import_cancelled, imported = false, false, nil
        local downloading = Online.download({ uid = "t_abc" }, nil, done)
        handle.cancel()
        T.eq(T.read(dest .. ".part"), "zip", "重复取消旧任务不能影响新下载")
        downloading.cancel()
        T.eq(download_cancelled, true)
        T.eq(import_cancelled, false)
        T.eq(imported, nil)
        T.eq(T.read(dest .. ".part"), "zip", "下载中取消仍保留断点续传文件")
        T.eq(result, nil)
    end, debug.traceback)
    Theme.importZipAsync = original
    for _, name in ipairs(names) do package.loaded[name] = saved[name] end
    assert(ok, err)
end)

T.test("online UI: 隐藏设置页延后刷新，关闭列表后的后台下载仍会刷新", function()
    local names = {
        "ui/network/manager", "ui.themes.widgets.list", "ui.themes.widgets.progress_dialog",
        "desktop.pages.setting.overlay", "ffi/util", "moonbeautify.ui.common",
        "workers.ui.task_dialog", "utils.mem", "moonbeautify.ui.online_themes",
    }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = package.loaded[name] end
    local old_list, old_download, old_installed = Online.list, Online.download, Online.installedName
    local refreshes, current, finish = 0
    local List = {}
    function List:new(opts) current = setmetatable(opts, { __index = self }); return current end
    function List:show() end
    function List:setItems(items) self.items = items end
    function List:close() self.close_callback() end
    local Dialog = {}
    function Dialog:new() return self end
    function Dialog:show() end
    function Dialog:close() end
    package.loaded["ui/network/manager"] = {}
    package.loaded["ui.themes.widgets.list"] = List
    package.loaded["ui.themes.widgets.progress_dialog"] = Dialog
    package.loaded["desktop.pages.setting.overlay"] = {}
    package.loaded["ffi/util"] = { template = function(s) return s end }
    package.loaded["moonbeautify.ui.common"] = {
        toast = function() end,
        refreshOverlay = function() refreshes = refreshes + 1 end,
    }
    package.loaded["utils.mem"] = { canAfford = function() return true end }
    package.loaded["workers.ui.task_dialog"] = { start = function(spec)
        spec.run(function() end, function(result) spec.on_done(result) end)
    end }
    Online.list = function(cb)
        cb({ { uid = "t_abc", name = "A", author = "", pack_version = "", category = "full" } })
    end
    Online.installedName = function() return nil end
    Online.download = function(_, _, cb) finish = cb; return { cancel = function() end } end
    package.loaded["moonbeautify.ui.online_themes"] = nil
    local ok, err = xpcall(function()
        local UI = require("moonbeautify.ui.online_themes")
        UI.open({})
        current.items[1].callback()
        finish(true, "A")
        T.eq(refreshes, 0, "不可构造被在线列表遮住的设置页")
        current:close()
        T.eq(refreshes, 1, "返回后主题数量应更新")
        UI.open({})
        current.items[1].callback()
        current:close()
        T.eq(refreshes, 1)
        finish(true, "A")
        T.eq(refreshes, 2, "下载转后台后完成也不能漏刷")
    end, debug.traceback)
    Online.list, Online.download, Online.installedName = old_list, old_download, old_installed
    for _, name in ipairs(names) do package.loaded[name] = saved[name] end
    assert(ok, err)
end)
