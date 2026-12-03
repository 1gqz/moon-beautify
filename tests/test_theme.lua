local T = require("helper")
local Theme = require("moonbeautify.themes.theme")
local META = { author = "tester", pack_version = "1.0" }

local function badgeOf(name)
    for _, p in ipairs(Theme.parts(name)) do
        if p.slot == "badge1" then return p.conf.badge_src end
    end
end

T.test("theme: 主题名拒绝空名、纯点名和导入保留前缀", function()
    T.eq(Theme.sanitize(""), nil)
    T.eq(Theme.sanitize("."), nil)
    T.eq(Theme.sanitize(".."), nil)
    T.eq(Theme.sanitize(".import-x"), nil)
    T.eq(Theme.sanitize(" 我的/套装 "), "我的_套装")
end)

T.test("theme: 覆盖保存引用自身 assets 的主题不丢图", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/cat.png"
    T.write(img, "PNG")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    -- 当前配置改成指向主题自己的存档图，再存一次
    T.conf.badge_src = root .. "/A/assets/cat.png"
    T.ok(Theme.save("A", META))
    T.eq(T.read(root .. "/A/assets/cat.png"), "PNG")
    T.ok(T.read(root .. "/A/theme.lua"):find('"@assets/cat.png"', 1, true), "存档应使用 @assets 引用")
    T.eq(T.read(root .. "/A/.theme-new.lua"), nil)
    T.eq(badgeOf("A"), root .. "/A/assets/cat.png")
end)

T.test("theme: 选图器能选的 svg 和图片文件夹都收进主题", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/icon.svg", "<svg/>")
    T.sh("mkdir -p '" .. src .. "/frames'")
    T.write(src .. "/frames/2.jpg", "J2")
    T.write(src .. "/frames/1.jpg", "J1")
    T.conf.badge_src = src .. "/icon.svg"
    T.conf.frame_dir = src .. "/frames"
    T.ok(Theme.save("S", META))
    T.eq(T.read(root .. "/S/assets/icon.svg"), "<svg/>")
    T.eq(T.read(root .. "/S/assets/frames/1.jpg"), "J1")
    local saved = T.read(root .. "/S/theme.lua")
    T.ok(saved:find('"@assets/icon.svg"', 1, true), "svg 应改成 @assets 引用")
    T.ok(saved:find('"@assets/frames"', 1, true), "文件夹应改成 @assets 引用")
end)

T.test("theme: 热重载在应用中主题的文件变动后自动重新应用", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local a, b = T.tmpdir() .. "/a.png", T.tmpdir() .. "/b.png"
    T.write(a, "A")
    T.write(b, "B")
    T.conf.badge_src = a
    T.ok(Theme.save("H", META))
    T.ok(Theme.apply("H"))
    T.write(root .. "/H/assets/a.png", "A2222")
    T.eq(Theme.syncActive(), false, "未开调试模式不重载")
    T.conf.debug_mode = true
    T.eq(Theme.syncActive(), true)
    T.eq(T.conf.debug_mode, true, "调试开关不被主题冲掉")
    T.eq(T.conf.theme_stamp, Theme.stamp("H"))
end)

T.test("theme: 目录不可写时保存失败且旧存档完好", function()
    if T.is_root then return end
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    local before = T.read(root .. "/A/theme.lua")
    T.chmod(555, root .. "/A")
    T.conf.badge_src = img:gsub("a%.png$", "b.png")
    T.write(T.conf.badge_src, "B")
    local ok = Theme.save("A", META)
    T.chmod(755, root .. "/A")
    T.eq(ok, false)
    T.eq(T.read(root .. "/A/theme.lua"), before)
end)

T.test("theme: 替换 assets 失败时旧图和 theme.lua 保持原样", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    local before = T.read(root .. "/A/theme.lua")
    local real = os.rename
    os.rename = function(from, to)
        if from == root .. "/A/.assets-new" and to == root .. "/A/assets" then
            return nil, "injected"
        end
        return real(from, to)
    end
    T.conf.badge_scale = 3
    local ok, err = Theme.save("A", META)
    os.rename = real
    T.eq(ok, false)
    T.ok(err and err:find("替换"), tostring(err))
    T.eq(T.read(root .. "/A/assets/a.png"), "A")
    T.eq(T.read(root .. "/A/theme.lua"), before)
end)

