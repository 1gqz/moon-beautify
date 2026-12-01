--[[--
主题远程管理接口（/api/themes/*，经 web.routes 挂入）。

  GET  list                    已装主题清单（含是否应用中、体积、有无封面）
  POST upload?name=<文件名>     原始 zip 体：导入为月华美化主题
  POST remove {name}           删除主题（应用中 / 被引用时拒绝）
  POST export {name}           打包到临时文件，随后 GET file 下载
  POST share {name}            设备用个人令牌把主题 zip 直接交给市场。没令牌就拒绝
  GET  file                    下载上一次 export 的 zip
  POST preview {name}          签发封面 token，随后 GET cover_<token> 取图

@module moonbeautify.web.remote
--]]

local lfs = require("libs/libkoreader-lfs")
local Theme = require("moonbeautify.themes.theme")
local Store = require("moonbeautify.core.store")
local _ = require("moonbeautify.l10n")

local Remote = {}

local GET, POST = {}, {}

--- 上一次导出，供 GET file 取走；局域网单用户够用。
local pending = { path = nil, filename = nil }

--- 封面 token → { path, ctype }；取走即删，避免占内存。
local covers = {}

local function clearPending()
    if pending.path and lfs.attributes(pending.path, "mode") == "file" then
        pcall(os.remove, pending.path)
    end
    pending.path, pending.filename = nil, nil
end

local function dirBytes(path)
    local total = 0
    local mode = lfs.attributes(path, "mode")
    if mode == "file" then
        return tonumber(lfs.attributes(path, "size")) or 0
    end
    if mode ~= "directory" then return 0 end
    for name in lfs.dir(path) do
        if name ~= "." and name ~= ".." then
            total = total + dirBytes(path .. "/" .. name)
        end
    end
    return total
end

local function imageCtype(path)
    local ext = path:lower():match("%.([^.]+)$")
    if ext == "jpg" or ext == "jpeg" then return "image/jpeg" end
    if ext == "webp" then return "image/webp" end
    if ext == "gif" then return "image/gif" end
    return "image/png"
end

local function newToken()
    return string.format("%08x%04x", os.time() % 0xffffffff, math.random(0, 0xffff))
end

function GET.list(_q, cb)
    local active = Store.conf().active_theme
    local out = {}
    for _i, name in ipairs(Theme.list()) do
        local dir = Theme.dir(name)
        out[#out + 1] = {
            name = name,
            size = dir and dirBytes(dir) or 0,
            active = name == active or nil,
            has_cover = Theme.coverPath(name) ~= nil or nil,
        }
    end
    cb(200, { themes = out })
end

function POST.upload(q, cb)
    local temp = q.temp
    local filename = type(q.name) == "string" and q.name or "theme.zip"
    if type(temp) ~= "string" or lfs.attributes(temp, "mode") ~= "file" then
        return cb(400, { error = _("没有收到文件") })
    end
    local ext = filename:lower():match("%.([^.]+)$")
    if ext ~= "zip" then
        os.remove(temp)
        return cb(400, { error = _("只支持月华美化主题 zip") })
    end
    local ok, name_or_err = Theme.importZip(temp)
    os.remove(temp)
    if not ok then
        return cb(422, { error = tostring(name_or_err or _("导入失败")) })
    end
    cb(200, { ok = true, name = name_or_err })
end

function POST.remove(b, cb)
    local name = type(b.name) == "string" and b.name or ""
    if name == "" then
        return cb(400, { error = _("缺少主题名") })
    end
    local ok, err = Theme.delete(name)
    if not ok then
        if err == "beautify_in_use" then
            return cb(409, { error = _("主题正在使用，请先换一套再删") })
        end
        return cb(404, { error = tostring(err or _("找不到这个主题")) })
    end
    cb(200, { ok = true })
end

function POST.export(b, cb)
    local name = type(b.name) == "string" and b.name or ""
    if name == "" then
        return cb(400, { error = _("缺少主题名") })
    end
    clearPending()
    local Paths = require("utils.paths")
    local dest = Paths.tmpDir()
    Paths.ensureDir(dest)
    local ok, path_or_err = Theme.export(name, dest)
    if not ok then
        return cb(404, { error = tostring(path_or_err or _("导出失败")) })
    end
    pending.path = path_or_err
    pending.filename = (Theme.sanitize(name) or "theme") .. ".zip"
    cb(200, { ok = true })
end

--- 设备上的个人令牌直接上传。没令牌、或这版月读还没有这个接口，就拒绝。
function POST.share(b, cb)
    local name = type(b.name) == "string" and b.name or ""
    if name == "" then
        return cb(400, { error = _("缺少主题名") })
    end
    local dir = Theme.dir(name)
    if not dir or lfs.attributes(dir .. "/theme.lua", "mode") ~= "file" then
        return cb(404, { error = _("找不到这个主题") })
    end
    local ok, Relay = pcall(require, "features.marketplace.relay")
    if not ok or type(Relay) ~= "table" or type(Relay.shareTheme) ~= "function" then
        return cb(409, { error = _("先在应用市场登录，并连上一次这台月读") })
    end
    local text = {
        login = _("先在应用市场登录，并连上一次这台月读"),
        busy = _("上一次分享还没完成"),
        export = _("导出失败"),
        network = _("月读连不上应用市场"),
        upload = _("交给市场失败"),
        no_beautify = _("交给市场失败"),
    }
    Relay.shareTheme(name, function(err)
        if not err then return cb(200, { ok = true }) end
        if err == "missing" or err == "uid" then
            return cb(404, { error = _("找不到这个主题") })
        end
        if text[err] then return cb(409, { error = text[err] }) end
        cb(422, { error = tostring(err) })
    end)
end

--- 签发封面 token；前端再 GET cover_<token> 取图（路径里不能带中文主题名）。
function POST.preview(b, cb)
    local name = type(b.name) == "string" and b.name or ""
    if name == "" then
        return cb(400, { error = _("缺少主题名") })
    end
    local path = Theme.coverPath(name)
    if not path then
        return cb(404, { error = _("没有封面") })
    end
    local token = newToken()
    covers[token] = { path = path, ctype = imageCtype(path) }
    cb(200, { token = token })
end

---@param method string
---@param action string
---@param params table
---@param cb fun(status: number, result: table)
function Remote.handle(method, action, params, cb)
    local fn = (method == "GET" and GET or POST)[action]
    if not fn then return cb(404, { error = _("接口不存在") }) end
    fn(params, cb)
end

--- 附件下载：file = 主题 zip；cover_<token> = 封面图。
---@param action string
---@return { ctype: string, filename: string, path: string }|nil
function Remote.download(action)
    local token = type(action) == "string" and action:match("^cover_(%w+)$")
    if token then
        local c = covers[token]
        covers[token] = nil
        if not c or lfs.attributes(c.path, "mode") ~= "file" then return nil end
        return {
            ctype = c.ctype or "image/png",
            filename = "cover",
            path = c.path,
        }
    end
    if action ~= "file" or type(pending.path) ~= "string" then return nil end
    if lfs.attributes(pending.path, "mode") ~= "file" then
        clearPending()
        return nil
    end
    local path, filename = pending.path, pending.filename or "theme.zip"
    pending.path, pending.filename = nil, nil
    return {
        ctype = "application/zip",
        filename = filename,
        path = path,
    }
end

return Remote
