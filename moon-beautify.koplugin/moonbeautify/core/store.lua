--[[--
配置存取。扩展自己的独立配置表（settings/ext.beautify.lua），不碰月读自己的分区。

键（均以「实例 id + 下划线」为前缀：badge_ / badge2_ / badge3_ / badge4_）：
  <p>pick      string  "file"（固定一张，缺省）| "folder"（文件夹里挑一张）
  <p>src       string  固定图片的绝对路径（pick = file）
  <p>dir       string  图片文件夹绝对路径（pick = folder）
  <p>mode      string  "daily"（每天一张，缺省）| "shuffle"（每次刷新随机）
  <p>shape     string  "circle"（缺省，圆形）| "round"（圆角）| "square"（直角）
  <p>size      string  "s" | "m"（缺省）| "l"
  <p>spin      number  转动：转一圈的秒数，0/缺省为不转（按每帧几度平滑推进）
  <p>effects   table   启用的特效：{ glitter = true, rain = true, stars = true }（细闪/雨滴/星星）
  <p>overlay   string  叠加素材（带透明通道的 PNG），方形素材按圆形裁切后压在照片上
  <p>slots     table   贴图：{ [1..8] = 图片绝对路径 }，田字摆法（上排 1–4、下排 5–8）；
                      并排（组合）时只显示中间两列，即 2、3 与 6、7 四格
  <p>ring      string  吧唧光环："double"（双线，缺省 true 同此）
  tab_icons    table   tab.id → 图片绝对路径，替换底栏图标
  widget_bg    table   组件 id → { src = 背景图绝对路径, veil = 0-100 内容提亮 }
  widget_lace  table   组件顶层图：组件 id → 路径字符串（旧）或 { src = 图片路径, focus = { x, y, w, h } }；
                       显示方式与组件背景一致，统一按取景选区；透明 PNG 保留镂空，普通图片整张盖住组件；
                       false/空 = 关；旧 fit 字段仅兼容读取，不再提供入口
  widget_lace_fit  —   已废弃，不再单独占键
  rows         table   并排组合：{ { 组件id, 组件id }, ... }，同一页的同组成员合成一行
  skin         table   控件皮肤。有内容才画，缺省沿用用户当前界面风格。
                       颜色：page ink accent muted faint disabled gold cream track border dialog card selected
                       night       夜间色：同名颜色键的表，夜间覆盖白天色；夜间不反色，所见即所写
                       几何：radius dialog_radius progress_height tile（"circle"）mark
                       图：roof 弹窗顶覆盖、modal_bg / modal_bottom 弹窗背景和底覆盖、
                       toast_* / sheet_* / settings_* 提示、动作表、设置弹窗的背景与顶底覆盖和内边距
                       （toast_knot 挂在提示右缘的中国结，不占顶覆盖）、
                       titlebar_bg / titlebar_pad 标题栏、btn_primary / btn_normal 按钮框、
                       tab_on / tab_off / tab_bg / tab_fit 底栏选中图、静态图、背景和缩放，
                       tab_roof / tab_selected 底栏屋檐和角花、
                       pager_prev / pager_prev_off / pager_next / pager_next_off 翻页图标（可用、禁用各一张）、input_bg 输入框背景、image_frame 图片边框。
                       设置页「控件」分组改这些路径
                       开关：switch input slider marks 为 true 才改对应控件；
                       tab = "roof" 底栏一条屋檐加选中格，"fill" 选中格铺 accent；title = "ink" 标题用墨色
                       popup_top / popup_bottom  设置弹窗离屏幕上沿、下沿的距离（物理像素，0 为居中）
                       dialog_pad  全屏列表四边内边距（物理像素，0 为贴边）。文件选择器这类铺相框时用
                       roof_pad    屋檐让位，弹窗内容顶上再让出的物理像素。0 不让
                       roof_overlap 屋檐压进面板的百分比。没写按 22，0 是完全挂在框外
                       tab_halo    底栏选中圆章背后的颜色。没写不画
                       card_line   true 时小卡片描 accent 外圈和 gold 内圈
                       btn_primary_pad / btn_normal_pad  牌匾按钮文字两侧内边距（物理像素，0 不收）
                       tab_pad  底栏圆章在自动缝隙之外再收的像素。excerpt_pad  书摘卡片文字内收像素
                       excerpt  首页书摘卡片图。有图才换成摘录卡片，没有就沿用纯文字
                       不改月读的界面风格列表。宫墙只是填了这张表的一套主题。
  ime_bg       table   输入法美化（分区键皮，借鉴搜狗分区）：
                       src / veil / focus     键盘大背景、内容提亮 0-100、取景选区
                       regions               { letter/number/space/symbol/func/nav = { src, focus } }
                       key_src / key_focus   旧字段，等同 regions.letter（兼容）
                       key_alpha             0-100 按键透明度（全区共用）
  last_dir     string  上一次选图用过的目录；没单独配路径的选图器都从这里打开（与界面壁纸共用）

@module moonbeautify.core.store
--]]