T.test("theme: 删部件写盘失败时图和当前配置都还在", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/a.png", "A")
    T.write(src .. "/b.png", "B")
    T.conf.badge_src = src .. "/a.png"
    T.conf.badge2_src = src .. "/b.png"
    T.ok(Theme.save("B", META))
    local before = T.read(root .. "/B/theme.lua")
    T.conf.badge2_src = root .. "/B/assets/b.png"
    local Fs = require("utils.fs")
    local orig = Fs.write
    Fs.write = function() return nil, "injected" end
    local ok, err = Theme.deletePart("B", "badge2")
    Fs.write = orig
    T.eq(ok, false)
    T.ok(err and err:find("写不了"), tostring(err))
    T.eq(T.read(root .. "/B/assets/b.png"), "B")
    T.eq(T.read(root .. "/B/theme.lua"), before)
    T.eq(T.conf.badge2_src, root .. "/B/assets/b.png")
end)

T.test("theme: 启用单个部件不改应用中的主题", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    T.conf.badge_scale = 2
    T.ok(Theme.save("B", META))
    T.ok(Theme.apply("A"))
    T.eq(T.conf.active_theme, "A")
    T.ok(Theme.applyPart("B", "badge1", true))
    T.eq(T.conf.active_theme, "A")
    T.eq(T.conf.theme_parts.badge1, "B/badge1")
end)

T.test("theme: 字体 set 失败不改加粗", function()
    local saved = package.loaded["ui.fonts"]
    package.loaded["ui.fonts"] = {
        pathForId = function() return "/font.ttf" end,
        userFontPath = function() return nil end,
        settingsFontsDir = function() return "/tmp" end,
        set = function() return false, "bad font" end,
        applyCurrent = function() error("不应在 set 失败后刷新字体") end,
    }
    local Font = require("moonbeautify.themes.font_part")
    T.native["ui"] = { ui_font = "old.ttf", ui_font_name = "旧", font_bold = false }
    local ok, err = Font.apply({ ui_font = "old.ttf", ui_font_name = "旧", font_bold = true })
    package.loaded["ui.fonts"] = saved
    T.eq(ok, false)
    T.eq(err, "bad font")
    T.eq(T.native["ui"].font_bold, false)
    T.eq(T.native["ui"].ui_font, "old.ttf")
end)

T.test("theme: updatePartConf 改写部件并保留其他部件", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local dir = T.tmpdir()
    T.write(dir .. "/a.png", "A")
    T.write(dir .. "/b.png", "B")
    T.conf.badge_src = dir .. "/a.png"
    T.conf.badge2_src = dir .. "/b.png"
    T.ok(Theme.save("A", META))
    T.ok(Theme.updatePartConf("A", "badge1", { badge_src = "/elsewhere/a.png" }))
    T.eq(badgeOf("A"), "/elsewhere/a.png")
    local b2
    for _, p in ipairs(Theme.parts("A")) do
        if p.slot == "badge2" then b2 = p.conf.badge2_src end
    end
    T.eq(b2, root .. "/A/assets/b.png")
end)

T.test("theme: theme.lua 在空环境里执行，碰不到 os", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local marker = T.tmpdir() .. "/keep"
    T.write(marker, "x")
    T.sh("mkdir -p '" .. root .. "/Evil'")
    T.write(root .. "/Evil/theme.lua", 'os.remove("' .. marker .. '") return { conf = {} }')
    T.eq((Theme.apply("Evil")), false)
    T.eq(T.read(marker), "x")
end)

T.test("theme: unsaved 识别没存进主题的外观配置", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    T.eq(Theme.unsaved(), false)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    T.eq(Theme.unsaved(), true)
    T.ok(Theme.save("A", META))
    T.ok(Theme.apply("A"))
    T.eq(Theme.unsaved(), false)
    T.conf.badge_scale = 2
    T.eq(Theme.unsaved(), true)
end)

T.test("theme: 改过壁纸再应用带壁纸的主题算有未保存修改", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/w.png", "W")
    T.write(src .. "/x.png", "X")
    T.native["features.wallpaper"] = { wallpaper_enabled = true, wallpaper_custom_image = src .. "/w.png" }
    T.ok(Theme.save("A", META))
    T.ok(Theme.apply("A"))
    local wp = T.native["features.wallpaper"]
    T.eq(wp.wallpaper_custom_image, root .. "/A/assets/w.png")
    T.eq(Theme.unsaved("A"), false)
    wp.wallpaper_custom_image = src .. "/x.png"
    T.eq(Theme.dirty("A"), true)
    T.eq(Theme.unsaved("A"), true)
end)

T.test("theme: 没有应用中的主题时，壁纸会被目标主题覆盖也要提醒", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/w.png", "W")
    T.native["features.wallpaper"] = { wallpaper_enabled = true, wallpaper_custom_image = src .. "/w.png" }
    T.ok(Theme.save("A", META))
    T.native["features.wallpaper"] = { wallpaper_enabled = false }
    T.eq(Theme.unsaved("A"), true)
end)

