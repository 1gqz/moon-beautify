--[[--
主题包：整套美化配置 + 图片素材，存成固定目录里的可切换主题，也能打包成 zip 分享。

固定目录（Path.root 之下，真机是 koreader/.moon/beautify/themes/<主题名>/）：
    theme.lua   -- return { name = "chiikawa1", conf = {...}, parts = {...} }
    assets/     -- 主题用到的全部图片

v2 主题包以 parts（可独立启用/停用的部件列表）为唯一数据源；整包 conf 写盘时由 parts
拼出来，只给旧版插件整包应用用，本版读取时不信它。v1 老包只有 conf，照常兼容。

theme.lua 里图片路径写成 "@assets/文件名"，应用时替换成主题目录下的绝对路径——
同一份主题拷到任何设备都直接可用，图片文件名冲突自动重编号。

- 保存主题：把当前配置快照成主题（图片收编进 assets），不改变“应用中”的主题
- 应用主题：合并回当前配置（排除 last_dir 等本机状态键），改过的配置随时能切回来
- 导出 zip：theme.lua + assets 打包（KOReader 自带的 ffi/archiver.Writer，STORED）
- 导入 zip：解到主题目录（用月读自带的 ffi/archiver.Reader），名字取包内 theme.lua 的
  name 字段，没有就用 zip 文件名；同名主题直接覆盖

zip 包是一段 Lua 代码 + 图片，导入等于执行 theme.lua——只导入自己信任的文件。

@module moonbeautify.themes.theme
--]]--

local lfs = require("libs/libkoreader-lfs")
local Log = require("utils.log")
local Fs = require("utils.fs")
local Image = require("utils.image")
local Paths = require("utils.paths")
local Pick = require("moonbeautify.core.pick")
local Store = require("moonbeautify.core.store")
local _ = require("moonbeautify.l10n")
local Parts = require("moonbeautify.themes.parts")
local PartCopy = require("moonbeautify.themes.part_copy")

local Theme = {}

--- 主题包格式标识与版本：theme.lua 返回值里带 kind = THEME_KIND 才认作月读美化主题包
local THEME_KIND = "moonbeautify-theme"
local THEME_FORMAT = 2

--- 本机状态类键：不进主题、主题里出现也忽略
local LOCAL_KEYS = {
    last_dir = true,
    update_checked_at = true,
    update_auto = true,
    active_theme = true,
    theme_author = true,   -- 保存主题时记住的作者，本机偏好
    theme_last_name = true, -- 上次保存/应用的主题名，保存框预填
    debug_mode = true,      -- 调试模式：开启后主题文件变动自动重新应用
    theme_stamp = true,     -- 应用时主题文件的指纹，热重载靠它判断是否变动
}
for k in pairs(Parts.LOCAL_KEYS) do LOCAL_KEYS[k] = true end

local ASSET_MARK = "@assets/"

local function note(...)
    local args = { ... }
    pcall(function()
        local out = {}
        for i = 1, #args do out[i] = tostring(args[i]) end
        Log.warn(table.concat(out, " "))
        if Log.flush then Log.flush() end
    end)
end

