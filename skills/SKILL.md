---
name: yuehua-theme
description: >-
  为普通用户生成月华美化主题包（一个 zip）。用户没有源码、没有模拟器、没有开发环境。
  用户要做月华主题、换一套阅读器皮肤、生成主题 zip、上传到月华时使用。
---

# 为用户做一套月华主题

你的成品是一个 zip 文件。用户把它上传到月华，再在阅读器里点一下就能用。你接触不到用户的阅读器，也不要向用户要源码、日志或截图环境。

用户已经说了名字、画面和颜色，就直接做。缺了再问这三样，不要多问：

1. 主题名（两个到六个字）
2. 画面里是什么
3. 纸的颜色和主色

做完后把 zip 交给用户。只告诉他：用月读的远程管理，打开「主题管理」，把这个 zip 传上去即可。不要再写别的上传步骤。正在使用的同名主题导入后会变成「原名_2」，这一点只在名字撞上时提一句。

## zip 里有什么

压缩包根目录是这两个，也可以放在唯一的一级文件夹里：

```
theme.lua
assets/
```

`theme.lua` 是一段 Lua，整个文件只有 `return { ... }`。不要写函数、循环、注释以外的语句，不要读文件，不要联网。导入时阅读器会执行这个文件。

每张图都放在 `assets/` 里。`theme.lua` 里只写 `@assets/文件名`，文件名和压缩包里的文件一一对应，一个都不能少，也不要写压缩包里没有的图。

壁纸里 `wall.png` 用不透明的 png，纸面一律是纯平的单色底，不要纹理。`wall_desktop`、`reader_page`、`wall_dialog` 是叠在页面上的，纸面的白底要抠成透明（只留景物），这样才能跟着页面底色走。不要给这四张画闭合边框。其余图标类用带透明底的 png。

## 先说清楚：月读主要跑在墨水屏上

用户的设备大多是 Kindle 和黑白 / 彩色墨水屏，不是手机。墨水屏只有 16 级灰（彩色屏的色彩分辨率还只有 1/3），抖动算法会把花的东西变成颗粒。所以下面这些是硬规矩，比好看优先：

1. **背景必须干净。** 纸面是一块纯平的单色，不要宣纸纹理、水彩渲染、渐变、光晕、噪点。页面底色优先用纯白或接近纯白（`0xFFFFFF`、`0xFBFAF6` 这类），不要把大面积米黄、粉、淡绿当底。
2. **大块实色要压淡，不要擅自删。** 壁纸里的大色块（红墙、深色天空、色块地面）在黑白屏上是一整块灰，所以天空等背景一律留白；但主题自带的标志性元素（如故宫熊猫的红墙）是用户要的，不能删，改用 `wallpaper_opacity_*` 压淡来兼顾墨水屏。
3. **线条优先于渲染。** 要线稿、细描边、平涂，少过渡。每张图最多 6 种颜色，颜色之间灰度差至少 40。不要画出绒毛、材质、羽化边这类细碎软边。
4. **层级靠亮度，不靠色相。** 灰度化以后也要分得开：`card`、`dialog` 比 `page` 亮或等亮并带 `card_line` 线框；`selected`、`track`、`disabled` 比 `page` 至少深 20 个灰度，且三者互相拉开；`ink` ≤ 灰度 40，`faint` ≈ 70，`muted` ≈ 100（对 page 的对比度 ≥ 4.5），`accent` 要比 `muted` 更深（≤ 灰度 90）且饱和，不要用粉、淡绿、淡黄当主色，`border` 与 `ink` 同深。`gold`、`tab_halo` 不能比 page 只浅一点点，对比度 ≥ 3。
5. **壁纸不要画边框。** 宿主把壁纸按屏幕等比缩放后居中：铺满会裁掉多余的两边，缩进则有一边贴不到屏幕。边框、横线、四角饰画死在一张图里，换一个宽高比就会断边，或者整圈缩在屏幕中间。桌面、阅读页、弹窗都只放一个角色，站在角落或底部一条，其余留白并抠透明。弹窗用 `wall_dialog.png`，`wallpaper_contain_dialog = true`，角色保持完整。圆形象框、按钮牌匾、提示牌是控件切片，可以有细边，那不是壁纸。
6. **圆章、徽章只用线框 + 单色平涂。** 底色不要用米黄、橙黄这种在黑白屏上与纸同灰度的颜色。

