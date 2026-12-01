--- 界面字体部件：月读 ui.ui_font / ui_font_name / font_bold。
--- 字体市场（moon-store）有的字体只记 font_uid，没有的才把文件放进主题（font_file）；
--- 字体文件动辄十几 MB，收不收由用户在保存时决定（Theme.save 的 meta.font）。
--- 应用时带文件的装进 $DATA/fonts，本机没有又没带文件的去字体市场找、问用户要不要下载；
--- 最后经 ui.fonts.set 写配置：set 会实开校验，坏字体不落盘。
local lfs = require("libs/libkoreader-lfs")
local MoonSettings = require("utils.settings")
local Fs = require("utils.fs")
local Paths = require("utils.paths")

local M = {}

local ID = "ui"

local function basename(path)
    return type(path) == "string" and path:match("([^/\\]+)$") or nil
end

local function isFile(path)
    return type(path) == "string" and lfs.attributes(path, "mode") == "file"
end

--- 字体市场里对得上的那款：先认 uid，再认下载后的文件名（月读在线字体装好后 ui_font 就是文件名）。
--- 没联网、目录拉不到都回调 nil。
---@param id string 本机字体 id（文件名）
---@param uid string|nil
---@param cb fun(item: table|nil)
function M.findOnline(id, uid, cb)
    if (id or "") == "" and not uid then return cb(nil) end
    local Catalog = require("ui.fonts.catalog")
    Catalog.listOnlineAsync(function(items)
        for _i, it in ipairs(items or {}) do
            if it.id == uid or Catalog.targetFilename(it) == id then return cb(it) end
        end
        cb(nil)
    end)
end

--- @param remote table|nil 字体市场里的同款（findOnline 的结果）：有就只记 uid，不收文件
function M.capture(remote)
    local c = MoonSettings.get(ID)
    local out = {
        ui_font = c.ui_font or "",
        ui_font_name = c.ui_font_name or "",
        font_bold = c.font_bold == true,
    }
    if out.ui_font == "" then return out end
    if remote then
        out.font_uid = remote.id
        return out
    end
    local ok, path = pcall(function() return require("ui.fonts").pathForId(out.ui_font) end)
    if ok and isFile(path) then out.font_file = path end
    return out
end

--- 主题里的字体 id：带了字体文件就以文件名为准（装进 $DATA/fonts 后按文件名解析）
local function fontId(partConf)
    return basename(partConf.font_file) or partConf.ui_font or ""
end

--- 主题要的字体本机没有：去字体市场找，问用户要不要下载；装好按下载下来的文件名再应用一次
---@param partConf table
function M.offerInstall(partConf)
    local _ = require("moonbeautify.l10n")
    local T = require("ffi/util").template
    local toast = require("moonbeautify.ui.common").toast
    local label = (partConf.ui_font_name or "") ~= "" and partConf.ui_font_name or partConf.ui_font
    M.findOnline(partConf.ui_font, partConf.font_uid, function(item)
        if not item then
            return toast(T(_("主题用的字体「%1」本机没有，字体市场里也找不到"), label))
        end
        require("ui.themes.widgets.confirm"):new{
            text = T(_("主题用的字体「%1」本机没有，要从字体市场下载安装吗？（%2）"), label, item.size_label or ""),
            ok_text = _("下载安装"),
            ok_callback = function()
                toast(T(_("正在下载字体「%1」…"), label))
                require("ui.fonts.catalog").downloadToUserAsync(item, nil, function(ok, filename)
                    if not ok then return toast(T(_("字体下载失败：%1"), filename or "")) end
                    local conf = {}
                    for k, v in pairs(partConf) do conf[k] = v end
                    conf.ui_font = filename
                    local applied, err = M.apply(conf)
                    toast(applied and T(_("已安装并应用字体「%1」"), label) or T(_("字体应用失败：%1"), err or ""))
                end)
            end,
        }:show()
    end)
end

---@return boolean ok, string|nil err
function M.apply(partConf)
    if type(partConf) ~= "table" then return false end
    local Fonts = require("ui.fonts")
    local id = fontId(partConf)
    if (partConf.ui_font or "") == "" then
        id = ""
    elseif isFile(partConf.font_file) then
        local dest = Fonts.userFontPath(id)
        if dest and not isFile(dest) then
            Paths.ensureDir(Fonts.settingsFontsDir())
            local data = Fs.read(partConf.font_file)
            if not data or not Fs.write(dest, data) then return false, "font copy failed" end
        end
    elseif not Fonts.pathForId(id) then
        M.offerInstall(partConf)
        return false, "font_missing"
    end
    local ok, err = Fonts.set(id, partConf.ui_font_name or "")
    if ok ~= true then return false, err end
    local c = MoonSettings.get(ID)
    c.font_bold = partConf.font_bold == true
    MoonSettings.save(ID, c)
    Fonts.applyCurrent()
    return true
end

function M.matches(partConf)
    if type(partConf) ~= "table" then return false end
    local c = MoonSettings.get(ID)
    local want = fontId(partConf)
    local cur = c.ui_font or ""
    if cur ~= want and cur ~= (partConf.ui_font or "") then return false end
    return (c.font_bold == true) == (partConf.font_bold == true)
end

--- 选过界面字体或开了加粗才值得进主题
function M.shareable(partConf)
    return type(partConf) == "table" and ((partConf.ui_font or "") ~= "" or partConf.font_bold == true)
end

return M
