local T = require("helper")
local Parts = require("moonbeautify.themes.parts")

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end

--- rows 是追加写入的，顺序不算语义，比较前排一下
local function norm(conf)
    local out = copy(conf)
    if type(out.rows) == "table" then
        table.sort(out.rows, function(a, b) return table.concat(a, ",") < table.concat(b, ",") end)
    end
    return out
end

local function sample()
    return {
        badge_src = "/img/b1.png",
        badge2_src = "/img/b2.png",
        widget_bg = {
            ["ext.beautify.badge"] = { src = "/img/c.png" },
            clock = { src = "/img/w.png" },
        },
        widget_pad = { ["ext.beautify.badge"] = 4, clock = 8 },
        rows = { { "ext.beautify.badge", "ext.beautify.badge2" }, { "todo", "calendar" } },
    }
end

T.test("parts: 合并一个组件不清掉其他组件的分片，也不动并排", function()
    local conf = sample()
    Parts.merge(conf, {
        widget_bg = { ["ext.beautify.badge"] = { src = "/new/c.png" } },
        rows = { { "ext.beautify.badge", "ext.beautify.frame" } },
    }, "comp_ext.beautify.badge")
    T.eq(conf.widget_bg.clock, { src = "/img/w.png" })
    T.eq(conf.widget_bg["ext.beautify.badge"], { src = "/new/c.png" })
    T.eq(conf.widget_pad.clock, 8)
    T.eq(norm(conf).rows, norm(sample()).rows)
end)

T.test("parts: 组件部件只取出设置，不带并排", function()
    local part = Parts.extract(sample(), "comp_ext.beautify.badge")
    T.eq(part.widget_bg, { ["ext.beautify.badge"] = { src = "/img/c.png" } })
    T.eq(part.widget_pad, { ["ext.beautify.badge"] = 4 })
    T.eq(part.rows, nil)
end)

T.test("parts: 主题只收月华自己组件的设置，布局和别人的组件留下", function()
    local packed = Parts.union(Parts.splitConf(sample()))
    T.eq(packed.badge_src, "/img/b1.png")
    T.eq(packed.widget_bg, { ["ext.beautify.badge"] = { src = "/img/c.png" } })
    T.eq(packed.widget_pad, { ["ext.beautify.badge"] = 4 })
    T.eq(packed.rows, nil)
    local slots = {}
    for _i, part in ipairs(Parts.splitConf(sample())) do slots[part.slot] = true end
    T.eq(slots["comp_clock"], nil)
    T.eq(slots.home, nil)
end)

T.test("parts: 启用部件后用备份停用能还原", function()
    local conf = sample()
    local backup = Parts.extract(conf, "comp_clock")
    Parts.merge(conf, { widget_bg = { clock = { src = "/theme/c.png" } } }, "comp_clock")
    Parts.merge(conf, backup, "comp_clock")
    T.eq(norm(conf), norm(sample()))
end)

T.test("parts: badge2_ 不归 badge1", function()
    T.eq(Parts.extract(sample(), "badge1"), { badge_src = "/img/b1.png" })
    T.eq(Parts.extract(sample(), "badge2"), { badge2_src = "/img/b2.png" })
end)
