local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "gomoku",
    title = _("五子棋"),
    help_text = _([[
点击棋盘交叉点落子，先连成五子者获胜。

• 黑棋先行，可在菜单 → 设置中切换 9×9 / 13×13 / 15×15
• 可选择人机对战或双人对战
• “悔棋”会退回上一手（人机模式会同时退回电脑的一手）

简单难度会随机选择较好的点，普通难度则步步紧逼。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "9×9", "13×13", "15×15" }, default = 3 },
        { id = "mode", label = _("对手"), values = { _("人机对战"), _("双人对战") }, default = 1 },
        { id = "level", label = _("难度"), values = { _("简单"), _("普通") }, default = 2 },
    },
}

local SIZES = { 9, 13, 15 }
local DIRS = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = SIZES[self:opt("size")] or 15
    self.board = {}
    for y = 1, self.n do
        self.board[y] = {}
        for x = 1, self.n do self.board[y][x] = 0 end
    end
    self.turn = 1
    self.history = {}
    self.finished = false
    self.winner = nil
    self.win_line = nil
    self.busy = false
    self.last_move = nil
    self.wins = self:getBest("wins") or 0
end

function M:checkWin(x, y, p)
    for _, d in ipairs(DIRS) do
        local cells = { { x, y } }
        local xx, yy = x + d[1], y + d[2]
        while xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == p do
            cells[#cells + 1] = { xx, yy }
            xx, yy = xx + d[1], yy + d[2]
        end
        xx, yy = x - d[1], y - d[2]
        while xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == p do
            table.insert(cells, 1, { xx, yy })
            xx, yy = xx - d[1], yy - d[2]
        end
        if #cells >= 5 then
            return { cells[1], cells[#cells] }
        end
    end
    return nil
end

function M:place(x, y, p)
    self.board[y][x] = p
    self.history[#self.history + 1] = { x, y, p }
    self.last_move = { x, y }
    local line = self:checkWin(x, y, p)
    if line then
        self.winner = p
        self.win_line = line
        self.finished = true
        self.busy = false
        if self:opt("mode") == 1 and p == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        end
        self:refresh("full")
        return true
    end
    local full = #self.history >= self.n * self.n
    if full then
        self.finished = true
        self:refresh("full")
        return true
    end
    self.turn = 3 - p
    if self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self:after(0.25, function() self:computerMove() end)
    end
    self:refresh()
    return false
end

function M:onContentTap(x, y)
    if self.finished or self.busy then return end
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx or self.board[cy][cx] ~= 0 then return end
    self:place(cx, cy, 1)
end

function M:onControl(id)
    if id == "undo" then
        if self.busy then return end
        local pops = 0
        local last_player
        while #self.history > 0 and pops < (self:opt("mode") == 1 and 2 or 1) do
            local m = table.remove(self.history)
            self.board[m[2]][m[1]] = 0
            last_player = m[3]
            pops = pops + 1
            if self:opt("mode") == 2 or m[3] == 1 then break end
        end
        if pops > 0 then
            self.finished = false
            self.winner = nil
            self.win_line = nil
            self.turn = (self:opt("mode") == 1) and 1 or (last_player or 1)
            local last = self.history[#self.history]
            self.last_move = last and { last[1], last[2] } or nil
        end
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("悔棋"), id = "undo" }, { label = _("重新开始"), id = "restart" } },
    }
end

--------------------------------------------------------------------------
-- computer player
--------------------------------------------------------------------------

function M:lineScore(x, y, p)
    local score = 0
    for _, d in ipairs(DIRS) do
        local count = 1
        local open = 0
        local xx, yy = x + d[1], y + d[2]
        while xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == p do
            count = count + 1
            xx, yy = xx + d[1], yy + d[2]
        end
        if xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == 0 then
            open = open + 1
        end
        xx, yy = x - d[1], y - d[2]
        while xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == p do
            count = count + 1
            xx, yy = xx - d[1], yy - d[2]
        end
        if xx >= 1 and yy >= 1 and xx <= self.n and yy <= self.n and self.board[yy][xx] == 0 then
            open = open + 1
        end

        if count >= 5 then
            score = score + 10000000
        elseif count == 4 then
            score = score + (open == 2 and 1000000 or (open == 1 and 120000 or 0))
        elseif count == 3 then
            score = score + (open == 2 and 60000 or (open == 1 and 6000 or 0))
        elseif count == 2 then
            score = score + (open == 2 and 1200 or (open == 1 and 120 or 0))
        else
            score = score + (open == 2 and 20 or (open == 1 and 5 or 0))
        end
    end
    return score
end

function M:computerMove()
    if self.finished or self._closed then return end
    local best_score, best_x, best_y
    local noise = self:opt("level") == 1 and 180000 or 0
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 0 then
                self.board[y][x] = 2
                local atk = self:lineScore(x, y, 2)
                self.board[y][x] = 1
                local def = self:lineScore(x, y, 1)
                self.board[y][x] = 0
                local center = 1 - (math.abs(x - (self.n + 1) / 2)
                    + math.abs(y - (self.n + 1) / 2)) / self.n
                local score = atk * 1.12 + def + center * 30
                if noise > 0 then
                    score = score + math.random() * noise
                end
                if not best_score or score > best_score then
                    best_score = score
                    best_x, best_y = x, y
                end
            end
        end
    end
    self.busy = false
    if best_x then
        self:place(best_x, best_y, 2)
    else
        self.finished = true
        self:refresh("full")
    end
end

function M:getStatus()
    if self.winner then
        if self:opt("mode") == 1 then
            if self.winner == 1 then
                return string.format(_("你赢了！黑棋五连 · 累计胜局 %d"), self.wins)
            end
            return _("电脑获胜，点击“悔棋”或“重新开始”")
        end
        return self.winner == 1 and _("黑棋五连，黑方获胜！") or _("白棋五连，白方获胜！")
    end
    if self.finished then return _("棋盘已满，平局") end
    if self:opt("mode") == 1 then
        if self.turn == 1 then
            return string.format(_("你的回合（黑棋）· 胜局 %d"), self.wins)
        end
        return _("电脑思考中…")
    end
    return self.turn == 1 and _("黑棋回合") or _("白棋回合")
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    -- board background
    U.border(bb, g.x, g.y, g.w, g.h, thick)
    for i = 1, self.n - 1 do
        local px = g.x + i * g.cw
        local py = g.y + i * g.ch
        U.vline(bb, px, g.y, g.h, 1, U.BLACK)
        U.hline(bb, g.x, py, g.w, 1, U.BLACK)
    end
    -- star points
    local stars = self.n == 15 and { 4, 8, 12 } or (self.n == 13 and { 4, 7, 10 } or { 3, 5, 7 })
    for _, sx in ipairs(stars) do
        for _, sy in ipairs(stars) do
            U.disc(bb, g.x + (sx - 0.5) * g.cw, g.y + (sy - 0.5) * g.ch,
                math.max(2, math.floor(g.cw * 0.08)), U.BLACK)
        end
    end
    local radius = math.max(4, math.floor(g.cw * 0.42))
    for y = 1, self.n do
        for x = 1, self.n do
            local v = self.board[y][x]
            if v ~= 0 then
                local cx = g.x + (x - 0.5) * g.cw
                local cy = g.y + (y - 0.5) * g.ch
                if v == 1 then
                    U.disc(bb, cx, cy, radius, U.BLACK)
                else
                    U.ring(bb, cx, cy, radius, math.max(2, math.floor(radius * 0.28)))
                end
                if self.last_move and self.last_move[1] == x and self.last_move[2] == y then
                    U.disc(bb, cx, cy, math.max(2, math.floor(radius * 0.22)),
                        v == 1 and U.WHITE or U.BLACK)
                end
            end
        end
    end
    if self.win_line then
        local a, b = self.win_line[1], self.win_line[2]
        U.line(bb,
            g.x + (a[1] - 0.5) * g.cw, g.y + (a[2] - 0.5) * g.ch,
            g.x + (b[1] - 0.5) * g.cw, g.y + (b[2] - 0.5) * g.ch,
            math.max(2, math.floor(g.cw * 0.1)))
    end
end

return M
