--[[--
在线主题目录（moon-store.ankio.net），交互对齐月读在线字体。

- `list(cb, opts)`：分页拉取已上架主题，经 http.Cache 保留 6 小时。
  非强制刷新用 stale-while-revalidate：过期旧缓存先显示，后台再拉。
- `download(item, on_progress, cb)`：按 uid 从本站下载 zip，再交给 Theme.importZip。
  不使用接口里的 download_url，避免跟着任意地址走。

@module moonbeautify.themes.online
--]]

local _ = require("moonbeautify.l10n")

local Online = {}

Online.BASE = "https://moon-store.ankio.net"
Online.LIST_URL = Online.BASE .. "/api/v1/store/themes"
Online.LIST_TTL = 6 * 3600
Online.PAGE_SIZE = 100
Online.MAX_PAGES = 20

--- 与 moon-store ThemeCategoryCatalog 对齐。text 在加载时翻译，语言切换会重启。
Online.CATEGORIES = {
    { id = "all", text = _("全部"), icon = "apps" },
    { id = "full", text = _("整套"), icon = "palette" },
    { id = "wallpaper", text = _("壁纸"), icon = "wallpaper" },
    { id = "lockscreen", text = _("锁屏"), icon = "lock" },
    { id = "ime", text = _("输入法"), icon = "keyboard" },
    { id = "widget", text = _("组件"), icon = "dashboard" },
    { id = "other", text = _("其他"), icon = "more_horiz" },
}

local KNOWN = {}
for _i, cat in ipairs(Online.CATEGORIES) do
    if cat.id ~= "all" then KNOWN[cat.id] = true end
end

---@param value string|nil
---@return string|nil
local function absUrl(value)
    if type(value) ~= "string" or value == "" then return nil end
    if value:match("^https?://") then return value end
    if value:sub(1, 1) == "/" then return Online.BASE .. value end
    return nil
end

---@param uid any
---@return boolean
function Online.validUid(uid)
    return type(uid) == "string" and uid:match("^t_%x+$") ~= nil
end

--- 商店一页收成主题项。解析失败返回 nil。
---@param raw any JSON 文本或已解码的表
---@return table[]|nil items
---@return integer|nil total
function Online.parsePage(raw)
    local value = raw
    if type(value) == "string" then
        local ok, data = pcall(require("utils.json").decode, value)
        if not ok then return nil end
        value = data
    end
    if type(value) ~= "table" or type(value.data) ~= "table" then return nil end
    local out = {}
    for _i, it in ipairs(value.data) do
        if type(it) == "table" and Online.validUid(it.uid) then
            local name = type(it.name) == "string" and it.name or ""
            if name == "" then name = type(it.filename) == "string" and it.filename or "" end
            if name ~= "" then
                local cat = type(it.category) == "string" and KNOWN[it.category] and it.category or "other"
                out[#out + 1] = {
                    uid = it.uid,
                    name = name,
                    author = type(it.author) == "string" and it.author or "",
                    pack_version = type(it.pack_version) == "string" and it.pack_version or "",
                    category = cat,
                    size = tonumber(it.size_bytes),
                    size_label = type(it.size_label) == "string" and it.size_label ~= "" and it.size_label or nil,
                    preview = absUrl(it.preview_url),
                }
            end
        end
    end
    return out, tonumber(value.count)
end

--- 缓存里应是 parsePage 合并后的数组。
---@param value any
---@return table[]|nil
local function cachedItems(value)
    if type(value) ~= "table" then return nil end
    if value[1] == nil then
        return next(value) == nil and value or nil
    end
    local first = value[1]
    if type(first) == "table" and Online.validUid(first.uid) and type(first.name) == "string" then
        return value
    end
    return nil
end