local Settings = require("utils.settings")

local ID = "ext.beautify"

local Store = { ID = ID }

--- 扩展配置表（月读保证同一张表，改完调 save() 落盘）
function Store.conf()
    local conf = Settings.getSource(ID)
    if conf.part_tags ~= nil then
        conf.part_tags = nil   -- 标签功能已移除，顺手清掉旧数据
        Settings.saveSource(ID)
    end
    return conf
end

local night_src, night_merged, night_flip

local COLOR_KEYS = {
    "page", "ink", "accent", "muted", "faint", "disabled", "gold", "cream",
    "track", "border", "dialog", "card", "selected", "tab_halo",
}

--- 夜间有两种画法：月读桌面自己画夜间色，屏幕不反色；阅读器里屏幕被 KOReader 整体反色（硬件夜间），
--- 画上去的颜色会再反一次（红变青），所以彩色要先反一遍才能显示成想要的夜间色。
---@return boolean night
---@return boolean flip
local host_night, plugin_night
local function night_state()
    host_night = host_night or require("utils.night")
    if host_night.on() then return true, false end
    plugin_night = plugin_night or require("moonbeautify.render.night")
    if plugin_night.hardware() then return true, true end
    return false, false
end

--- 当前昼夜的控件皮肤：夜间把 skin.night 里的颜色盖到白天色上；没有皮肤返回 nil。
--- 所有读皮肤的地方都走这里，别直接读 conf.skin，否则夜间还是白天色。
---@return table|nil
function Store.skin()
    local value = Store.conf().skin
    if type(value) ~= "table" or next(value) == nil then return nil end
    local night, flip = night_state()
    if not night then return value end
    local over = type(value.night) == "table" and value.night or {}
    if night_src ~= value or night_merged == nil or night_flip ~= flip then
        local merged = {}
        for key, item in pairs(value) do merged[key] = item end
        for key, item in pairs(over) do
            if type(item) == "number" then merged[key] = item end
        end
        if flip then
            for _i, key in ipairs(COLOR_KEYS) do
                local c = merged[key]
                if type(c) == "number" and c > 0xFF then merged[key] = 0xFFFFFF - c end
            end
        end
        night_src, night_merged, night_flip = value, merged, flip
    end
    return night_merged
end

--- 配置改动计数。读皮肤的缓存（Theme.current 每次调用都走）靠它判断要不要重算。
Store.rev = 0

function Store.save()
    Store.rev = Store.rev + 1
    night_merged = nil
    Settings.saveSource(ID)
end

--- 字符串键取枚举值，非法或缺省都回 fallback
function Store.enum(conf, key, values, fallback)
    local v = conf[key]
    if type(v) == "string" and values[v] ~= nil then return v end
    return fallback
end

return Store
