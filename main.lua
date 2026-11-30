--[[--
35 款为墨水屏设计的小游戏。

The plugin is a thin shell: every game lives in its own module under
games/ and shares the window/input/refresh logic from lib/base.lua.
]]

local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Games = WidgetContainer:extend{
    name = "games",
    is_doc_only = false,
}

-- Category -> games. `name` is also used for the persisted records.
local CATEGORIES = {
    {
        text = _("棋类"),
        games = {
            { module = "games/gomoku",      name = "gomoku",      text = _("五子棋") },
            { module = "games/tictactoe",   name = "tictactoe",   text = _("井字棋") },
            { module = "games/othello",     name = "othello",     text = _("黑白棋") },
            { module = "games/xiangqi",     name = "xiangqi",     text = _("中国象棋") },
            { module = "games/chess",       name = "chess",       text = _("国际象棋") },
            { module = "games/go",          name = "go",          text = _("围棋") },
            { module = "games/checkers",    name = "checkers",    text = _("跳棋") },
            { module = "games/connect4",    name = "connect4",    text = _("四子棋") },
        },
    },
    {
        text = _("益智"),
        games = {
            { module = "games/sudoku",      name = "sudoku",      text = _("数独") },
            { module = "games/nonogram",    name = "nonogram",    text = _("数织") },
            { module = "games/minesweeper", name = "minesweeper", text = _("扫雷") },
            { module = "games/lights",      name = "lights",      text = _("点灯游戏") },
            { module = "games/sokoban",     name = "sokoban",     text = _("推箱子") },
            { module = "games/klotski",     name = "klotski",     text = _("华容道") },
            { module = "games/fifteen",     name = "fifteen",     text = _("数字华容道") },
            { module = "games/maze",        name = "maze",        text = _("迷宫") },
            { module = "games/hanoi",       name = "hanoi",       text = _("汉诺塔") },
            { module = "games/game24",      name = "game24",      text = _("24点") },
        },
    },
    {
        text = _("休闲"),
        games = {
            { module = "games/puzzle",      name = "puzzle",      text = _("拼图") },
            { module = "games/memory",      name = "memory",      text = _("记忆翻牌") },
            { module = "games/linkgame",    name = "linkgame",    text = _("连连看") },
            { module = "games/match3",      name = "match3",      text = _("消消乐") },
            { module = "games/spotdiff",    name = "spotdiff",    text = _("找不同") },
            { module = "games/schulte",     name = "schulte",     text = _("舒尔特方格") },
            { module = "games/2048",        name = "2048",        text = _("2048") },
            { module = "games/bubble",      name = "bubble",      text = _("泡泡龙") },
        },
    },
    {
        text = _("动作"),
        games = {
            { module = "games/snake",       name = "snake",       text = _("贪吃蛇") },
            { module = "games/tetris",      name = "tetris",      text = _("俄罗斯方块") },
            { module = "games/breakout",    name = "breakout",    text = _("打砖块") },
            { module = "games/dino",        name = "dino",        text = _("小恐龙") },
            { module = "games/flappy",      name = "flappy",      text = _("像素鸟") },
        },
    },
    {
        text = _("纸牌"),
        games = {
            { module = "games/klondike",    name = "klondike",    text = _("纸牌接龙") },
            { module = "games/freecell",    name = "freecell",    text = _("空当接龙") },
            { module = "games/spider",      name = "spider",      text = _("蜘蛛纸牌") },
            { module = "games/doudizhu",    name = "doudizhu",    text = _("斗地主") },
        },
    },
}

function Games:init()
    self.ui.menu:registerToMainMenu(self)
end

function Games:openGame(entry)
    local ok, widget = pcall(function()
        local mod = require(entry.module)
        return mod:new{}
    end)
    if not ok then
        UIManager:show(InfoMessage:new{
            text = string.format(_("无法启动游戏：\n%s"), tostring(widget)),
        })
        return
    end
    UIManager:show(widget, "full")
end

function Games:addToMainMenu(menu_items)
    local category_items = {}
    for _, cat in ipairs(CATEGORIES) do
        local items = {}
        for _, g in ipairs(cat.games) do
            items[#items + 1] = {
                text = g.text,
                callback = function() self:openGame(g) end,
            }
        end
        category_items[#category_items + 1] = {
            text = cat.text,
            sub_item_table = items,
        }
    end
    menu_items.games = {
        text = _("墨水屏游戏"),
        sorting_hint = "tools",
        sub_item_table = category_items,
    }
end

return Games
