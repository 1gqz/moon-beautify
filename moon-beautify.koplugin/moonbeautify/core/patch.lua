--[[--
运行时补丁装载。不改月读源码，只替换模块表上的函数。

每个补丁一个文件，导出 install()。本文件只按名单调用，一个失败不影响其余。
并排组合在 widgets/rows.lua，这里同样调它的 install()。
新增补丁：新建 core/patches/<名字>.lua，往 MODULES 加一行。

全部包在 pcall 里，月读升级导致字段变化时最多失效，不影响启动。

@module moonbeautify.core.patch
--]]

local Patch = {}
local installed = false

--- 装载顺序即调用顺序。
local MODULES = {
    "moonbeautify.core.patches.icon",
    "moonbeautify.core.patches.tabbar",
    "moonbeautify.core.patches.home",
    "moonbeautify.widgets.rows",
    "moonbeautify.core.patches.picker",
    "moonbeautify.core.patches.keyboard",
    "moonbeautify.core.patches.appearance",
    "moonbeautify.core.patches.yuehua",
    "moonbeautify.core.patches.chrome",
    "moonbeautify.core.patches.popup",
    "moonbeautify.core.patches.excerpt",
}

--- 安装全部补丁（幂等）。
function Patch.install()
    if installed then return end
    installed = true
    for _idx, name in ipairs(MODULES) do
        local ok, err = pcall(function()
            require(name).install()
        end)
        if not ok then
            pcall(function()
                require("utils.log").error("moonbeautify patch failed:", name, tostring(err))
            end)
        end
    end
end

return Patch