## 先定颜色

用户给了纸色和主色就用用户的。没给全的，按同一色系补齐，不要留空，不要写 0。

先按上面第 4 条算灰度再定色，别凭感觉。颜色在皮肤里写成整数，例如朱红是 `0xC64A2E`。阅读页背景单独写成 `"#C64A2E"` 这种字符串，色值与皮肤的 page 相同。

要填的颜色：page（纸）、ink（字）、accent（主色）、muted、faint、disabled、gold、cream、track、border、dialog、card、selected、tab_halo。主题色就是 accent：白天写在 `accent`，夜间写在 `night.accent`，不再有单独的主题色部件。

锁屏卡片二选一，写进 `lock_screen_panel`：

- `"plain"`：壁纸上直接放书名和封面，没有底。
- `"clear"`：加一层能透出壁纸的薄白。

壁纸按上面的规矩画，本身都是干净的，用 `plain`。只有用户硬要花的壁纸时才用 `clear`，并提醒用户墨水屏上会糊。再写一句晚安，放进 `lock_screen_custom_message`。

## theme.lua

把下面整段抄进 `theme.lua`。只改主题名、`label` 里的名字、全部颜色（含白天 accent 和夜间 night.accent）、阅读页 `background`、`lock_screen_panel`、晚安那句。几何数字、壁纸开关、文件名不要改。

`conf` 是把每个部件里的 `conf` 合并成一张表，键名保持原样，颜色和图片路径与 `parts` 里相同。

