local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "memory",
    title = _("记忆翻牌"),
    help_text = _([[
点击翻牌，一次翻两张，图案相同即配对成功。

• 全部配对完成即获胜
• 翻错的两张牌会在稍后自动盖上
• 菜单 → 设置可切换 4×4 / 5×4 / 6×6

用最少的步数完成配对，记录保存在本机。]]),
    best_lower = true,
    options = {
        { id = "size", label = _("牌桌"), values = { "4×4", "5×4", "6×6" }, default = 1 },
    },
}

local SYMBOLS = {
    "春", "夏", "秋", "冬", "日", "月", "星", "辰", "山",
    "水", "风", "花", "雪", "鸟", "云", "雨", "松", "竹",
}
local SIZES = {
    { cols = 4, rows = 4 },
    { cols = 5, rows = 4 },
    { cols = 6, rows = 6 },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self:stopTimer()
    local def = SIZES[self:opt("size")] or SIZES[1]
    self.cols, self.rows = def.cols, def.rows
    local pairs_count = self.cols * self.rows / 2
    local deck = {}
    for i = 1, pairs_count do
        deck[#deck + 1] = i
        deck[#deck + 1] = i
    end
    U.shuffle(deck)
    self.cards = {}
    self.revealed = {}
    self.matched = {}
    self.flipped = {}
    self.moves = 0
    self.busy = false
    self.finished = false
    self.best = self:getBest()
    for i = 1, #deck do
        self.cards[i] = deck[i]
        self.revealed[i] = false
        self.matched[i] = false
    end
end

function M:checkFinished()
    for i = 1, #self.cards do
        if not self.matched[i] then return false end
    end
    return true
end

function M:onContentTap(x, y)
    if self.finished or self.busy then return end
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    local idx = (cy - 1) * self.cols + cx
    if self.matched[idx] or self.revealed[idx] then return end
    self.revealed[idx] = true
    self.flipped[#self.flipped + 1] = idx
    if #self.flipped == 2 then
        self.moves = self.moves + 1
        local a, b = self.flipped[1], self.flipped[2]
        if self.cards[a] == self.cards[b] then
            self.matched[a] = true
            self.matched[b] = true
            self.flipped = {}
            if self:checkFinished() then
                self.finished = true
                if self:setBest(self.moves) then
                    self.message = _("新纪录！")
                end
                self:refresh("full")
            end
        else
            self.busy = true
            self:after(0.85, function()
                self.revealed[a] = false
                self.revealed[b] = false
                self.flipped = {}
                self.busy = false
                self:refresh()
            end)
        end
    end
end

function M:onControl(id)
    if id == "restart" then self:newGame() end
end

function M:getControls()
    return { { { label = _("重新开始"), id = "restart" } } }
end

function M:getStatus()
    local best = self.best and string.format(_("· 最佳 %d 步"), self.best) or ""
    local matched = 0
    for i = 1, #self.cards do
        if self.matched[i] then matched = matched + 1 end
    end
    if self.finished then
        return string.format(_("全部配对！%d 步 %s%s"), self.moves, best,
            self.message and (" · " .. self.message) or "")
    end
    return string.format(_("%d×%d · %d 步 · 已配对 %d/%d %s"),
        self.cols, self.rows, self.moves, matched / 2, #self.cards / 2, best)
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.cols, self.rows)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    local face = g.cw >= U.scale(56) and self.face_big or self.face_text
    for cy = 1, self.rows do
        for cx = 1, self.cols do
            local idx = (cy - 1) * self.cols + cx
            local r = U.cell(g, cx, cy)
            local inner = U.rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4)
            if self.matched[idx] then
                U.fill(bb, inner.x, inner.y, inner.w, inner.h, U.BLACK)
                U.text(bb, face, SYMBOLS[self.cards[idx]], inner.x, inner.y,
                    inner.w, inner.h, "center", true, U.WHITE)
            elseif self.revealed[idx] then
                U.fill(bb, inner.x, inner.y, inner.w, inner.h, U.WHITE)
                U.text(bb, face, SYMBOLS[self.cards[idx]], inner.x, inner.y,
                    inner.w, inner.h, "center", true)
            else
                U.dither(bb, inner.x, inner.y, inner.w, inner.h, U.BLACK, 4)
                U.text(bb, self.face_small, "?", inner.x, inner.y,
                    inner.w, inner.h, "center", true)
            end
            U.border(bb, inner.x, inner.y, inner.w, inner.h, thick)
        end
    end
end

return M