--- 读 theme.lua。它是纯数据 `return {...}`，放进空环境执行：导入的包碰不到 os / io / require
---@param path string
---@return table|nil data, string|nil err
local function loadData(path)
    local chunk, err = loadfile(path)
    if not chunk then return nil, err end
    setfenv(chunk, {})
    local ok, data = pcall(chunk)
    if not ok then return nil, tostring(data) end
    if type(data) ~= "table" then return nil, "not a table" end
    -- 旧主题的「主题色」部件已并入配色 / 夜间配色（skin.accent），读进来就丢掉
    if type(data.parts) == "table" then
        local kept = {}
        for _i, part in ipairs(data.parts) do
            if type(part) ~= "table" or part.type ~= "chrome" then kept[#kept + 1] = part end
        end
        data.parts = kept
    end
    return data
end

--- 测试可注入根目录；正常走 Paths.root()/beautify/themes
function Theme.setRoot(dir)
    Theme._root = dir
end

function Theme.root()
    if Theme._root then return Theme._root end
    return Paths.root() .. "/beautify/themes"
end

--- 主题名收成安全的目录名：保留中英文数字点横线下划线，其余换 _，空名字拒绝
---@param name any
---@return string|nil
function Theme.sanitize(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    name = name:gsub("[^%w%._%-\128-\255]", "_")
    name = name:gsub("_+$", ""):gsub("^_+", "")
    if name == "" then return nil end
    if #name > 48 then name = name:sub(1, 48) end
    -- 纯点名会指向 root 或其上级，.import- 是导入暂存目录的保留前缀
    if name:match("^%.+$") or name:sub(1, 8) == ".import-" then return nil end
    return name
end

function Theme.dir(name)
    local safe = Theme.sanitize(name)
    if not safe then return nil end
    return Theme.root() .. "/" .. safe
end

--- 读取主题包数据（v1/v2 通用）
---@return table|nil data, string|nil dir
local function loadThemeData(name)
    local dir = Theme.dir(name)
    if not dir or lfs.attributes(dir .. "/theme.lua", "mode") ~= "file" then
        return nil, nil
    end
    local data = loadData(dir .. "/theme.lua")
    if not data then return nil, nil end
    return data, dir
end

local function coverPath(data, dir)
    local function ok(path)
        return type(path) == "string" and path ~= ""
            and lfs.attributes(path, "mode") == "file" and path or nil
    end
    if type(data) == "table" and type(data.cover) == "string" then
        local cover = data.cover
        if cover:sub(1, #ASSET_MARK) == ASSET_MARK then
            local hit = ok(dir .. "/assets/" .. cover:sub(#ASSET_MARK + 1))
            if hit then return hit end
        else
            local hit = ok(cover) or ok(dir .. "/" .. cover) or ok(dir .. "/assets/" .. cover)
            if hit then return hit end
        end
    end
    -- 没声明 cover：assets 里第一张图凑合当封面
    local assets = dir .. "/assets"
    if lfs.attributes(assets, "mode") ~= "directory" then return nil end
    local names = {}
    for f in lfs.dir(assets) do
        if f ~= "." and f ~= ".." then
            local ext = f:lower():match("%.([^.]+)$")
            if ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "webp" or ext == "gif" then
                names[#names + 1] = f
            end
        end
    end
    table.sort(names)
    return names[1] and ok(assets .. "/" .. names[1]) or nil
end

--- 主题封面绝对路径；没有封面 / 文件缺失返回 nil。
---@param name string
---@return string|nil path
function Theme.coverPath(name)
    local data, dir = loadThemeData(name)
    if not dir then return nil end
    return coverPath(data, dir)
end

--- 已保存的主题名列表（排序）。不碰导入暂存目录：后台可能正在解包。
---@return string[]
function Theme.list()
    local out = {}
    local root = Theme.root()
    if lfs.attributes(root, "mode") ~= "directory" then return out end
    for name in lfs.dir(root) do
        if name ~= "." and name ~= ".." and name:sub(1, 8) ~= ".import-"
            and lfs.attributes(root .. "/" .. name, "mode") == "directory"
            and lfs.attributes(root .. "/" .. name .. "/theme.lua", "mode") == "file" then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end


--- 主题占用统计：图片张数 + 总大小（KB）
---@param name string
---@return integer images, integer kb
function Theme.stat(name)
    local dir = Theme.dir(name)
    local images, bytes = 0, 0
    local assets = dir and (dir .. "/assets") or nil
    if assets and lfs.attributes(assets, "mode") == "directory" then
        local function count(d)
            for f in lfs.dir(d) do
                if f ~= "." and f ~= ".." then
                    local p = d .. "/" .. f
                    local attr = lfs.attributes(p)
                    if attr and attr.mode == "directory" then
                        count(p)
                    elseif attr and attr.mode == "file" then
                        images = images + 1
                        bytes = bytes + (attr.size or 0)
                    end
                end
            end
        end
        count(assets)
    end
    return images, math.ceil(bytes / 1024)
end

--- 值序列化成 Lua 字面量（配置里只有 string / number / boolean / table）
local function dump(value, depth, seen, out)
    local t = type(value)
    if t == "string" then
        out[#out + 1] = string.format("%q", value)
    elseif t == "number" then
        out[#out + 1] = string.format("%.14g", value)
    elseif t == "boolean" then
        out[#out + 1] = tostring(value)
    elseif t == "table" then
        if seen[value] or depth > 10 then
            out[#out + 1] = "nil"
            return
        end
        seen[value] = true
        out[#out + 1] = "{\n"
        for k, v in pairs(value) do
            out[#out + 1] = string.rep(" ", (depth + 1) * 2)
            if type(k) == "string" and k:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                out[#out + 1] = k
            elseif type(k) == "string" then
                out[#out + 1] = "[" .. string.format("%q", k) .. "]"
            else
                out[#out + 1] = "[" .. tostring(k) .. "]"
            end
            out[#out + 1] = " = "
            dump(v, depth + 1, seen, out)
            out[#out + 1] = ",\n"
        end
        out[#out + 1] = string.rep(" ", depth * 2) .. "}"
    else
        out[#out + 1] = "nil"
    end
end

local function serialize(data)
    local out = {
        "-- moon-beautify 主题包（月读美化插件）\n"
        .. "-- 图片路径是 @assets/ 相对引用，随包的 assets/ 文件夹走\nreturn " }
    dump(data, 0, {}, out)
    out[#out + 1] = "\n"
    return table.concat(out)
end

local deepcopy = Parts.copy
local walk = Parts.walk

--- 字体文件（界面字体、锁屏文字海报字体）跟图片一样随主题走
local function isFontFile(s)
    return s:lower():match("%.[ot]t[fc]$") ~= nil or s:lower():match("%.woff2?$") ~= nil
end

--- 把配置里指向真实图片/字体/图片文件夹的路径收编进 assetsDir，改成 @assets/ 引用
--- 同一个源文件多处引用只收编一份；文件夹整目录收编，写 @assets/目录名
---@param conf table
---@param assetsDir string
---@return integer copied 收编的图片数
---@return string|nil first 第一张收编的文件名（当封面用）
---@return string|nil err 写入失败原因
local function collectAssets(conf, assetsDir)
    local used = PartCopy.usedNames(assetsDir)
    local copied = 0
    local first = nil
    local err
    local seen = {}  -- 源路径 → assets 文件名/目录名
    walk(conf, function(s)
        if seen[s] then return ASSET_MARK .. seen[s] end
        if not Image.suffix(s) and not isFontFile(s) then
            local images = Pick.listImages(s)
            if #images == 0 then return s end
            local name = PartCopy.uniqueName(used, s:match("([^/\\]+)$") or "folder")
            if not PartCopy.copyDir(s, assetsDir .. "/" .. name) then
                err = err or _("写不了图片 %s", name)
                return s
            end
            seen[s] = name
            copied = copied + #images
            if not first then first = name .. "/" .. images[1]:match("[^/]+$") end
            return ASSET_MARK .. name
        end
        if lfs.attributes(s, "mode") ~= "file" then return s end
        local data = Fs.read(s)
        if not data or data == "" then return s end
        local asset = PartCopy.uniqueName(used, s:match("([^/\\]+)$") or "asset.bin")
        if not Fs.write(assetsDir .. "/" .. asset, data) then
            err = err or _("写不了图片 %s", asset)
            return s
        end
        seen[s] = asset
        copied = copied + 1
        if not first and Image.suffix(s) then first = asset end
        return ASSET_MARK .. asset
    end)
    return copied, first, err
end

--- @assets/ 引用换回主题目录下的绝对路径
local function remapAssets(conf, assetsDir)
    walk(conf, function(s)
        if s:sub(1, #ASSET_MARK) == ASSET_MARK then
            return assetsDir .. "/" .. s:sub(#ASSET_MARK + 1)
        end
        return s
    end)
end

--- 通用背景/花边已废弃：组件尺寸不同会变形，读取/保存时都忽略；
--- 旧包里还有一条指向 comp_all 的自引用并排，也要清掉。
local function stripGlobalDecor(conf)
    if type(conf) ~= "table" then return end
    for _i, key in ipairs({ "widget_bg", "widget_lace" }) do
        local map = conf[key]
        if type(map) == "table" then
            map.all = nil
            if next(map) == nil then conf[key] = nil end
        end
    end
    if type(conf.rows) == "table" then
        local rows = {}
        for _i, row in ipairs(conf.rows) do
            local legacy = false
            for _i, id in ipairs(type(row) == "table" and row or {}) do
                if id == "comp_all" or id == "all" then legacy = true break end
            end
            if not legacy then rows[#rows + 1] = row end
        end
        conf.rows = #rows > 0 and rows or nil
    end
end

--- 当前配置（深拷贝、剔除本机状态键）
local function snapshotConf()
    local conf = {}
    for k, v in pairs(Store.conf()) do
        if not LOCAL_KEYS[k] then conf[k] = deepcopy(v) end
    end
    stripGlobalDecor(conf)
    return conf
end

local function hasParts(data)
    return type(data.parts) == "table" and #data.parts > 0
end

--- 主题的部件原始数据（仍是 @assets/ 引用）：v2 直接读 parts（同一张表），v1 老包从 conf 现场拆
---@param data table theme.lua 的内容
---@return table[]
local function rawParts(data)
    return hasParts(data) and data.parts or Parts.splitConf(data.conf or {})
end

--- 主题的整包美化配置（仍是 @assets/ 引用）：v2 由部件拼出，v1 老包读 conf
---@param data table theme.lua 的内容
---@return table|nil
local function wholeConf(data)
    local conf = hasParts(data) and Parts.union(data.parts) or data.conf
    if type(conf) ~= "table" then return nil end
    stripGlobalDecor(conf)
    return conf
end

--- 写 theme.lua。整包 conf 从部件拼出来再写，只给旧版插件整包应用；两份永远一致
---@param path string
---@param data table 至少带 name、parts
---@return boolean
local function writeTheme(path, data)
    data.kind = THEME_KIND          -- 格式标识：导入时先认身份
    data.version = THEME_FORMAT     -- 格式版本：将来键结构升级时做迁移判断
    data.conf = wholeConf(data)
    return Fs.write(path, serialize(data))
end

--- 顺序无关的简单内容哈希（FNV 变体，取模保证不丢精度）
---@param h number
---@param s string
---@return number
local function hAdd(h, s)
    for i = 1, #s do
        h = (h * 33 + s:byte(i)) % 4294967291
    end
    return h
end

local HASH_CACHE = {}
local SAMPLE = 16384

--- 图片内容身份键："大小-md5"。缓存按（路径,大小,修改时间）失效，
--- 同一张图拷到不同目录内容不变 → 键相同，正是「应用」与「存档」能对齐的关键。
--- 键只在本进程内比较，不落盘，换算法不影响旧数据。
---@param path string
---@return string|nil
local function imgKey(path)
    local attr = lfs.attributes(path)
    if not attr or attr.mode ~= "file" then return nil end
    local ck = path .. "\1" .. tostring(attr.size) .. "\1" .. tostring(attr.modification)
    local hit = HASH_CACHE[ck]
    if hit then return hit end
    local fd = io.open(path, "rb")
    if not fd then return nil end
    -- 整文件 md5 在 Kindle 上约 1MB/s，首次应用主题会卡秒级；
    -- 取大小 + 头/中/尾三段采样，足够判断「同一张图」与「被改过」
    local append = require("ffi/sha2").md5()
    local size = attr.size
    for _i, at in ipairs({ 0, math.floor(size / 2), math.max(size - SAMPLE, 0) }) do
        fd:seek("set", at)
        append(fd:read(SAMPLE) or "")
    end
    fd:close()
    local key = tostring(size) .. "-" .. append()
    HASH_CACHE[ck] = key
    return key
end

--- 目录 assets 的内容索引：内容键 → 文件名（比较两套图是否一样用它）
---@param dir string
---@return table
local function sigOf(dir)
    local sigs = {}
    local assets = dir .. "/assets"
    for _i, f in ipairs(Fs.list(assets)) do
        local key = imgKey(assets .. "/" .. f)
        if key then sigs[key] = f end
    end
    return sigs
end

--- 目录内容身份键：按文件名排序，把每张图的内容键串起来（跨设备路径不同也能对齐）
---@param dir string
---@return string|nil
local function dirKey(dir)
    if lfs.attributes(dir, "mode") ~= "directory" then return nil end
    local paths = Pick.listImages(dir)
    local h = 5381
    for _i, p in ipairs(paths) do
        local name = p:match("[^/]+$")
        h = hAdd(h, name)
        h = hAdd(h, imgKey(p) or name)
    end
    return #paths .. "-" .. tostring(h)
end

--- 图片引用归一化：@assets/xxx 还原成 assetsDir 下的绝对路径，
--- 再换成内容身份键 "@img/<键>"；文件夹换成 "@dir/<目录内容键>"；其他原样返回
---@param s string
---@param assetsDir string
---@return string
local function imgRef(s, assetsDir)
    if s:sub(1, #ASSET_MARK) == ASSET_MARK then
        s = assetsDir .. "/" .. s:sub(#ASSET_MARK + 1)
    end
    if not Image.suffix(s) then
        if lfs.attributes(s, "mode") == "directory" then
            return "@dir/" .. (dirKey(s) or s)
        end
        return s
    end
    local key = imgKey(s)
    return key and ("@img/" .. key) or s
end

--- 第一处不一致的路径（诊断日志用；键名拼成 a.b.c 形式）
---@param a any 当前值
---@param b any 存档值
---@param path string|nil
---@return string|nil
local function firstDiff(a, b, path)
    path = path or ""
    if a == b then return nil end
    local ta, tb = type(a), type(b)
    if ta ~= tb then return path .. " (type " .. ta .. " vs " .. tb .. ")" end
    if ta ~= "table" then
        if ta == "number" and math.abs(a - b) < 1e-9 then return nil end
        return string.format("%s (%s vs %s)", path, tostring(a), tostring(b))
    end
    for k, v in pairs(a) do
        local d = firstDiff(v, b[k], path .. "." .. tostring(k))
        if d then return d end
    end
    for k in pairs(b) do
        if a[k] == nil then return path .. "." .. tostring(k) .. " (only in theme)" end
    end
    return nil
end

--- 应用中的主题是否被改过（当前配置与存档有出入）
--- 图片一侧不比文件名、不比路径，统一换成「内容身份键」再比：
--- assets 里允许存在同内容多副本（保存主题时同一张图从不同路径收编很常见），
--- 按文件名归一化会随机撞到哪份副本上，导致刚应用完就误报「有修改」。
---@param name string
---@return boolean
function Theme.dirty(name)
    local data, dir = loadThemeData(name)
    if not data then return false end
    local assetsDir = dir .. "/assets"
    local parts = Theme.parts(name)

    -- 启用了部件：只比较当前启用的部件，混搭不该被当成「整包被改过」
    -- 整包应用会清空 theme_parts，此时没有启用项，退回整包比较才能发现用户改了配置
    local active = Store.conf().theme_parts or {}
    local mixed = type(data.parts) == "table" and #data.parts > 0 and next(active) ~= nil
    local function inPlay(p) return not mixed or active[p.slot] == p.id end

    -- 壁纸/锁屏在月读原生设置里，交给各自模块比
    for _i, p in ipairs(parts) do
        local native = Parts.native(p.type)
        if native and inPlay(p) and not native.matches(p.conf) then
            note("moonbeautify theme dirty", Theme.sanitize(name), p.slot)
            return true
        end
    end

    local expected, cur
    if mixed then
        local live = snapshotConf()
        expected, cur = {}, {}
        for _i, p in ipairs(parts) do
            if not Parts.native(p.type) and inPlay(p) then
                Parts.merge(expected, p.conf, p.slot)
                Parts.merge(cur, Parts.extract(live, p.slot), p.slot)
            end
        end
    else
        expected = wholeConf(data)
        if not expected then return false end
        cur = snapshotConf()
    end

    -- 刚应用的主题引用同一批文件，不必为确认「未修改」读取并哈希全部图片。
    remapAssets(expected, assetsDir)
    if Parts.equal(cur, expected) then return false end

    -- 路径不同仍可能是同一张图（另存/外搬），这时再比较内容键。
    walk(expected, function(s) return imgRef(s, assetsDir) end)
    -- 当前配置侧：本来就是绝对路径，直接换内容键
    walk(cur, function(s) return imgRef(s, assetsDir) end)

    local same = Parts.equal(cur, expected)
    if not same then
        -- 还报差异就留一条日志，直接指出是哪个键（排查用，不影响功能）
        note("moonbeautify theme dirty", Theme.sanitize(name), firstDiff(cur, expected) or "?")
    end
    return not same
end

--- 应用 target 会不会冲掉没存进任何主题的外观
--- 美化配置：应用中的主题改过；或没有应用中的主题、却配过外观项
--- 壁纸/锁屏：只有 target 带了才会被覆盖；当前值和 target 不同、又不是应用中主题存下的那份，就会丢
---@param target string
---@return boolean
function Theme.unsaved(target)
    local active = Store.conf().active_theme
    if active then
        if Theme.dirty(active) then return true end
    elseif next(snapshotConf()) ~= nil then
        return true
    end
    local saved = {}
    for _i, p in ipairs(active and Theme.parts(active) or {}) do
        local native = Parts.native(p.type)
        if native and native.matches(p.conf) then saved[p.type] = true end
    end
    for _i, p in ipairs(Theme.parts(target)) do
        local native = Parts.native(p.type)
        if native and not saved[p.type] and not native.matches(p.conf) then return true end
    end
    return false
end


--- 把当前配置里指向 fromDir 的图片引用转给内容完全相同的另一套主题
--- （两套主题一模一样时删其一：引用无缝挪到另一套，不用先手动切换）
---@param fromDir string
---@return boolean 是否转移成功
local function redirectRefs(fromDir)
    local prefix = fromDir .. "/"
    local myName = fromDir:match("([^/]+)$")
    local conf = Store.conf()
    -- 收集本主题被引用的图片（按内容比对，与文件名无关）
    local refs = {}
    walk(conf, function(s)
        if type(s) == "string" and s:sub(1, #prefix) == prefix
            and lfs.attributes(s, "mode") == "file" then
            refs[s] = true
        end
        return s
    end)
    if not next(refs) then return false end
    for _i, other in ipairs(Theme.list()) do
        if Theme.sanitize(other) ~= myName then
            local odir = Theme.dir(other)
            if odir then
                local osigs = sigOf(odir)
                if next(osigs) then
                    -- 每张被引用的图都能在另一套的 assets 里找到同内容文件才转
                    local repl, okAll = {}, true
                    for p in pairs(refs) do
                        local key = imgKey(p)
                        local f = key and osigs[key] or nil
                        if f then
                            repl[p] = odir .. "/assets/" .. f
                        else
                            okAll = false
                            break
                        end
                    end
                    if okAll then
                        walk(conf, function(s)
                            return repl[s] or s
                        end)
                        if conf.active_theme == myName then
                            conf.active_theme = Theme.sanitize(other)
                        end
                        Store.save()
                        return true
                    end
                end
            end
        end
    end
    return false
end

--- 月读长按页签换的图标存在 desktop.tab_icons；本插件底栏图标没配的格子用它补上，
--- 订阅、拓展这类扩展页签多半是在那里换的
---@param conf table 快照（原地改）
local function foldNativeTabIcons(conf)
    local ok, native = pcall(function() return require("utils.settings").get("desktop").tab_icons end)
    if not ok or type(native) ~= "table" then return end
    for id, path in pairs(native) do
        local map = type(conf.tab_icons) == "table" and conf.tab_icons or {}
        if map[id] == nil and type(path) == "string" and lfs.attributes(path, "mode") == "file" then
            map[id] = path
            conf.tab_icons = map
        end
    end
end

--- 候选翻页没单独选图时，功能键皮旁边的 ime_nav.png 就是正在用的那张。
--- 写进这份快照再收编，打包才带得走。已经选了别的图就不覆盖。
local function adoptNav(conf)
    local bg = type(conf) == "table" and conf.ime_bg or nil
    if type(bg) ~= "table" then return end
    local regions = bg.regions
    local nav = type(regions) == "table" and regions.nav or nil
    if type(nav) == "table" and type(nav.src) == "string" and nav.src ~= "" then return end
    local func_skin = type(regions) == "table" and regions.func or nil
    local src = type(func_skin) == "table" and func_skin.src or nil
    if type(src) ~= "string" then return end
    local alt = src:gsub("ime_func%.png$", "ime_nav.png")
    if alt == src or lfs.attributes(alt, "mode") ~= "file" then return end
    if type(bg.regions) ~= "table" then bg.regions = {} end
    local focus
    if type(func_skin.focus) == "table" then
        focus = { x = func_skin.focus.x, y = func_skin.focus.y, w = func_skin.focus.w, h = func_skin.focus.h }
    end
    bg.regions.nav = { src = alt, focus = focus }
end

--- 新目录和新 theme.lua 都就位之后才丢旧 assets。任一步失败把旧目录改回去。
---@return boolean
local function replacePublished(dir, newAssets, newTheme)
    local assets = dir .. "/assets"
    local themePath = dir .. "/theme.lua"
    local oldAssets = dir .. "/.assets-old"
    Fs.removeTree(oldAssets)
    local had = lfs.attributes(assets, "mode") ~= nil
    if had and not os.rename(assets, oldAssets) then
        Fs.removeTree(newAssets)
        os.remove(newTheme)
        return false
    end
    if not os.rename(newAssets, assets) then
        if had then os.rename(oldAssets, assets) end
        Fs.removeTree(newAssets)
        os.remove(newTheme)
        return false
    end
    if not os.rename(newTheme, themePath) then
        if had then
            os.rename(assets, newAssets)
            os.rename(oldAssets, assets)
        end
        Fs.removeTree(had and newAssets or assets)
        os.remove(newTheme)
        return false
    end
    if had then Fs.removeTree(oldAssets) end
    return true
end

--- 把当前配置存成主题（同名覆盖）。只生成快照，不改变应用中的主题。
---@param name string
---@param meta { author?: string, pack_version?: string, font?: boolean, font_remote?: table }|nil
---  作者 / 用户版本号（与格式 version 分开）/ 是否连界面字体一起存 / 字体市场里的同款（有就只记 uid）
---@return boolean ok, string|nil err
function Theme.save(name, meta)
    local safe = Theme.sanitize(name)
    if not safe then return false, _("名字不能为空") end
    meta = type(meta) == "table" and meta or {}
    local author = type(meta.author) == "string" and meta.author:match("^%s*(.-)%s*$") or ""
    local pack_version = type(meta.pack_version) == "string" and meta.pack_version:match("^%s*(.-)%s*$") or ""
    if author == "" then return false, _("作者不能为空") end
    if pack_version == "" then return false, _("版本号不能为空") end
    local dir = Theme.root() .. "/" .. safe
    if not Paths.ensureDir(dir) then
        return false, _("建不了主题目录")
    end
    -- 配置里的图片可能正指向本主题旧的 assets，所以先收编到临时目录，全部成功后再替换
    local newAssets = dir .. "/.assets-new"
    local newTheme = dir .. "/.theme-new.lua"
    Fs.removeTree(newAssets)
    if not lfs.mkdir(newAssets) then return false, _("建不了 assets 目录") end
    local conf = snapshotConf()
    foldNativeTabIcons(conf)
    adoptNav(conf)
    local copied, first, cerr = collectAssets(conf, newAssets)
    -- 存档里保留 @assets/ 相对引用：应用/读取部件时才换成当前主题目录的绝对路径，
    -- 这样导出的 zip 在别的设备上也不会断图。
    local parts = Parts.splitConf(conf)
    -- 月读原生设置各捕获成一个部件；没内容的（壁纸没选图、锁屏不是合成模式）不收，字体看用户选没选
    for _i, ptype in ipairs(Parts.NATIVE_TYPES) do
        local native = Parts.native(ptype)
        local nconf = native.capture(ptype == "font" and meta.font_remote or nil)
        if native.shareable(nconf) and (ptype ~= "font" or meta.font) then
            local n, nfirst, nerr = collectAssets(nconf, newAssets)
            copied = copied + n
            cerr = cerr or nerr
            first = first or nfirst
            parts[#parts + 1] = { slot = ptype, type = ptype, label = Parts.TYPE_LABEL[ptype], conf = nconf }
        end
    end
    if cerr then
        Fs.removeTree(newAssets)
        return false, cerr
    end
    local wok = writeTheme(newTheme, {
        name = safe,
        author = author,
        pack_version = pack_version,
        parts = Parts.decorate(parts, safe),
        cover = first and (ASSET_MARK .. first) or nil,   -- 列表缩略图
    })
    if not wok then
        Fs.removeTree(newAssets)
        return false, _("写不了 %s", newTheme)
    end
    if not replacePublished(dir, newAssets, newTheme) then
        return false, _("替换主题文件失败")
    end
    -- 记住作者和主题名，下次保存预填
    local sc = Store.conf()
    sc.theme_author = author
    sc.theme_last_name = safe
    Store.save()
    note("moonbeautify theme saved", safe, copied .. " assets")
    return true, dir
end

--- 主题列表/卡片用的元信息（名字、作者、版本、封面、涵盖的部件类型）。
---@param name string
---@return { name: string, author: string, pack_version: string, cover: string|nil, groups: string[] }|nil
function Theme.meta(name)
    local data, dir = loadThemeData(name)
    if not data or not dir then return nil end
    local groups, seen = {}, {}
    for _i, part in ipairs(rawParts(data)) do
        local key = Parts.groupOf(part)
        if part.slot ~= "comp_all" and key and not seen[key] then
            seen[key] = true
            groups[#groups + 1] = key
        end
    end
    table.sort(groups)
    return {
        name = type(data.name) == "string" and data.name ~= "" and data.name or name,
        author = type(data.author) == "string" and data.author or "",
        pack_version = type(data.pack_version) == "string" and data.pack_version or "",
        cover = coverPath(data, dir),
        groups = groups,
    }
end

--- 主题整包配置（图片已 remap 成绝对路径），给实时预览用。
---@param name string
---@return table|nil conf
function Theme.previewConf(name)
    local data, dir = loadThemeData(name)
    if not data or not dir then return nil end
    local whole = wholeConf(data)
    if not whole then return nil end
    for k in pairs(LOCAL_KEYS) do whole[k] = nil end
    remapAssets(whole, dir .. "/assets")
    return whole
end

--- 应用主题（合并进当前配置）
---@param name string
---@param force boolean|nil 为真时锁屏即使配置和图片都没变也重新合成
---@return boolean ok, string|nil err
function Theme.apply(name, force)
    local dir = Theme.dir(name)
    if not dir or lfs.attributes(dir .. "/theme.lua", "mode") ~= "file" then
        return false, _("主题不存在")
    end
    local data, err = loadData(dir .. "/theme.lua")
    if not data then return false, _("theme.lua 损坏：%s", tostring(err)) end
    local whole = wholeConf(data)
    if not whole then return false, _("主题文件内容不对") end
    for k in pairs(LOCAL_KEYS) do whole[k] = nil end
    remapAssets(whole, dir .. "/assets")
    local safe = Theme.sanitize(name)
    -- 原生部件：整包应用时一起复刻保存时的壁纸/锁屏设置
    for _i, part in ipairs(type(data.parts) == "table" and data.parts or {}) do
        local native = Parts.native(part.type)
        if native and type(part.conf) == "table" then
            local c = deepcopy(part.conf)
            remapAssets(c, dir .. "/assets")
            native.apply(c, force == true)
        end
    end
    local conf = Store.conf()
    -- 并排组合是用户布局。主题不带它，整包替换时也不能清掉。
    local kept_rows = type(conf.rows) == "table" and Parts.copy(conf.rows) or nil
    -- 彻底替换：存档里没有的外观键一律清掉，保证应用后与主题原样一致
    for k in pairs(conf) do
        if not LOCAL_KEYS[k] then conf[k] = nil end
    end
    for k, v in pairs(whole) do conf[k] = v end
    conf.rows = kept_rows
    -- 整包应用后，旧的部件启用记录不再有效（避免部件库和当前配置对不上）
    conf.theme_parts = nil
    conf.part_backups = nil
    conf.active_theme = safe
    conf.theme_last_name = safe
    conf.theme_stamp = Theme.stamp(safe)
    Store.save()
    note("moonbeautify theme applied", safe)
    return true
end

--- 随插件带的「月读默认」主题：内容是月读初始配置，应用它就是恢复默认
Theme.DEFAULT = "月读默认"

--- 把插件自带的默认主题装进主题目录（内容不同才覆盖），应用并返回结果。
---@return boolean ok, string|nil err
function Theme.applyDefault()
    local src = debug.getinfo(1, "S").source:match("^@(.+)/moonbeautify/themes/[^/]+$")
    local data = src and Fs.read(src .. "/default_theme/theme.lua")
    local dir = Theme.dir(Theme.DEFAULT)
    if not data or not dir then return false, _("找不到默认主题") end
    local path = dir .. "/theme.lua"
    if Fs.read(path) ~= data then
        if not Paths.ensureDir(dir) or not Fs.write(path, data) then
            return false, _("写不了 %s", path)
        end
    end
    return Theme.apply(Theme.DEFAULT)
end

--- 主题文件指纹：theme.lua 与 assets 里每个文件的修改时间和大小
---@param name string
---@return string|nil
function Theme.stamp(name)
    local dir = Theme.dir(name)
    if not dir then return nil end
    local function one(path)
        local a = lfs.attributes(path)
        return a and (a.modification .. ":" .. a.size) or "-"
    end
    local out = { one(dir .. "/theme.lua") }
    for _i, f in ipairs(Fs.list(dir .. "/assets")) do
        out[#out + 1] = f .. "=" .. one(dir .. "/assets/" .. f)
    end
    return table.concat(out, "|")
end

local last_check = 0

--- 热重载（需开启调试模式）：应用中主题的文件有改动就自动重新应用。返回是否重新应用了
---@param force boolean|nil 忽略节流和指纹比较
---@return boolean reloaded
function Theme.syncActive(force, unthrottled)
    local conf = Store.conf()
    local active = conf.active_theme
    if not active or not (force or conf.debug_mode) then return false end
    local now = os.time()
    if not force and not unthrottled and now - last_check < 1 then return false end
    last_check = now
    local stamp = Theme.stamp(active)
    if not stamp or (not force and stamp == conf.theme_stamp) then return false end
    HASH_CACHE = {}
    return Theme.apply(active, force == true) == true
end

local watching = false

--- 调试模式下每 2 秒查一次主题文件，不依赖停在哪个页面；变了就重新应用并整屏重画
function Theme.watch()
    if watching then return end
    watching = true
    local UIManager = require("ui/uimanager")
    local function tick()
        if not Store.conf().debug_mode then watching = false return end
        local ok, reloaded = pcall(Theme.syncActive, false, true)
        if ok and reloaded then
            pcall(function() require("moonbeautify.render.bg").clear() end)
            pcall(function() require("moonbeautify.render.deco").clear() end)
            pcall(function() require("features.wallpaper").invalidate() end)
            UIManager:setDirty("all", "ui")
        end
        UIManager:scheduleIn(2, tick)
    end
    UIManager:scheduleIn(2, tick)
end

--- 一套主题的部件列表（v2 直接读 parts；v1 从 conf 现场拆分）
---@param name string
---@return table[] parts 每项 { id, theme, slot, type, label, name, conf }
function Theme.parts(name)
    local data, dir = loadThemeData(name)
    if not data then return {} end
    local out = {}
    for _i, p in ipairs(rawParts(data)) do
        local q = deepcopy(p)
        q.conf = type(q.conf) == "table" and q.conf or {}
        stripGlobalDecor(q.conf)
        remapAssets(q.conf, dir .. "/assets")
        -- 旧的“全部组件通用”部件不再作为用户可见部件显示
        if q.slot ~= "comp_all" then
            -- 导入时主题可能改名，部件的 theme/id 必须以当前目录名为准
            q.theme = Theme.sanitize(name) or name
            q.slot = q.slot or "misc"
            q.id = Parts.partId(q.theme, q.slot)
            out[#out + 1] = q
        end
    end
    return Parts.decorate(out, Theme.sanitize(name) or name)
end

--- 把某个部件的配置改写回主题存档（图片外搬后让主题本身也指向新路径）
---@param name string
---@param slot string
---@param partConf table
---@return boolean ok, string|nil err
function Theme.updatePartConf(name, slot, partConf)
    local data, dir = loadThemeData(name)
    if not data or not dir then return false, _("主题不存在") end
    if type(partConf) ~= "table" then return false, _("配置不对") end
    local safe = Theme.sanitize(name) or name
    local raw = rawParts(data)
    local found
    for _i, p in ipairs(raw) do
        if p.slot == slot then found = p break end
    end
    if not found then return false, _("部件不存在") end
    found.conf = deepcopy(partConf)
    data.name = safe
    data.parts = raw
    if not writeTheme(dir .. "/theme.lua", data) then return false, _("写不了 %s", dir .. "/theme.lua") end
    note("moonbeautify theme part retargeted", safe .. "/" .. slot)
    return true
end

--- 所有主题的所有部件（部件库数据源）
function Theme.allParts()
    local out = {}
    for _i, name in ipairs(Theme.list()) do
        for _i, p in ipairs(Theme.parts(name)) do out[#out + 1] = p end
    end
    return out
end

--- 启用/停用单个部件。启用时记录当前值作为备份，停用时可还原。
---@param name string 主题名
---@param slot string 部件槽位
---@param enable boolean true 启用，false 停用
---@return boolean ok, string|nil err
function Theme.applyPart(name, slot, enable)
    local part
    for _i, p in ipairs(Theme.parts(name)) do
        if p.slot == slot then part = p break end
    end
    if not part then return false, _("部件不存在") end
    if part.type == "home" then return false, _("首页布局不随主题走") end
    local conf = Store.conf()
    conf.part_backups = type(conf.part_backups) == "table" and conf.part_backups or {}
    conf.theme_parts = type(conf.theme_parts) == "table" and conf.theme_parts or {}

    if enable then
        if not conf.part_backups[slot] then
            local native = Parts.native(part.type)
            if native then
                conf.part_backups[slot] = native.capture()
            else
                local base = part.type == "component" and Parts.withoutRows(conf, part.conf) or conf
                conf.part_backups[slot] = Parts.extract(base, slot)
            end
        end
        Parts.put(conf, part.type, slot, part.conf)
        conf.theme_parts[slot] = part.id
    else
        -- 没有备份就清掉这个部件负责的配置
        Parts.put(conf, part.type, slot, conf.part_backups[slot] or {})
        conf.part_backups[slot] = nil
        conf.theme_parts[slot] = nil
    end
    Store.save()
    note("moonbeautify theme part toggled", part.id, enable and "on" or "off")
    return true
end

--- 删除主题里的单个部件（v1 主题会先转为 v2 再删）
---@param name string
---@param slot string
---@return boolean ok, string|nil err
function Theme.deletePart(name, slot)
    local data, dir = loadThemeData(name)
    if not data or not dir then return false, _("主题不存在") end
    local safe = Theme.sanitize(name) or name
    local raw = rawParts(data)
    local removed
    for i, p in ipairs(raw) do
        if p.slot == slot then removed = p table.remove(raw, i) break end
    end
    if not removed then return false, _("部件不存在") end

    -- 删组件部件时，把其它部件里引用了它的并排组合一起清掉；
    -- 清完变空的组件部件（比如只剩一条组合）也一并移除。
    if removed.type == "component" then
        local kept = {}
        for _i, p in ipairs(raw) do
            if type(p.conf) == "table" then
                Parts.stripComponent(p.conf, slot)
                if p.type == "component" and next(p.conf) == nil then
                    -- 丢掉空部件
                else
                    kept[#kept + 1] = p
                end
            else
                kept[#kept + 1] = p
            end
        end
        raw = kept
    end

    Parts.decorate(raw, safe)

    -- 整包应用后 theme_parts 会被清空；这里同时按配置内容判断这个部件是否正在生效
    local live = Store.conf()
    local pid = Parts.partId(safe, slot)
    local remapped = deepcopy(removed.conf or {})
    remapAssets(remapped, dir .. "/assets")
    local native = Parts.native(removed.type)
    local inUse = type(live.theme_parts) == "table" and live.theme_parts[slot] == pid
    if not inUse then
        if native then inUse = native.matches(remapped) else inUse = Parts.matches(live, remapped, slot) end
    end
    -- 先落盘。写失败时当前配置和图片都保持原样。
    data.name = safe
    data.parts = raw
    if not writeTheme(dir .. "/theme.lua", data) then
        return false, _("写不了 %s", dir .. "/theme.lua")
    end
    if inUse then
        local backup = type(live.part_backups) == "table" and live.part_backups[slot] or nil
        if backup and removed.type == "component" then
            backup = Parts.stripComponent(Parts.withoutRows(backup, removed.conf), slot)
        end
        -- 没有备份就清掉这个部件负责的配置
        Parts.put(live, removed.type, slot, backup or {})
        if type(live.part_backups) == "table" then live.part_backups[slot] = nil end
        if type(live.theme_parts) == "table" then live.theme_parts[slot] = nil end
        Store.save()
    end

    -- 回收不再被任何部件/封面引用的图片；当前设置里仍在用的绝对路径也要保住
    local assetsDir = dir .. "/assets"
    local prefix = assetsDir .. "/"
    local keep = {}   -- assets 下的相对路径；目录代表整个目录都留
    local function mark(s)
        local rel = s:match("^@assets/(.+)$") or (s:sub(1, #prefix) == prefix and s:sub(#prefix + 1)) or nil
        if rel then keep[rel] = true end
        return s   -- walk 会把返回值写回，必须原样返回
    end
    if data.cover then mark(data.cover) end
    walk(raw, mark)
    walk(live, mark)
    local function prune(d, rel)
        for _i, f in ipairs(Fs.list(d)) do
            local p, r = d .. "/" .. f, rel .. f
            if keep[r] then
                -- 被引用，整个留下
            elseif lfs.attributes(p, "mode") == "directory" then
                prune(p, r .. "/")
                if #Fs.list(p) == 0 then lfs.rmdir(p) end
            else
                os.remove(p)
            end
        end
    end
    prune(assetsDir, "")

    note("moonbeautify theme part deleted", pid)
    return true
end

--- 删除主题
---@param name string
---@return boolean ok, string|nil err
function Theme.delete(name)
    local dir = Theme.dir(name)
    if not dir then return false, _("名字不合法") end
    if lfs.attributes(dir, "mode") ~= "directory" then return false, _("主题不存在") end
    -- 当前配置若还引用着该主题「真实存在」的图片，删掉会产生悬空路径：优先转给内容相同的
    -- 另一套主题，转移不成才拒绝。路径还在但图片已经没了（空主题/图被清过）不算占用，
    -- 顺手把这些失效路径清掉，否则最后一个主题会因假引用永远删不掉。
    local prefix = dir .. "/"
    local live = Store.conf()
    local used, dangling = false, {}
    walk(live, function(s)
        if type(s) == "string" and s:sub(1, #prefix) == prefix then
            if lfs.attributes(s, "mode") == "file" then used = true else dangling[s] = true end
        end
        return s
    end)
    if used and not redirectRefs(dir) then
        return false, "beautify_in_use"
    end
    if next(dangling) then
        walk(live, function(s)
            if dangling[s] then return nil end   -- 不能直接 and nil or s：nil or s 会退回原值
            return s
        end)
    end
    -- 月读原生的界面壁纸 / 锁屏壁纸也可能引用主题图片（把主题里的图设成了壁纸），说明来源
    local MoonSettings = require("utils.settings")
    local nativeHits, nativeDangling = {}, {}
    do
        for _i, spec in ipairs({ { "features.wallpaper", _("界面壁纸") }, { "features.lockscreen", _("锁屏壁纸") } }) do
            local ok, conf = pcall(function() return MoonSettings.get(spec[1]) end)
            if ok and type(conf) == "table" then
                for key, v in pairs(conf) do
                    if type(v) == "string" and v:sub(1, #prefix) == prefix then
                        if lfs.attributes(v, "mode") == "file" then
                            nativeHits[#nativeHits + 1] = spec[2]
                        else
                            nativeDangling[#nativeDangling + 1] = { conf, key, spec[1] }
                        end
                        break
                    end
                end
            end
        end
    end
    if #nativeHits > 0 then
        local tip = _("%s正在使用本主题下的图片", table.concat(nativeHits, _("、")))
        if nativeHits[1] == _("界面壁纸") then
            tip = tip .. _("；可先在壁纸部件菜单里「复制到其他文件夹」")
        end
        return false, tip
    end
    for _i, hit in ipairs(nativeDangling) do
        hit[1][hit[2]] = nil
        pcall(function() MoonSettings.save(hit[3], hit[1]) end)
    end
    if not Fs.removeTree(dir) then return false, _("删不掉主题目录") end
    -- 悬空标记一并清掉：active_theme、该主题的部件启用记录与备份
    local safe = Theme.sanitize(name)
    local changed = next(dangling) ~= nil or #nativeDangling > 0
    if live.active_theme == safe then live.active_theme = nil changed = true end
    local stale = {}
    if type(live.theme_parts) == "table" then
        for slot, id in pairs(live.theme_parts) do
            if Parts.parsePartId(id) == safe then
                stale[slot] = true
                live.theme_parts[slot] = nil
                changed = true
            end
        end
        if next(live.theme_parts) == nil then live.theme_parts = nil end
    end
    if type(live.part_backups) == "table" then
        for slot in pairs(stale) do
            live.part_backups[slot] = nil
            changed = true
        end
        if next(live.part_backups) == nil then live.part_backups = nil end
    end
    if changed then Store.save() end
    note("moonbeautify theme deleted", Theme.sanitize(name))
    return true
end

--- 导出主题成 zip（写到 destDir/<主题名>.zip）
---@param name string
---@param destDir string
---@return boolean ok, string|nil path_or_err
function Theme.export(name, destDir)
    local dir = Theme.dir(name)
    if not dir or lfs.attributes(dir .. "/theme.lua", "mode") ~= "file" then
        return false, _("主题不存在")
    end
    local path = destDir .. "/" .. Theme.sanitize(name) .. ".zip"
    local writer = require("ffi/archiver").Writer:new()
    if not writer:open(path, "zip") then return false, writer.err or _("写入 zip 失败") end
    writer:setZipCompression("store")
    -- addPath 正常读完时返回假（内部状态是 EOF），只有 err 非空才是真失败
    local ok = writer:addPath("theme.lua", dir .. "/theme.lua", false) or not writer.err
    local assetsDir = dir .. "/assets"
    if ok and lfs.attributes(assetsDir, "mode") == "directory" then
        ok = writer:addPath("assets", assetsDir, true) or not writer.err
    end
    local err = writer.err
    writer:close()
    if not ok then
        os.remove(path)
        note("moonbeautify theme export failed", path, err)
        return false, err or _("写入 zip 失败")
    end
    note("moonbeautify theme exported", path)
    return true, path
end

local function importStaging(zipPath)
    if type(zipPath) ~= "string" or zipPath == ""
        or lfs.attributes(zipPath, "mode") ~= "file" then
        return false, _("zip 文件不存在")
    end
    local root = Theme.root()
    if not Paths.ensureDir(root) then
        return false, _("建不了主题目录")
    end
    for _i = 1, 8 do
        local staging = root .. "/.import-" .. os.time() .. "-" .. math.random(1000000000)
        if lfs.mkdir(staging) then return staging end
    end
    return nil, _("建不了暂存目录")
end

local function extractImport(zipPath, staging)
    -- 崩溃遗留目录的清理不放在列表主线程；一天内的目录可能属于其他在飞导入。
    for name in lfs.dir(Theme.root()) do
        if name:sub(1, 8) == ".import-" then
            local path = Theme.root() .. "/" .. name
            local attr = lfs.attributes(path)
            if path ~= staging and attr and os.time() - attr.modification > 86400 then
                Fs.removeTree(path)
            end
        end
    end
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(zipPath) then
        Fs.removeTree(staging)
        return false, reader.err or _("打不开 zip")
    end
    for entry in reader:iterate() do
        -- 只解普通文件和目录的相对路径：.. 和绝对路径防穿越；符号链接条目会让后面的文件
        -- 顺着链接写到主题目录外（KOReader 的解压没开 SECURE_SYMLINKS），一律跳过
        if (entry.mode == "file" or entry.mode == "directory")
            and entry.path and not entry.path:match("%.%.") and entry.path:sub(1, 1) ~= "/" then
            reader:extractToPath(entry.path, staging .. "/" .. entry.path)
        end
    end
    local rerr = reader.err
    reader:close()
    if rerr then
        Fs.removeTree(staging)
        return false, _("解压失败：%s", tostring(rerr))
    end
    -- theme.lua 在包根或一级子目录
    local base
    if lfs.attributes(staging .. "/theme.lua", "mode") == "file" then
        base = staging
    else
        for n in lfs.dir(staging) do
            if n ~= "." and n ~= ".."
                and lfs.attributes(staging .. "/" .. n .. "/theme.lua", "mode") == "file" then
                base = staging .. "/" .. n
            end
        end
    end
    if not base then
        Fs.removeTree(staging)
        return false, _("zip 里没有 theme.lua")
    end
    local data = loadData(base .. "/theme.lua")
    -- 身份校验：声明了 kind 但不是月读美化主题的包，明确拒绝（旧包没写 kind，照收，向后兼容）
    if data and data.kind ~= nil and data.kind ~= THEME_KIND then
        Fs.removeTree(staging)
        return false, _("这不是月读美化的主题包")
    end
    local zipName = zipPath:match("([^/\\]+)$")
    local fromFile = zipName and zipName:match("^(.*)%.[%w]+$") or zipName
    local name = Theme.sanitize(data and data.name or fromFile) or "theme"
    return { base = base, staging = staging, name = name }
end

local function publishImport(prepared, cleanup)
    local base, staging, name = prepared.base, prepared.staging, prepared.name
    local root = Theme.root()
    -- 同名主题照旧覆盖，但正在应用中的不能盖：当前配置指着它的图片，换掉就断图。另起一个名字
    local active = Store.conf().active_theme
    if name == active then
        local base_name, i = name, 2
        repeat
            name = base_name .. "_" .. i
            i = i + 1
        until lfs.attributes(root .. "/" .. name, "mode") == nil
    end
    local dest = root .. "/" .. name
    -- 先把旧主题挪开，新主题就位后再删；失败时还原，避免覆盖导入丢掉旧主题
    local backup = staging .. "-old"
    local hadOld = lfs.attributes(dest, "mode") ~= nil
    if hadOld and not os.rename(dest, backup) then
        cleanup(staging)
        return false, _("挪不开旧主题")
    end
    if not os.rename(base, dest) then
        if hadOld then os.rename(backup, dest) end
        cleanup(staging)
        return false, _("挪不进主题目录")
    end
    if hadOld then cleanup(backup) end
    if base ~= staging then cleanup(staging) end
    note("moonbeautify theme imported", name)
    return true, name
end

--- 导入 zip 成主题；网页等同步调用方保留原接口。
function Theme.importZip(zipPath)
    local staging, err = importStaging(zipPath)
    if not staging then return false, err end
    local prepared, extract_err = extractImport(zipPath, staging)
    if not prepared then return false, extract_err end
    return publishImport(prepared, Fs.removeTree)
end

--- 解包走子进程；发布时在主进程重新检查当前主题，不能用 fork 时的旧配置覆盖它。
function Theme.importZipAsync(zipPath, cb)
    local staging, err = importStaging(zipPath)
    if not staging then cb(false, err) return { cancel = function() end } end
    local Job = require("workers.job")
    local function cleanup(path)
        Job.run(function() return Fs.removeTree(path) == true end,
            { name = "moonbeautify.theme.cleanup", kind = "light" })
    end
    return Job.run(function()
        local prepared, extract_err = extractImport(zipPath, staging)
        return { prepared = prepared or nil, err = extract_err }
    end, {
        name = "moonbeautify.theme.import",
        kind = "light",
        on_done = function(result)
            if not result.prepared then return cb(false, result.err) end
            cb(publishImport(result.prepared, cleanup))
        end,
        on_failed = function(failure)
            cleanup(staging)
            cb(false, tostring(failure))
        end,
        on_cancelled = function() cleanup(staging) end,
    })
end

return Theme