---@param items table[]
---@return table<string, table[]>
function Online.byCategory(items)
    local groups = {}
    for _i, cat in ipairs(Online.CATEGORIES) do groups[cat.id] = {} end
    for _i, it in ipairs(items or {}) do
        groups.all[#groups.all + 1] = it
        local cat = KNOWN[it.category] and it.category or "other"
        groups[cat][#groups[cat] + 1] = it
    end
    return groups
end

--- 本机已有同名主题时返回目录名。商店名和 theme.lua 的 name 用同一套 sanitize。
---@param item table|nil
---@return string|nil
function Online.installedName(item)
    if type(item) ~= "table" then return nil end
    local Theme = require("moonbeautify.themes.theme")
    local name = Theme.sanitize(item.name)
    if not name then return nil end
    local dir = Theme.dir(name)
    if not dir then return nil end
    if require("libs/libkoreader-lfs").attributes(dir .. "/theme.lua", "mode") ~= "file" then
        return nil
    end
    return name
end

--- 版本号逐段按数字比较，缺的段当 0；任一边不是点分数字时返回 nil。
---@param a string
---@param b string
---@return integer|nil -1 / 0 / 1
function Online.compareVersion(a, b)
    local function parts(v)
        if type(v) ~= "string" or not v:match("^%s*v?%d+[%.%d]*%s*$") then return nil end
        local out = {}
        for n in v:gmatch("%d+") do out[#out + 1] = tonumber(n) end
        return out
    end
    local pa, pb = parts(a), parts(b)
    if not pa or not pb then return nil end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x < y and -1 or 1 end
    end
    return 0
end

--- 商店里的版本比本机已下载的新时返回 true。
---@param item table|nil
---@param installed string|nil Online.installedName 的结果
---@return boolean
function Online.hasUpdate(item, installed)
    if type(item) ~= "table" or not installed then return false end
    local meta = require("moonbeautify.themes.theme").meta(installed)
    if not meta then return false end
    return Online.compareVersion(meta.pack_version, item.pack_version) == -1
end

---@param done fun(items: table[]|nil, err: string|nil)
---@return { cancel: fun() }
local function requestAllPages(done)
    local Request = require("http.request")
    local cancelled = false
    local current
    local all, seen = {}, {}
    local page = 1

    local function fetchPage()
        if cancelled then return end
        local url = string.format("%s?page=%d&pageSize=%d", Online.LIST_URL, page, Online.PAGE_SIZE)
        current = Request.get(url, { accept = "application/json" }, function(body, err)
            if cancelled then return end
            if not body then return done(nil, err or _("主题列表加载失败")) end
            local items, total = Online.parsePage(body)
            if not items then return done(nil, _("主题列表加载失败")) end
            for _i, it in ipairs(items) do
                if not seen[it.uid] then
                    seen[it.uid] = true
                    all[#all + 1] = it
                end
            end
            local more = #items >= Online.PAGE_SIZE
                and (not total or #all < total)
                and page < Online.MAX_PAGES
            if more then
                page = page + 1
                fetchPage()
                return
            end
            table.sort(all, function(a, b) return a.name < b.name end)
            done(all)
        end)
    end

    fetchPage()
    return { cancel = function()
        cancelled = true
        if current and current.cancel then current.cancel() end
    end }
end

--- 在线主题目录。失败时回落过期缓存。
---@param cb fun(items: table[]|nil, err: string|nil)
---@param opts { force?: boolean }|nil
---@return { cancel: fun() }
function Online.list(cb, opts)
    local Cache = require("http.cache")
    local force = opts and opts.force == true
    local key = Cache.key("GET", Online.LIST_URL)
    if force then Cache.forget(key) end
    return Cache.fetch(key, Online.LIST_TTL, requestAllPages, function(value, err)
        local items = cachedItems(value)
        if items then return cb(items, nil) end
        if value ~= nil and err == nil then
            Cache.forget(key)
            return cb(nil, _("主题列表加载失败"))
        end
        cb(nil, err or _("主题列表加载失败"))
    end, { stale_on_error = true, swr = not force })
end

--- 下载并导入。成功 cb(true, 主题目录名)；失败 cb(nil, err)。
---@param item table
---@param on_progress fun(bytes: number)|nil
---@param cb fun(ok: boolean|nil, detail: string|nil)
---@return { cancel: fun() }
function Online.download(item, on_progress, cb)
    local noop = { cancel = function() end }
    local uid = type(item) == "table" and item.uid or nil
    if not Online.validUid(uid) then
        cb(nil, _("主题不存在"))
        return noop
    end
    local affordable, mem_err = require("utils.mem").canAfford(tonumber(item.size) or 0)
    if not affordable then
        cb(nil, mem_err)
        return noop
    end
    local Paths = require("utils.paths")
    if not Paths.ensureDir(Paths.tmpDir()) then
        cb(nil, _("主题下载失败"))
        return noop
    end
    local dest = Paths.tmpDir() .. "/online-theme-" .. uid .. ".zip"
    local cancelled = false
    local import_job
    local job = require("http.request").download({
        url = Online.BASE .. "/api/v1/store/themes/" .. uid .. "/download",
        timeout = require("http.timeout").net(10),
        allow_redirects = true,
        resume = true,
        headers = { Accept = "application/zip,*/*" },
        on_progress = on_progress,
    }, dest, function(ok, err)
        if cancelled then return end
        local Log = require("utils.log")
        if not ok then
            Log.warn("moonbeautify theme download failed", uid, err)
            return cb(nil, type(err) == "string" and err or _("主题下载失败"))
        end
        import_job = require("moonbeautify.themes.theme").importZipAsync(dest, function(imported, name_or_err)
            if cancelled then return end
            os.remove(dest)
            if not imported then
                Log.warn("moonbeautify theme import failed", uid, name_or_err)
                return cb(nil, type(name_or_err) == "string" and name_or_err or _("主题下载失败"))
            end
            cb(true, name_or_err)
        end)
    end)
    return { cancel = function()
        cancelled = true
        job.cancel()
        -- 完整 zip 只为这次导入存在。.part 是下载中的续传，取消下载时不动它。
        if import_job then
            import_job:cancel()
            os.remove(dest)
            import_job = nil
        end
    end }
end

return Online