```lua
return {
  kind = "moonbeautify-theme",
  version = 2,
  name = "主题名",
  author = "用户起的署名，没有就写用户",
  pack_version = "1.0.0",
  cover = "@assets/tab_home.png",
  parts = {
    { slot = "misc", type = "misc", label = "主题名表面", conf = { skin = {
      page = 0xFFFFFF, ink = 0x1C1C1C, accent = 0x2A6032,
      muted = 0x586450, faint = 0x3F4A3C, disabled = 0xA9B09C,
      gold = 0xC98F1A, cream = 0xFFF8EE, track = 0xC4CBB4,
      border = 0x1F3A25, dialog = 0xFFFFFF, card = 0xFFFFFF,
      selected = 0xCFE0BE, tab_halo = 0xD9A93A,
      radius = 999, dialog_radius = 16, tile = "circle",
      progress_height = 10, mark = 0,
      popup_top = 96, popup_bottom = 72, dialog_pad = 24,
      roof_pad = 24, roof_overlap = 22, toast_pad = 12,
      card_line = true, switch = true, slider = true, marks = true,
      title = "ink",
      roof = "@assets/roof.png",
      btn_primary = "@assets/btn_primary.png",
      btn_normal = "@assets/btn_normal.png",
      toast_bg = "@assets/toast.png",
      toast_knot = "@assets/toast_knot.png",
      pager_prev = "@assets/pager_prev.png",
      pager_prev_off = "@assets/pager_prev_off.png",
      pager_next = "@assets/pager_next.png",
      pager_next_off = "@assets/pager_next_off.png",
    } } },
    { slot = "badge1", type = "badge", label = "吧唧 1", conf = {
      badge_pick = "file", badge_src = "@assets/badge1.png",
      badge_shape = "circle", badge_size = "m", badge_ring = "double", badge_fit = "fill",
    } },
    { slot = "badge2", type = "badge", label = "吧唧 2", conf = {
      badge2_pick = "file", badge2_src = "@assets/badge2.png",
      badge2_shape = "circle", badge2_size = "m", badge2_ring = "double", badge2_fit = "fill",
    } },
    { slot = "frame1", type = "frame", label = "相框 1", conf = {
      frame_pick = "file", frame_src = "@assets/frame1.png",
      frame_view = "single", frame_fit = "fill",
    } },
    { slot = "tab_icons", type = "icons", label = "底栏图标", conf = {
      tab_icons = {
        home = "@assets/tab_home.png", library = "@assets/tab_library.png",
        subscribe = "@assets/tab_subscribe.png", store = "@assets/tab_store.png",
        insight = "@assets/tab_insight.png", extensions = "@assets/tab_extensions.png",
        settings = "@assets/tab_settings.png",
      },
      tab_order = { "home", "library", "subscribe", "store", "insight", "extensions", "settings" },
    } },
    { slot = "ime", type = "ime", label = "输入法", conf = { ime_bg = {
      src = "@assets/ime_bg.png", key_alpha = 0, mascot = "@assets/ime_mascot.png",
      regions = {
        letter = { src = "@assets/ime_letter.png" },
        number = { src = "@assets/ime_number.png" },
        space = { src = "@assets/ime_space.png" },
        symbol = { src = "@assets/ime_symbol.png" },
        func = { src = "@assets/ime_func.png" },
      },
    } } },
    { slot = "reader", type = "reader", label = "阅读排版", conf = {
      background = "#FFFFFF",
      h_page_margins = { 48, 48 }, t_page_margin = 16, b_page_margin = 48,
      sync_t_b_page_margins = 0,
    } },
    { slot = "wallpaper", type = "wallpaper", label = "界面壁纸", conf = {
      wallpaper_enabled = true, wallpaper_desktop = false, wallpaper_dialog = true,
      wallpaper_topbar = true, wallpaper_tabbar = true,
      wallpaper_tabbar_plain = false, wallpaper_tabbar_translucent = true,
      wallpaper_contain = false, wallpaper_opacity = 30,
      wallpaper_custom_image = "@assets/wall.png",
      wallpaper_home = true, wallpaper_image_home = "@assets/wall_desktop.png",
      wallpaper_contain_home = false, wallpaper_opacity_home = 90,
      wallpaper_library = true, wallpaper_image_library = "@assets/wall_desktop.png",
      wallpaper_contain_library = false, wallpaper_opacity_library = 40,
      wallpaper_store = true, wallpaper_image_store = "@assets/wall_desktop.png",
      wallpaper_contain_store = false, wallpaper_opacity_store = 40,
      wallpaper_subscribe = true, wallpaper_image_subscribe = "@assets/wall_desktop.png",
      wallpaper_contain_subscribe = false, wallpaper_opacity_subscribe = 40,
      wallpaper_insight = true, wallpaper_image_insight = "@assets/wall_desktop.png",
      wallpaper_contain_insight = false, wallpaper_opacity_insight = 40,
      wallpaper_settings = true, wallpaper_image_settings = "@assets/wall_desktop.png",
      wallpaper_contain_settings = false, wallpaper_opacity_settings = 40,
      wallpaper_image_dialog = "@assets/wall_dialog.png",
      wallpaper_contain_dialog = true, wallpaper_opacity_dialog = 90,
      wallpaper_reader = true, wallpaper_image_reader = "@assets/reader_page.png",
      wallpaper_contain_reader = true, wallpaper_opacity_reader = 40,
    } },
    { slot = "lockscreen", type = "lockscreen", label = "锁屏壁纸", conf = {
      lock_screen = "compose", lock_screen_background = "custom",
      lock_screen_custom_image = "@assets/wall.png",
      lock_screen_component = "current", lock_screen_position = "center-center",
      lock_screen_panel = "plain", lock_screen_wide = true, lock_screen_split = true,
      lock_screen_bill_period = "7d", lock_screen_poster_style = "vertical",
      lock_screen_poster_sort = "recent_read", lock_screen_poster_source = "",
      lock_screen_insight_page = "random",
      lock_screen_custom_message = "今晚读到这儿。",
    } },
  },
}
```

皮肤示例里的绿是占位。交给用户之前换成这套自己的颜色。