T.test("theme: 壁纸部件启用再停用还原原来的壁纸", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/w.png", "W")
    T.write(src .. "/mine.png", "M")
    T.native["features.wallpaper"] = { wallpaper_enabled = true, wallpaper_custom_image = src .. "/w.png" }
    T.ok(Theme.save("A", META))
    T.native["features.wallpaper"] = { wallpaper_enabled = true, wallpaper_custom_image = src .. "/mine.png" }
    T.ok(Theme.applyPart("A", "wallpaper", true))
    T.eq(T.native["features.wallpaper"].wallpaper_custom_image, root .. "/A/assets/w.png")
    T.eq(T.conf.theme_parts, { wallpaper = "A/wallpaper" })
    T.ok(Theme.applyPart("A", "wallpaper", false))
    T.eq(T.native["features.wallpaper"].wallpaper_custom_image, src .. "/mine.png")
    T.eq(T.conf.theme_parts, {})
end)

T.test("theme: 存档的整包 conf 由部件拼出，改部件后两边一致", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/a.png", "A")
    T.conf.badge_src = src .. "/a.png"
    T.conf.badge_scale = 2
    T.ok(Theme.save("A", META))
    T.ok(Theme.updatePartConf("A", "badge1", { badge_src = "/elsewhere/a.png", badge_scale = 3 }))
    local data = dofile(root .. "/A/theme.lua")
    T.eq(data.conf, { badge_src = "/elsewhere/a.png", badge_scale = 3 })
    T.eq(data.kind, "moonbeautify-theme")
end)

T.test("theme: 删部件回收没人用的图，保留其他部件和当前设置在用的图", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/a.png", "A")
    T.write(src .. "/b.png", "B")
    T.sh("mkdir -p '" .. src .. "/frames'")
    T.write(src .. "/frames/1.jpg", "J1")
    T.conf.badge_src = src .. "/a.png"
    T.conf.badge2_src = src .. "/b.png"
    T.conf.frame_dir = src .. "/frames"
    T.ok(Theme.save("A", META))
    -- 用户把主题里的 b.png 挪去当吧唧 3，原来的吧唧都清掉
    T.conf.badge_src, T.conf.badge2_src, T.conf.frame_dir = nil, nil, nil
    T.conf.badge3_src = root .. "/A/assets/b.png"
    T.ok(Theme.deletePart("A", "badge1"))
    T.ok(Theme.deletePart("A", "badge2"))
    -- 剩下的只该是：当前设置在用的 b.png、frame1 部件的 frames、以及封面（收编顺序随 pairs，不固定）
    local cover = dofile(root .. "/A/theme.lua").cover:match("^@assets/([^/]+)")
    local want = { ["b.png"] = true, frames = true, [cover] = true }
    local got = {}
    for name in io.popen("ls '" .. root .. "/A/assets'"):lines() do got[name] = true end
    T.eq(got, want)
    T.eq(T.read(root .. "/A/assets/frames/1.jpg"), "J1")
end)

T.test("theme: 删除应用中的主题时引用转给内容相同的另一套", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "SAME")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    T.ok(Theme.save("B", META))
    T.ok(Theme.apply("A"))
    T.eq(T.conf.badge_src, root .. "/A/assets/a.png")
    T.ok(Theme.delete("A"))
    T.eq(T.conf.badge_src, root .. "/B/assets/a.png")
    T.eq(T.conf.active_theme, "B")
end)

T.test("theme: coverPath 优先 theme.cover，否则取 assets 第一张图", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/z.png"
    T.write(img, "PNG")
    T.conf.badge_src = img
    T.ok(Theme.save("C", META))
    local path = Theme.coverPath("C")
    T.ok(path and path:find("assets/", 1, true), "应能解析出封面路径")
    T.eq(T.read(path), "PNG")
    T.eq(Theme.coverPath("不存在"), nil)
end)

T.test("theme: 保存要求作者和版本，meta 可读回", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    local ok, err = Theme.save("M")
    T.eq(ok, false)
    T.ok(err and err:find("作者"), err)
    T.ok(Theme.save("M", { author = "安齐", pack_version = "2.1" }))
    local meta = Theme.meta("M")
    T.eq(meta.author, "安齐")
    T.eq(meta.pack_version, "2.1")
    T.ok(meta.cover)
    T.eq(T.conf.theme_author, "安齐")
    local conf = Theme.previewConf("M")
    T.ok(conf and conf.badge_src and conf.badge_src:find("/M/assets/", 1, true))
end)

