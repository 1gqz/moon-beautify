--[[--
选图器的「上次目录」记忆。

月读自己的壁纸/锁屏/设备头像选择器都走 ui.themes.widgets.path_picker，
这里统一记一个 last_dir：谁先选过图，后面所有选择器（含吧唧/组件背景）都从那里开。
已经显式配过路径的（组件自己的 src/dir、壁纸自己的图）不受影响，仍从自己那个目录开。

@module moonbeautify.core.patches.picker
--]]

local Store = require("moonbeautify.core.store")

local M = {}

function M.install()
    local lfs = require("libs/libkoreader-lfs")
    local PathPicker = require("ui.themes.widgets.path_picker")
    if PathPicker._beautify then return end
    PathPicker._beautify = true

    local function isDir(path)
        return type(path) == "string" and path ~= "" and lfs.attributes(path, "mode") == "directory"
    end

    --- 记住这次选的目录：选文件记它所在目录，选目录就记目录本身
    ---@param picked string
    ---@param select_file boolean
    local function remember(picked, select_file)
        if type(picked) ~= "string" or picked == "" then return end
        local dir = select_file and picked:match("^(.*)/") or picked
        if isDir(dir) then
            local conf = Store.conf()
            if conf.last_dir ~= dir then
                conf.last_dir = dir
                Store.save()
            end
        end
    end

    local orig_init = PathPicker.init
    PathPicker.init = function(self)
        local home = require("apps/filemanager/filemanagerutil").getHomeFolder()
        local last = Store.conf().last_dir
        -- 传进来的是「用户目录」这种没信息量的兜底，或者干脆不是有效目录 → 用上次的
        if isDir(last) and (not isDir(self.path) or self.path == home) then
            self.path = last
        end
        local orig_select = self.on_select
        if type(orig_select) == "function" then
            self.on_select = function(picked)
                pcall(remember, picked, self.select_file)
                return orig_select(picked)
            end
        end
        return orig_init(self)
    end
end

return M