## 每张图画什么

用你自己的画图能力生成，提示词里先写上「墨水屏友好：纯平单色背景、细线稿平涂、无纹理无渐变、无大块深色」。提示词里写清主体、纸色和主色。比例用竖图 3:4，或者正方形。需要透明的，先画在品红色 `#FF00FF` 底上，生成后把品红抠成透明。

所有图用同一套角色和同一套颜色。不要中途换画风。

| 文件 | 画面 |
|---|---|
| `wall.png` | 竖图场景，锁屏用。背景纯白或纯纸色，上半留空，景物只占底部一条带，没有大块实色地面或墙 |
| `wall_desktop.png` | 同一场景，桌面用，同样的留白，不比锁屏更满。白底抠成透明，只留景物 |
| `wall_dialog.png` | 弹窗用。另一个姿势的角色，放在一个角落，其余留白。不要边框、横线、四角饰。白底抠成透明 |
| `reader_page.png` | 阅读用。另一个姿势的角色，放在一个角落，其余留白。不要边框、横线、四角饰。白底抠成透明 |
| `roof.png` | 一条细横檐，两端翘起。下沿大约五分之一是实心的檐，角色只从这道下沿探出来一点。檐的上方全部透明。不要画成一根粗木头 |
| `btn_primary.png` | 主按钮牌匾。正中间横条的颜色完全均匀，花纹只留在左右两端 |
| `btn_normal.png` | 次按钮牌匾，比主按钮淡，中间同样是一条均匀的颜色 |
| `toast.png` | 横着的小牌匾，中间留出写字的空地。上面不要再加檐 |
| `toast_knot.png` | 挂在牌匾右缘的小结，四周透明 |
| `pager_prev.png` | 正方形，正中一个向左的箭头，四周透明 |
| `pager_next.png` | 正方形，正中一个向右的箭头 |
| `pager_prev_off.png` `pager_next_off.png` | 同一对箭头，颜色改淡，表示按不动 |
| `tab_home.png` | 圆章，圆里画房子。图案顶到圆边，不要只在圆心画一个小点 |
| `tab_library.png` | 圆章，圆里是书 |
| `tab_subscribe.png` | 圆章，圆里是铃 |
| `tab_store.png` | 圆章，圆里是铺子或袋子 |
| `tab_insight.png` | 圆章，圆里是月亮 |
| `tab_extensions.png` | 圆章，圆里是叶子 |
| `tab_settings.png` | 圆章，圆里是开关或小匣子 |
| `badge1.png` `badge2.png` | 两枚不同的圆头像，画面铺满整个圆，圆外四角透明 |
| `frame1.png` | 圆形相框，外圈一道主色细边，圆外四角透明 |
| `ime_bg.png` | 键盘的整张底图 |
| `ime_letter.png` | 字母键的键面 |
| `ime_number.png` | 数字键的键面 |
| `ime_space.png` | 空格键的键面 |
| `ime_symbol.png` | 符号键的键面 |
| `ime_func.png` | 功能键的键面 |
| `ime_mascot.png` | 蹲在键盘空档里的小角色，四周透明。不要用屋檐那张 |

圆章七张都要画满。箭头保持细，不要画成粗块。牌匾中间必须是平的，否则拉宽以后会看到一条缝。

## 交出之前核对

- zip 能打开，里面有 `theme.lua`。
- `theme.lua` 里每个 `@assets/` 名字，在 `assets/` 里都有这个文件。
- 皮肤颜色没有一处还是示例绿，除非用户要的就是这个绿。
- 文件里没有函数，没有网络地址，没有本机路径。
- 墨水屏自检：把四张壁纸转灰度看一眼，大块区域是否都是纯平；任何一块实色深于灰度 150 或占画面超过 15%，重画。四张里都没有闭合边框。
- 灰度化后 `page`、`card`、`selected`、`track`、`disabled` 是否分得开（相邻至少差 20）。
- 进度条没有配图。不要另外做旋钮图、书摘图。