T.test("theme: 壁纸部件的键跟着月读的壁纸设置走", function()
    local MOD = "moonbeautify.themes.wallpaper_part"
    local saved, savedPreload = package.loaded[MOD], package.preload["features.wallpaper.setting"]
    package.loaded[MOD], package.loaded["features.wallpaper.setting"] = nil, nil
    package.preload["features.wallpaper.setting"] = function()
        return { defaults = { wallpaper_brand_new = true }, keys = { "wallpaper_image_home" } }
    end
    local W = require(MOD)
    package.loaded[MOD], package.preload["features.wallpaper.setting"] = saved, savedPreload
    package.loaded["features.wallpaper.setting"] = nil
    T.eq(W.matches({ wallpaper_brand_new = true }), false)
    T.eq(W.matches({ wallpaper_source = "x" }), false)
    T.eq(W.matches({ wallpaper_not_a_key = 1 }), true)
end)

T.test("theme: 壁纸 apply 会补回 defaults，不把 opacity 冲成 nil", function()
    local MOD = "moonbeautify.themes.wallpaper_part"
    local saved, savedPreload = package.loaded[MOD], package.preload["features.wallpaper.setting"]
    package.loaded[MOD], package.loaded["features.wallpaper.setting"] = nil, nil
    package.preload["features.wallpaper.setting"] = function()
        return {
            defaults = { wallpaper_enabled = true, wallpaper_opacity = 30, wallpaper_topbar = true },
            keys = { "wallpaper_image_home", "wallpaper_home" },
        }
    end
    T.native["features.wallpaper"] = { wallpaper_opacity = 80, wallpaper_image_home = "/old.png" }
    local W = require(MOD)
    W.apply({ wallpaper_home = true, wallpaper_image_home = "/new.png" })
    local c = T.native["features.wallpaper"]
    T.eq(c.wallpaper_image_home, "/new.png")
    T.eq(c.wallpaper_home, true)
    -- 主题没写的默认键必须还在，否则月读设置页拼接 "%" 会崩
    T.eq(c.wallpaper_opacity, 30)
    T.eq(c.wallpaper_enabled, true)
    T.eq(c.wallpaper_topbar, true)
    package.loaded[MOD], package.preload["features.wallpaper.setting"] = saved, savedPreload
    package.loaded["features.wallpaper.setting"] = nil
end)

T.test("theme: chrome 主题色 apply/capture/shareable", function()
    local MOD = "moonbeautify.themes.chrome_part"
    local saved = package.loaded[MOD]
    package.loaded[MOD] = nil
    T.native["ui"] = { theme_preset = "ocean", theme_color = 0x205CA8 }
    local C = require(MOD)
    T.eq(C.shareable({ theme_color = 0xE67E22 }), true)
    T.eq(C.shareable({ theme_preset = "amber" }), true)
    T.eq(C.shareable({}), false)
    T.ok(C.apply({ theme_preset = nil, theme_color = 0xE67E22 }))
    T.eq(T.native["ui"].theme_preset, nil)
    T.eq(T.native["ui"].theme_color, 0xE67E22)
    local snap = C.capture()
    T.eq(snap.theme_color, 0xE67E22)
    package.loaded[MOD] = saved
end)

T.test("theme: 保存不收首页布局，应用也不改用户的放置表和并排", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    T.native["desktop.pages.home"] = {
        home_widgets = {
            { id = "clock_weather", page = 1, order = 1, height = "default" },
        },
    }
    T.conf.badge_src = T.tmpdir() .. "/b.png"
    T.write(T.conf.badge_src, "B")
    T.conf.rows = { { "ext.beautify.badge", "ext.beautify.badge2" } }
    T.conf.widget_pad = { ["ext.beautify.badge"] = 6, recent_hero = 8 }
    T.ok(Theme.save("A", META))
    local saved = T.read(root .. "/A/theme.lua")
    T.ok(not saved:find("home_widgets", 1, true), "首页放置表不进主题")
    T.ok(not saved:find("recent_hero", 1, true), "别人的组件设置不进主题")
    T.ok(saved:find("ext.beautify.badge", 1, true), "月华组件自己的间距要进主题")
    T.native["desktop.pages.home"].home_widgets = {
        { id = "hitokoto", page = 1, order = 1, height = "default" },
    }
    T.conf.rows = { { "clock", "weather" } }
    T.ok(Theme.apply("A"))
    T.eq(T.native["desktop.pages.home"].home_widgets[1].id, "hitokoto")
    T.eq(T.conf.rows, { { "clock", "weather" } })
    T.eq(T.conf.widget_pad["ext.beautify.badge"], 6)
    T.eq(T.conf.widget_pad.recent_hero, nil)
end)

