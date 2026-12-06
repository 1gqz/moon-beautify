local T = require("helper")
local Theme = require("moonbeautify.themes.theme")
local Fs = require("utils.fs")

local function withLockscreen(fn)
    local names = { "features.lockscreen.settings", "features.lockscreen" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = package.loaded[name] end
    local refreshes = 0
    package.loaded["features.lockscreen.settings"] = { setMode = function() end }
    package.loaded["features.lockscreen"] = { refresh = function()
        refreshes = refreshes + 1
    end }
    local ok, err = xpcall(function()
        fn(require("moonbeautify.themes.lockscreen_part"), function() return refreshes end)
    end, debug.traceback)
    for _, name in ipairs(names) do package.loaded[name] = saved[name] end
    assert(ok, err)
end

T.test("lockscreen: 应用时清理目标缺失的可选项，补默认值且保留显式 false", function()
    withLockscreen(function(Lock, refreshes)
        local Parts = require("moonbeautify.themes.parts")
        T.native["features.lockscreen"] = { lock_screen = "compose" }
        local target = Lock.capture()
        target.lock_screen_wide = false
        T.native["features.lockscreen"] = Parts.copy(target)
        local c = T.native["features.lockscreen"]
        c.lock_screen_card_opacity = 17
        c.lock_screen_panel = "clear"
        T.eq(Lock.matches(target), true, "脏状态检查仍按目标显式字段比较")
        T.ok(Lock.apply(target))
        T.eq(c.lock_screen_card_opacity, nil)
        T.eq(c.lock_screen_panel, nil)
        T.eq(c.lock_screen_wide, false)
        T.eq(refreshes(), 1)
        T.ok(Lock.apply({ lock_screen = "compose" }))
        T.eq(c.lock_screen_wide, true, "旧主题缺失的默认项必须还原")
        T.eq(refreshes(), 2)
    end)
end)

T.test("lockscreen: 相同有效配置保留合成缓存，不重复写盘或读取图片", function()
    withLockscreen(function(Lock, refreshes)
        T.native["features.lockscreen"] = { lock_screen = "compose" }
        T.ok(Lock.apply({ lock_screen = "compose", lock_screen_custom_image = "/unchanged.png" }))
        T.eq(refreshes(), 1)
        local c = T.native["features.lockscreen"]
        c.lock_screen_day, c.lock_screen_transparent = "cached", true
        local Settings = require("utils.settings")
        local old_save, old_open = Settings.save, io.open
        local writes, reads = 0, 0
        Settings.save = function(...) writes = writes + 1; return old_save(...) end
        io.open = function(...) reads = reads + 1; return old_open(...) end
        local ok, err = xpcall(function()
            T.ok(Lock.apply(Lock.capture()))
            T.ok(Lock.apply({ lock_screen = "compose", lock_screen_custom_image = "/unchanged.png" }))
        end, debug.traceback)
        Settings.save, io.open = old_save, old_open
        assert(ok, err)
        T.eq(writes, 0)
        T.eq(reads, 0)
        T.eq(refreshes(), 1)
        T.eq(c.lock_screen_day, "cached")
        T.eq(c.lock_screen_transparent, true)
    end)
end)

T.test("theme: 同路径锁屏素材变化后重新合成，未变化时跳过，强制重载仍生效", function()
    withLockscreen(function(_, refreshes)
        local root = T.tmpdir()
        Theme.setRoot(root)
        assert(T.sh("mkdir -p " .. string.format("%q", root .. "/A/assets")))
        T.write(root .. "/A/theme.lua", [[return { name="A", parts={
            { slot="lockscreen", type="lockscreen", conf={
                lock_screen="compose", lock_screen_custom_image="@assets/lock.png"
            } }
        } }]])
        local image = root .. "/A/assets/lock.png"
        T.write(image, "image")
        T.ok(Theme.apply("A"))
        T.eq(refreshes(), 1)
        T.ok(Theme.apply("A"))
        T.eq(refreshes(), 1)
        T.write(image, "new image")
        T.ok(Theme.apply("A"), "手动重新应用也应发现素材变化")
        T.eq(refreshes(), 2)
        T.write(image, "another new image")
        T.conf.debug_mode = true
        T.eq(Theme.syncActive(false, true), true)
        T.eq(refreshes(), 3)
        T.eq(Theme.syncActive(false, true), false)
        T.eq(refreshes(), 3)
        T.eq(Theme.syncActive(true), true)
        T.eq(refreshes(), 4)
    end)
end)

T.test("theme: 未改动的主题不读取图片，外搬后的同内容图片仍匹配", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local image = root .. "/original.png"
    T.write(image, "image content")
    T.conf.badge_src = image
    T.ok(Theme.save("A", { author = "tester", pack_version = "1" }))
    T.ok(Theme.apply("A"))
    local original, reads = io.open, 0
    io.open = function(path, ...)
        if path:match("%.png$") then reads = reads + 1 end
        return original(path, ...)
    end
    local ok, err = pcall(function() T.eq(Theme.dirty("A"), false) end)
    io.open = original
    assert(ok, err)
    T.eq(reads, 0, "路径与配置相同时不能为了切换主题读取图片")
    T.conf.badge_src = image
    T.eq(Theme.dirty("A"), false, "图片外搬不应误报未保存")
    T.write(image, "changed image content")
    T.eq(Theme.dirty("A"), true)
end)

T.test("theme: 元信息只读一次存档，仍保留封面和部件分组", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    T.write(root .. "/cover.png", "cover")
    T.conf.badge_src = root .. "/cover.png"
    T.conf.skin = { accent = 0x123456 }
    T.ok(Theme.save("A", { author = "tester", pack_version = "1" }))
    local original, reads = loadfile, 0
    _G.loadfile = function(path, ...)
        if path == root .. "/A/theme.lua" then reads = reads + 1 end
        return original(path, ...)
    end
    local ok, meta = pcall(Theme.meta, "A")
    _G.loadfile = original
    assert(ok, meta)
    T.eq(reads, 1)
    T.eq(T.read(meta.cover), "cover")
    local groups = {}
    for _, part in ipairs(Theme.parts("A")) do groups[part.group] = true end
    for _, group in ipairs(meta.groups) do
        T.ok(groups[group])
        groups[group] = nil
    end
    T.eq(next(groups), nil)
end)

T.test("theme: 浏览列表不会删除在飞导入的暂存文件", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local staging = root .. "/.import-active"
    assert(T.sh("mkdir -p " .. string.format("%q", staging)))
    T.write(staging .. "/theme.lua", "return { name='A', conf={} }")
    T.eq(Theme.list(), {})
    T.ok(T.read(staging .. "/theme.lua"))
end)

T.test("slice: 九宫格不逐像素调用 Lua，按尺寸复用且不会无限保留位图", function()
    local names = { "ffi/blitbuffer", "ffi/mupdf", "moonbeautify.render.slice" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = package.loaded[name] end
    local function buffer(w, h, kind)
        local bb = { stride = w * 4, patches = 0 }
        function bb:getWidth() return w end
        function bb:getHeight() return h end
        function bb:getType() return kind end
        function bb:getPixel() error("不能在 Lua 中逐像素读图") end
        function bb:setPixel() error("不能在 Lua 中逐像素写图") end
        function bb:free() self.freed = true end
        function bb:blitFrom(src, dx, dy, sx, sy, pw, ph)
            T.ok(not self.freed and not src.freed)
            T.ok(dx >= 0 and dy >= 0 and dx + pw <= w and dy + ph <= h)
            T.ok(sx >= 0 and sy >= 0 and sx + pw <= src:getWidth() and sy + ph <= src:getHeight())
            self.patches = self.patches + 1
        end
        return bb
    end
    package.loaded["ffi/blitbuffer"] = { new = buffer }
    package.loaded["ffi/mupdf"] = { scaleBlitBuffer = function(src, w, h)
        T.ok(not src.freed)
        return buffer(w, h, src:getType())
    end }
    package.loaded["moonbeautify.render.slice"] = nil
    local ok, err = xpcall(function()
        local Slice = require("moonbeautify.render.slice")
        local path = T.tmpdir() .. "/skin.png"
        T.write(path, "skin")
        local src = buffer(32, 32, 7)
        local first = Slice.frame(src, path, 512, 128)
        T.eq(first.patches, 9)
        T.ok(Slice.frame(src, path, 512, 128) == first)
        T.eq(Slice.frame(src, path, 512, 128, true).patches, 8)
        for i = 1, 12 do Slice.frame(src, path, 512 + i, 128) end
        T.ok(Slice.frame(src, path, 512, 128) ~= first, "旧尺寸应被淘汰")
        T.eq(src.freed, nil, "调用方仍持有原图")
    end, debug.traceback)
    for _, name in ipairs(names) do package.loaded[name] = saved[name] end
    assert(ok, err)
end)

local function withImportJobs(fn)
    local old_job, old_archive = package.loaded["workers.job"], package.loaded["ffi/archiver"]
    local queued, in_child = {}, false
    local archive_data = "return { name='A', conf={} }"
    package.loaded["ffi/archiver"] = { Reader = {
        new = function()
            return {
                open = function()
                    T.ok(in_child, "解压不能在主线程执行")
                    return true
                end,
                iterate = function()
                    local read = false
                    return function()
                        if read then return end
                        read = true
                        return { path = "theme.lua", mode = "file" }
                    end
                end,
                extractToPath = function(_, _, path) T.write(path, archive_data) end,
                close = function() end,
            }
        end,
    } }
    package.loaded["workers.job"] = { run = function(worker, opts)
        T.ok(opts.kind ~= "instant", "文件任务必须 fork")
        local job = { worker = worker, opts = opts }
        function job:cancel() self.cancelled = true; self.opts.on_cancelled() end
        queued[#queued + 1] = job
        return job
    end }
    local function run(job)
        in_child = true
        local ok, value = pcall(job.worker)
        in_child = false
        assert(ok, value)
        return value
    end
    local ok, err = xpcall(function()
        fn(queued, run, function(value) archive_data = value end)
    end, debug.traceback)
    package.loaded["workers.job"], package.loaded["ffi/archiver"] = old_job, old_archive
    assert(ok, err)
end

T.test("theme: 后台解包后发布读取最新应用状态，不覆盖用户正在用的主题", function()
    withImportJobs(function(queued, run)
        local root = T.tmpdir()
        Theme.setRoot(root)
        T.write(root .. "/incoming.zip", "zip")
        assert(T.sh("mkdir -p " .. string.format("%q", root .. "/A")))
        T.write(root .. "/A/theme.lua", "return { name='old', conf={} }")
        local result
        Theme.importZipAsync(root .. "/incoming.zip", function(ok, name)
            result = { ok, name }
        end)
        T.eq(result, nil)
        local prepared = run(queued[1])
        T.conf.active_theme = "A"
        T.eq(Theme.list(), { "A" })
        queued[1].opts.on_done(prepared)
        T.eq(result, { true, "A_2" })
        T.ok(T.read(root .. "/A/theme.lua"):find("old"))
        for i = 2, #queued do run(queued[i]) end
        T.eq(Theme.list(), { "A", "A_2" })
        T.eq(#Fs.list(root), 3)
    end)
end)

T.test("theme: 取消解包只清理暂存目录，失败不替换旧主题", function()
    withImportJobs(function(queued, run, archive)
        local root = T.tmpdir()
        Theme.setRoot(root)
        T.write(root .. "/incoming.zip", "zip")
        local calls = 0
        local job = Theme.importZipAsync(root .. "/incoming.zip", function() calls = calls + 1 end)
        run(job)
        job:cancel()
        run(queued[2])
        T.eq(calls, 0)
        T.eq(Theme.list(), {})
        T.eq(#Fs.list(root), 1)
        archive("return { kind='another-format', name='A' }")
        local result
        job = Theme.importZipAsync(root .. "/incoming.zip", function(ok, err) result = { ok, err } end)
        job.opts.on_done(run(job))
        T.eq(result[1], false)
        T.ok(result[2])
        T.eq(Theme.list(), {})
        T.eq(#Fs.list(root), 1)
    end)

end)

T.test("theme: 后台导入发布失败时还原旧目录，清理留在后台", function()
    withImportJobs(function(queued, run)
        local root = T.tmpdir()
        Theme.setRoot(root)
        T.write(root .. "/incoming.zip", "zip")
        assert(T.sh("mkdir -p " .. string.format("%q", root .. "/A")))
        local old = "return { name='old', conf={} }"
        T.write(root .. "/A/theme.lua", old)
        local result
        local job = Theme.importZipAsync(root .. "/incoming.zip", function(ok, err)
            result = { ok, err }
        end)
        local value = run(job)
        local original = os.rename
        os.rename = function(from, to)
            if from == value.prepared.base and to == root .. "/A" then return nil, "injected" end
            return original(from, to)
        end
        local ok, err = pcall(job.opts.on_done, value)
        os.rename = original
        assert(ok, err)
        T.eq(result[1], false)
        T.ok(result[2])
        T.eq(T.read(root .. "/A/theme.lua"), old)
        for i = 2, #queued do run(queued[i]) end
        T.eq(Theme.list(), { "A" })
        T.eq(#Fs.list(root), 2)
    end)
end)
