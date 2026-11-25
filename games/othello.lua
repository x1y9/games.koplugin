local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "othello",
    title = _("黑白棋"),
    help_text = _([[
点击棋盘上的圆点落子，把对方的棋子夹在中间即可翻面。

• 黑棋先行，轮流落子
• 无处可下时会自动跳过
• 双方都无法落子时棋局结束，子多者胜
• 菜单 → 设置中可切换难度与双人模式

四角最稳，边线次之，紧贴角的格子往往很危险。]]),
    options = {
        { id = "level", label = _("难度"), values = { _("简单"), _("普通"), _("困难") }, default = 2 },
        { id = "mode", label = _("对手"), values = { _("人机对战"), _("双人对战") }, default = 1 },
    },
}

local DIRS = {
    { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
    { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.board = {}
    for y = 1, 8 do
        self.board[y] = {}
        for x = 1, 8 do self.board[y][x] = 0 end
    end
    self.board[4][4] = 2
    self.board[5][5] = 2
    self.board[5][4] = 1
    self.board[4][5] = 1
    self.turn = 1
    self.history = {}
    self.finished = false
    self.busy = false
    self.last_move = nil
    self.message = nil
    self.legal = {}
    self:computeLegal()
end

function M:copyBoard()
    local b = {}
    for y = 1, 8 do
        b[y] = {}
        for x = 1, 8 do b[y][x] = self.board[y][x] end
    end
    return b
end

function M:flipsFor(x, y, p)
    if self.board[y][x] ~= 0 then return nil end
    local flips = {}
    for _, d in ipairs(DIRS) do
        local line = {}
        local xx, yy = x + d[1], y + d[2]
        while xx >= 1 and yy >= 1 and xx <= 8 and yy <= 8 and self.board[yy][xx] == 3 - p do
            line[#line + 1] = { xx, yy }
            xx, yy = xx + d[1], yy + d[2]
        end
        if #line > 0 and xx >= 1 and yy >= 1 and xx <= 8 and yy <= 8
            and self.board[yy][xx] == p then
            for _, c in ipairs(line) do flips[#flips + 1] = c end
        end
    end
    if #flips > 0 then return flips end
    return nil
end

function M:computeLegal()
    self.legal = {}
    self.legal_count = 0
    for y = 1, 8 do
        for x = 1, 8 do
            local flips = self:flipsFor(x, y, self.turn)
            if flips then
                self.legal[y * 9 + x] = flips
                self.legal_count = self.legal_count + 1
            end
        end
    end
end

function M:apply(x, y, flips, p)
    self.history[#self.history + 1] = { board = self:copyBoard(), turn = self.turn }
    self.board[y][x] = p
    for _, c in ipairs(flips) do
        self.board[c[2]][c[1]] = p
    end
    self.last_move = { x, y }
end

function M:score()
    local b, w = 0, 0
    for y = 1, 8 do
        for x = 1, 8 do
            if self.board[y][x] == 1 then b = b + 1
            elseif self.board[y][x] == 2 then w = w + 1 end
        end
    end
    return b, w
end

function M:advanceTurn()
    self.turn = 3 - self.turn
    self:computeLegal()
    if self.legal_count == 0 then
        self.turn = 3 - self.turn
        self:computeLegal()
        if self.legal_count == 0 then
            self.finished = true
            self.message = nil
            self:refresh("full")
            return
        end
        self.message = _("对方无子可下，继续落子")
    end
    if not self.finished and self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self:after(0.3, function() self:computerMove() end)
    end
    self:refresh()
end

function M:onContentTap(x, y)
    if self.finished or self.busy then return end
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    if self:opt("mode") == 1 and self.turn ~= 1 then return end
    local flips = self.legal[cy * 9 + cx]
    if not flips then
        self.message = _("这里不能落子")
        return
    end
    self:apply(cx, cy, flips, self.turn)
    self.message = nil
    self:advanceTurn()
end

function M:onControl(id)
    if id == "undo" then
        if self.busy then return end
        local steps = 0
        while #self.history > 0 and steps < 2 do
            local snap = table.remove(self.history)
            self.board = snap.board
            self.turn = snap.turn
            steps = steps + 1
            if self:opt("mode") == 2 or snap.turn == 1 then break end
        end
        if steps > 0 then
            self.finished = false
            self.message = nil
            self.busy = false
            self:computeLegal()
            local last = nil
            for y = 1, 8 do
                for x = 1, 8 do
                    if self.board[y][x] ~= 0 then last = { x, y } end
                end
            end
            self.last_move = last
        end
    elseif id == "hint" then
        if (self:opt("mode") == 1 and self.turn ~= 1) then return end
        local best = self:bestMove(1)
        if best then
            self.message = string.format(_("建议下在 %s%d 列"), ("ABCDEFGH"):sub(best.x, best.x), best.y)
        end
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("悔棋"), id = "undo" }, { label = _("提示"), id = "hint" }, { label = _("重新开始"), id = "restart" } },
    }
end

--------------------------------------------------------------------------
-- computer player
--------------------------------------------------------------------------

local WEIGHTS = {
    [1] = 100, [8] = 100, [64] = 100, [57] = 100,
    [2] = -20, [7] = -20, [9] = -20, [16] = -20,
    [49] = -20, [56] = -20, [58] = -20, [63] = -20,
    [3] = 12, [6] = 12, [24] = 12, [25] = 12,
    [40] = 12, [41] = 12, [59] = 12, [62] = 12,
    [10] = 12, [15] = 12, [17] = 12, [22] = 12,
    [42] = 12, [47] = 12, [50] = 12, [55] = 12,
}

function M:moveValue(x, y, p)
    local b, w = self:score()
    local before = (p == 2) and (w - b) or (b - w)
    local idx = (y - 1) * 8 + x
    local value = (WEIGHTS[idx] or 0) + before
    -- mobility bonus
    value = value + self.legal_count * 2
    return value
end

function M:bestMove(p)
    local best, best_value
    local candidates = {}
    for key, flips in pairs(self.legal) do
        local x = key % 9
        local y = math.floor(key / 9)
        candidates[#candidates + 1] = { x = x, y = y, flips = flips }
    end
    if #candidates == 0 then return nil end
    for _, c in ipairs(candidates) do
        local value = #c.flips * 3 + (WEIGHTS[(c.y - 1) * 8 + c.x] or 0)
        if p == 2 then value = value + math.random() * 2 end
        if not best_value or value > best_value then
            best_value = value
            best = c
        end
    end
    local level = self:opt("level")
    if level == 1 then
        local pick = candidates[U.randInt(#candidates)]
        return pick
    elseif level == 3 and #candidates > 1 then
        -- one extra ply: prefer moves that leave the opponent few good replies
        local top = {}
        for _, c in ipairs(candidates) do
            local saved_board = self:copyBoard()
            local saved_turn = self.turn
            self.board[c.y][c.x] = 2
            for _, f in ipairs(c.flips) do self.board[f[2]][f[1]] = 2 end
            self.turn = 1
            self:computeLegal()
            local opp_best = 0
            for _, flips in pairs(self.legal) do
                if #flips > opp_best then opp_best = #flips end
            end
            self.board = saved_board
            self.turn = saved_turn
            top[#top + 1] = { c = c, v = #c.flips * 3 - opp_best * 2 }
        end
        table.sort(top, function(a, b) return a.v > b.v end)
        self:computeLegal()
        return top[1].c
    end
    return best
end

function M:computerMove()
    if self.finished or self._closed then return end
    local move = self:bestMove(2)
    self.busy = false
    if not move then
        self:advanceTurn()
        return
    end
    self:apply(move.x, move.y, move.flips, 2)
    self:advanceTurn()
end

function M:getStatus()
    local b, w = self:score()
    if self.finished then
        if b > w then return string.format(_("黑棋胜 %d:%d"), b, w) end
        if w > b then return string.format(_("白棋胜 %d:%d"), w, b) end
        return string.format(_("平局 %d:%d"), b, w)
    end
    local who = self.turn == 1 and _("黑棋") or _("白棋")
    local suffix = self.message and (" · " .. self.message) or ""
    if self:opt("mode") == 1 then
        who = self.turn == 1 and _("你的回合（黑棋）") or _("电脑思考中…")
    end
    return string.format(_("%s · 黑 %d : 白 %d%s"), who, b, w, suffix)
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function M:drawContent(bb, area)
    local g = U.grid(area, 8, 8)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    U.border(bb, g.x, g.y, g.w, g.h, thick)
    local radius = math.max(4, math.floor(g.cw * 0.40))
    for y = 1, 8 do
        for x = 1, 8 do
            local r = U.cell(g, x, y)
            U.border(bb, r.x, r.y, r.w, r.h, 1)
            local cx, cy = r.x + r.w / 2, r.y + r.h / 2
            local v = self.board[y][x]
            if v == 1 then
                U.disc(bb, cx, cy, radius, U.BLACK)
            elseif v == 2 then
                U.ring(bb, cx, cy, radius, math.max(2, math.floor(radius * 0.28)))
            elseif self.turn == 1 and self:opt("mode") == 1 and self.legal[y * 9 + x] then
                U.disc(bb, cx, cy, math.max(2, math.floor(radius * 0.18)), U.BLACK)
            end
            if self.last_move and self.last_move[1] == x and self.last_move[2] == y and v ~= 0 then
                U.fill(bb, cx - 2, cy - 2, 4, 4, v == 1 and U.WHITE or U.BLACK)
            end
        end
    end
end

return M