T.test("theme: 壁纸 capture 要把 defaults 细节写进主题，不能只剩图", function()
    local MOD = "moonbeautify.themes.wallpaper_part"
    local saved, savedPreload = package.loaded[MOD], package.preload["features.wallpaper.setting"]
    package.loaded[MOD], package.loaded["features.wallpaper.setting"] = nil, nil
    package.preload["features.wallpaper.setting"] = function()
        return {
            defaults = {
                wallpaper_enabled = true,
                wallpaper_opacity = 30,
                wallpaper_contain = false,
                wallpaper_topbar = true,
                wallpaper_tabbar = true,
            },
            keys = { "wallpaper_image_home", "wallpaper_home", "wallpaper_opacity_home" },
        }
    end
    -- 用户只选了图，细节靠默认——capture 也必须带上
    T.native["features.wallpaper"] = {
        wallpaper_home = true,
        wallpaper_image_home = "/home.png",
        wallpaper_opacity_home = 100,
    }
    local W = require(MOD)
    local snap = W.capture()
    T.eq(snap.wallpaper_image_home, "/home.png")
    T.eq(snap.wallpaper_opacity_home, 100)
    T.eq(snap.wallpaper_opacity, 30)
    T.eq(snap.wallpaper_contain, false)
    T.eq(snap.wallpaper_topbar, true)
    T.eq(snap.wallpaper_tabbar, true)
    T.eq(snap.wallpaper_enabled, true)
    package.loaded[MOD], package.preload["features.wallpaper.setting"] = saved, savedPreload
    package.loaded["features.wallpaper.setting"] = nil
end)

T.test("theme: 月读长按换的页签图标（订阅/拓展）并进底栏部件", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local src = T.tmpdir()
    T.write(src .. "/home.png", "H")
    T.write(src .. "/sub.png", "S")
    T.write(src .. "/ext.png", "E")
    T.conf.tab_icons = { home = src .. "/home.png" }
    T.native["desktop"] = { tab_icons = {
        subscribe = src .. "/sub.png", extensions = src .. "/ext.png",
        home = src .. "/ignored.png", gone = src .. "/missing.png",
    } }
    T.ok(Theme.save("Tabs", META))
    local icons
    for _, p in ipairs(Theme.parts("Tabs")) do
        if p.slot == "tab_icons" then icons = p.conf.tab_icons end
    end
    T.eq(icons, {
        home = root .. "/Tabs/assets/home.png",
        subscribe = root .. "/Tabs/assets/sub.png",
        extensions = root .. "/Tabs/assets/ext.png",
    })
    -- 当前配置不被改写：月读原生那份仍归月读管
    T.eq(T.conf.tab_icons, { home = src .. "/home.png" })
end)

local function withFonts(fn)
    local saved = package.loaded["ui.fonts"]
    local fontsDir = T.tmpdir()
    local calls = {}
    package.loaded["ui.fonts"] = {
        pathForId = function(id) return T.fontFile end,
        userFontPath = function(name) return fontsDir .. "/" .. name end,
        settingsFontsDir = function() return fontsDir end,
        set = function(id, name)
            calls[#calls + 1] = id
            local ui = T.native["ui"]
            ui.ui_font, ui.ui_font_name = id, id ~= "" and name or ""
            return true
        end,
        applyCurrent = function() calls[#calls + 1] = "apply" end,
    }
    local ok, err = pcall(fn, fontsDir, calls)
    package.loaded["ui.fonts"] = saved
    T.fontFile = nil
    if not ok then error(err, 0) end
end

T.test("theme: 界面字体按用户选择收进主题，字体文件不当封面", function()
    withFonts(function()
        local root = T.tmpdir()
        Theme.setRoot(root)
        local src = T.tmpdir()
        T.fontFile = src .. "/kai.ttf"
        T.write(T.fontFile, "FONT")
        T.native["ui"] = { ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = true }
        T.ok(Theme.save("NoFont", META))
        for _, p in ipairs(Theme.parts("NoFont")) do T.ok(p.type ~= "font", "没选就不收字体") end
        T.ok(Theme.save("WithFont", { author = "a", pack_version = "1", font = true }))
        local font
        for _, p in ipairs(Theme.parts("WithFont")) do
            if p.type == "font" then font = p.conf end
        end
        T.eq(font, {
            ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = true,
            font_file = root .. "/WithFont/assets/kai.ttf",
        })
        T.eq(T.read(root .. "/WithFont/assets/kai.ttf"), "FONT")
        T.eq(Theme.coverPath("WithFont"), nil)
    end)
end)

T.test("theme: 应用带字体的主题把字体装进字体目录再切换", function()
    withFonts(function(fontsDir, calls)
        local root = T.tmpdir()
        Theme.setRoot(root)
        local src = T.tmpdir()
        T.fontFile = src .. "/kai.ttf"
        T.write(T.fontFile, "FONT")
        T.native["ui"] = { ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = true }
        T.ok(Theme.save("F", { author = "a", pack_version = "1", font = true }))
        T.native["ui"] = { ui_font = "", ui_font_name = "", font_bold = false }
        T.eq(Theme.unsaved("F"), true)
        T.ok(Theme.apply("F"))
        T.eq(T.read(fontsDir .. "/kai.ttf"), "FONT")
        T.eq(calls, { "kai.ttf", "apply" })
        T.eq(T.native["ui"].font_bold, true)
        T.eq(Theme.dirty("F"), false)
    end)
end)

T.test("theme: 字体市场有的字体只记 uid，不收文件", function()
    withFonts(function()
        local root = T.tmpdir()
        Theme.setRoot(root)
        T.fontFile = T.tmpdir() .. "/kai.ttf"
        T.write(T.fontFile, "FONT")
        T.native["ui"] = { ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = false }
        T.ok(Theme.save("Remote", { author = "a", pack_version = "1", font = true, font_remote = { id = "f_1" } }))
        local font
        for _, p in ipairs(Theme.parts("Remote")) do
            if p.type == "font" then font = p.conf end
        end
        T.eq(font, { ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = false, font_uid = "f_1" })
        T.eq(T.read(root .. "/Remote/assets/kai.ttf"), nil)
    end)
end)

T.test("theme: 应用时本机没有字体就问要不要从字体市场下载，装好再切换", function()
    local mods = { "ui.fonts.catalog", "ui.themes.widgets.confirm", "moonbeautify.ui.common", "ffi/util" }
    local saved, toasts, asked = {}, {}, {}
    for _, m in ipairs(mods) do saved[m] = package.loaded[m] end
    package.loaded["ffi/util"] = { template = function(s) return s end }
    withFonts(function(fontsDir, calls)
        local item = { id = "f_1", filename = "kai.ttf", size_label = "3 MB" }
        package.loaded["ui.fonts.catalog"] = {
            listOnlineAsync = function(cb) cb({ item }) end,
            targetFilename = function(it) return it.filename end,
            downloadToUserAsync = function(it, _p, cb)
                T.fontFile = fontsDir .. "/" .. it.filename
                T.write(T.fontFile, "FONT")
                cb(true, it.filename)
            end,
        }
        package.loaded["ui.themes.widgets.confirm"] = {
            new = function(_self, o) return { show = function() asked[#asked + 1] = o.text o.ok_callback() end } end,
        }
        package.loaded["moonbeautify.ui.common"] = { toast = function(t) toasts[#toasts + 1] = t end }
        local root = T.tmpdir()
        Theme.setRoot(root)
        T.native["ui"] = { ui_font = "kai.ttf", ui_font_name = "楷体", font_bold = true }
        T.ok(Theme.save("R", { author = "a", pack_version = "1", font = true, font_remote = item }))
        T.native["ui"] = { ui_font = "", ui_font_name = "", font_bold = false }
        T.fontFile = nil
        T.ok(Theme.apply("R"))
        T.eq(#asked, 1)
        T.eq(calls, { "kai.ttf", "apply" })
        T.eq(T.native["ui"].ui_font, "kai.ttf")
        T.eq(T.native["ui"].font_bold, true)
    end)
    for _, m in ipairs(mods) do package.loaded[m] = saved[m] end
end)

T.test("theme: 彩色部件带上饱和度，老主题没存饱和度不动用户档位", function()
    local MOD = "moonbeautify.themes.chrome_part"
    local saved = package.loaded[MOD]
    package.loaded[MOD] = nil
    local C = require(MOD)
    T.native["ui"] = { theme_preset = "amber", color_saturation = "high" }
    T.eq(C.capture(), { theme_preset = "amber", color_saturation = "high" })
    T.ok(C.apply({ theme_preset = "ocean" }))
    T.eq(T.native["ui"].color_saturation, "high")
    T.ok(C.apply({ theme_preset = "pine", color_saturation = "max" }))
    T.eq(T.native["ui"], { theme_preset = "pine", color_saturation = "max" })
    T.eq(C.matches({ theme_preset = "pine", color_saturation = "low" }), false)
    package.loaded[MOD] = saved
end)

T.test("theme: 候选翻页单独选的图会收进主题，没选时带上旁边的 ime_nav", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local dir = T.tmpdir()
    T.write(dir .. "/ime_func.png", "FUNC")
    T.write(dir .. "/ime_nav.png", "NAV")
    T.conf.ime_bg = { regions = { func = { src = dir .. "/ime_func.png" } } }
    T.ok(Theme.save("A", META))
    T.eq(T.read(root .. "/A/assets/ime_func.png"), "FUNC")
    T.eq(T.read(root .. "/A/assets/ime_nav.png"), "NAV")
    local saved = T.read(root .. "/A/theme.lua")
    T.ok(saved:find('"@assets/ime_nav.png"', 1, true), "没选也要把旁边的翻页键皮写进主题")
    T.eq(T.conf.ime_bg.regions.nav, nil, "收编只改快照，不改当前配置")

    T.write(dir .. "/arrows.png", "ARR")
    T.conf.ime_bg = { regions = {
        func = { src = dir .. "/ime_func.png" },
        nav = { src = dir .. "/arrows.png" },
    } }
    T.ok(Theme.save("B", META))
    T.eq(T.read(root .. "/B/assets/arrows.png"), "ARR")
    T.eq(T.read(root .. "/B/assets/ime_nav.png"), nil)
    T.ok(T.read(root .. "/B/theme.lua"):find('"@assets/arrows.png"', 1, true), "选中的翻页键皮应改成 @assets 引用")
end)

T.test("theme: 保存和应用都记住主题名，供下次保存预填", function()
    local root = T.tmpdir()
    Theme.setRoot(root)
    local img = T.tmpdir() .. "/a.png"
    T.write(img, "A")
    T.conf.badge_src = img
    T.ok(Theme.save("A", META))
    T.eq(T.conf.theme_last_name, "A")
    T.ok(Theme.save("B", META))
    T.ok(Theme.apply("A"))
    T.eq(T.conf.theme_last_name, "A")
    T.ok(not T.read(root .. "/A/theme.lua"):find("theme_last_name", 1, true), "本机状态不进主题")
end)

T.test("preview: 首页只画月华自己的吧唧和相框，锁屏单独成屏", function()
    local plan = require("moonbeautify.ui.theme_preview").layout({
        { slot = "badge1", type = "badge" },
        { slot = "badge2", type = "badge" },
        { slot = "frame1", type = "frame" },
        { slot = "home", type = "home", conf = { home_widgets = {
            { id = "clock_weather", page = 1, order = 1 },
            { id = "ext.beautify.badge", page = 1, order = 2 },
            { id = "ext.beautify.badge2", page = 1, order = 3 },
            { id = "ext.beautify.frame", page = 1, order = 4 },
            { id = "recent_hero", page = 1, order = 5 },
        } } },
        { slot = "comp", type = "component", conf = { rows = {
            { "ext.beautify.badge", "ext.beautify.frame" },
            { "ext.beautify.badge", "ext.beautify.badge2" },
        } } },
        { slot = "tab_icons", type = "icons", conf = {
            tab_icons = { home = "h.png", settings = "s.png" },
            tab_order = { "home", "settings" },
        } },
        { slot = "wallpaper", type = "wallpaper", conf = { wallpaper_image_home = "wp.png" } },
        { slot = "lockscreen", type = "lockscreen", conf = {
            lock_screen_custom_image = "lk.png",
            lock_screen_custom_message = "再睡五分钟",
        } },
        { slot = "chrome", type = "chrome", conf = { theme_color = 0xE67E22 } },
        { slot = "font", type = "font", conf = { ui_font_name = "楷体" } },
        { slot = "ime", type = "ime", conf = { ime_bg = { regions = {
            letter = { src = "a.png" }, space = { src = "b.png" },
        } } } },
    })
    T.eq(plan.home.blocks[1], { kind = "badges", slots = { "badge1", "badge2" } })
    T.eq(plan.home.blocks[2], { kind = "frame", slot = "frame1" })
    T.eq(plan.home.wallpaper, "wp.png")
    T.eq(plan.home.tabs, { "h.png", "s.png" })
    T.eq(plan.home.keys, { "a.png", "b.png" })
    T.eq(plan.home.font, "楷体")
    T.eq(plan.home.accent, 0xE67E22)
    T.eq(plan.lock, { image = "lk.png", message = "再睡五分钟", accent = 0xE67E22 })
    T.eq(plan.pages, {})
    T.eq(plan.ime, {
        keys = { "a.png", "b.png" },
        regions = { letter = "a.png", space = "b.png" },
    })
    T.eq(plan.chrome, 0xE67E22)
end)

T.test("preview: 各页壁纸和候选翻页各自入账，首页不收它们", function()
    local plan = require("moonbeautify.ui.theme_preview").layout({
        { slot = "wallpaper", type = "wallpaper", conf = {
            wallpaper_image_home = "h.png",
            wallpaper_image_library = "lib.png",
            wallpaper_image_reader = "r.png",
            wallpaper_contain_reader = true,
        } },
        { slot = "ime", type = "ime", conf = { ime_bg = {
            src = "bg.png",
            regions = { letter = { src = "a.png" }, nav = { src = "n.png" } },
        } } },
    })
    T.eq(plan.home.wallpaper, "h.png")
    T.eq(plan.pages, {
        { id = "library", path = "lib.png", contain = false },
        { id = "reader", path = "r.png", contain = true },
    })
    T.eq(plan.ime, {
        bg = "bg.png",
        keys = { "a.png", "n.png" },
        regions = { letter = "a.png", nav = "n.png" },
    })
    T.eq(plan.chrome, nil)
end)

T.test("theme: 阅读排版保存纸色和边距，开着的书立刻重排", function()
    local MOD = "moonbeautify.themes.reader_part"
    local saved = package.loaded[MOD]
    package.loaded[MOD] = nil
    local store = {}
    local function box(data)
        return {
            data = data,
            readSetting = function(self, k) return self.data[k] end,
            saveSetting = function(self, k, v) self.data[k] = v end,
        }
    end
    G_reader_settings = box(store)
    local calls = {}
    local doc = box({})
    local ui = {
        document = {
            configurable = {
                h_page_margins = { 12, 18 },
                t_page_margin = 10,
                b_page_margin = 40,
                sync_t_b_page_margins = 0,
            },
            setBackgroundColor = function(_, color) calls.bg = color end,
        },
        doc_settings = doc,
        typeset = {
            onSetPageHorizMargins = function(_, m) calls.h = { m[1], m[2] } end,
            onSetPageTopAndBottomMargin = function(_, m) calls.tb = { m[1], m[2] } end,
        },
    }
    package.loaded["apps/reader/readerui"] = { instance = ui }
    local R = require(MOD)
    T.eq(R.shareable({}), false)
    T.eq(R.shareable({ background = "#FFFFFF" }), true)
    T.eq(R.shareable({ sync_t_b_page_margins = 0 }), true)
    local snap = R.capture()
    T.eq(snap.h_page_margins, { 12, 18 })
    T.eq(snap.b_page_margin, 40)
    T.eq(snap.background, nil)
    store.cre_background_color = "#FFF8F0"
    store.copt_h_page_margins = { 1, 1 }
    snap = R.capture()
    T.eq(snap.h_page_margins, { 12, 18 }, "开着书以这本书的边距为准")
    T.eq(snap.background, "#FFF8F0")
    ui.tearing_down = true
    snap = R.capture()
    T.eq(snap.h_page_margins, { 1, 1 }, "书在关的时候用全局默认")
    ui.tearing_down = false
    T.ok(R.apply({
        background = "#FFFFFF",
        h_page_margins = { 20, 20 },
        t_page_margin = 15,
        b_page_margin = 0,
        sync_t_b_page_margins = 0,
    }))
    T.eq(store.cre_background_color, 0xFFFFFF)
    T.eq(store.copt_h_page_margins, { 20, 20 })
    T.eq(store.copt_b_page_margin, 0)
    T.eq(store.copt_sync_t_b_page_margins, 0)
    T.eq(calls.bg, 0xFFFFFF)
    T.eq(calls.h, { 20, 20 })
    T.eq(calls.tb, { 15, 0 })
    T.eq(doc.data.copt_b_page_margin, 0)
    T.eq(doc.data.cre_background_color, nil, "纸色不写进这本书的 sidecar")
    T.eq(R.matches({
        background = "#FFFFFF", h_page_margins = { 20, 20 },
        t_page_margin = 15, b_page_margin = 0, sync_t_b_page_margins = 0,
    }), true)
    store.cre_background_color = "#F7E6D4"
    R.repairBackground()
    T.eq(store.cre_background_color, 0xF7E6D4)
    T.eq(R.apply({ h_page_margins = "nope" }), false)
    package.loaded[MOD] = saved
    package.loaded["apps/reader/readerui"] = nil
    G_reader_settings = nil
end)

T.test("parts: skin 单独成控件皮肤部件", function()
    local Parts = require("moonbeautify.themes.parts")
    local skin_parts = Parts.splitConf({ skin = { roof = "a.png", tab = "roof" } })
    T.eq(#skin_parts, 1, "skin 不进其他")
    T.eq(skin_parts[1].slot, "skin")
    T.eq(skin_parts[1].type, "skin")
    T.eq(skin_parts[1].conf.skin.roof, "a.png")
    T.eq(skin_parts[1].conf.skin.tab, "roof")
end)
