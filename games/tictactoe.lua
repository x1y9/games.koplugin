local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "tictactoe",
    title = _("井字棋"),
    help_text = _([[
点击空格落子。

• 3×3 棋盘三子连线获胜
• 4×4 / 5×5 棋盘四子连线获胜
• 可在菜单 → 设置中切换棋盘大小与对手

电脑在 3×3 棋盘上不会犯错，在大棋盘上会优先连子与堵截。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "3×3", "4×4", "5×5" }, default = 1 },
        { id = "mode", label = _("对手"), values = { _("人机对战"), _("双人对战") }, default = 1 },
    },
}

local DIRS = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local sizes = { 3, 4, 5 }
    self.n = sizes[self:opt("size")] or 3
    self.win_len = self.n == 3 and 3 or 4
    self.board = {}
    for y = 1, self.n do
        self.board[y] = {}
        for x = 1, self.n do self.board[y][x] = 0 end
    end
    self.turn = 1
    self.winner = nil
    self.finished = false
    self.busy = false
    self.win_cells = nil
    self.wins = self:getBest("wins") or 0
    self.grid = U.grid(self.content, self.n, self.n)
end

function M:computeGrid()
    self.grid = U.grid(self.content, self.n, self.n)
end

function M:onDirection(dir)
    -- not used
end

function M:onContentTap(x, y)
    if self.finished or self.busy then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx or self.board[cy][cx] ~= 0 then return end
    self:place(cx, cy, self.turn)
end

function M:place(cx, cy, player)
    self.board[cy][cx] = player
    local cells = self:checkWin(cx, cy, player)
    if cells then
        self.winner = player
        self.win_cells = cells
        self.finished = true
        self:stopTimer()
        if self:opt("mode") == 1 and player == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        end
        self:refresh("full")
        return
    end
    if self:isFull() then
        self.finished = true
        self:refresh("full")
        return
    end
    self.turn = 3 - player
    if self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self:after(0.3, function() self:computerMove() end)
    end
    self:refresh()
end

function M:isFull()
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 0 then return false end
        end
    end
    return true
end

function M:checkWin(cx, cy, p)
    for _, d in ipairs(DIRS) do
        local cells = { { cx, cy } }
        local x, y = cx + d[1], cy + d[2]
        while x >= 1 and y >= 1 and x <= self.n and y <= self.n and self.board[y][x] == p do
            cells[#cells + 1] = { x, y }
            x, y = x + d[1], y + d[2]
        end
        x, y = cx - d[1], cy - d[2]
        while x >= 1 and y >= 1 and x <= self.n and y <= self.n and self.board[y][x] == p do
            table.insert(cells, 1, { x, y })
            x, y = x - d[1], y - d[2]
        end
        if #cells >= self.win_len then return cells end
    end
    return nil
end

--------------------------------------------------------------------------
-- computer
--------------------------------------------------------------------------

local function winnerOf(board, n, win_len)
    for y = 1, n do
        for x = 1, n do
            local p = board[y][x]
            if p ~= 0 then
                for _, d in ipairs(DIRS) do
                    local count = 1
                    local xx, yy = x + d[1], y + d[2]
                    while xx >= 1 and yy >= 1 and xx <= n and yy <= n and board[yy][xx] == p do
                        count = count + 1
                        xx, yy = xx + d[1], yy + d[2]
                    end
                    if count >= win_len then return p end
                end
            end
        end
    end
    return 0
end

function M:minimax(player, depth, alpha, beta)
    local w = winnerOf(self.board, self.n, self.win_len)
    if w == 1 then return 10 - depth end
    if w == 2 then return depth - 10 end
    if self:isFull() then return 0 end

    local best
    if player == 2 then best = -1000 else best = 1000 end
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 0 then
                self.board[y][x] = player
                local score = self:minimax(3 - player, depth + 1, alpha, beta)
                self.board[y][x] = 0
                if player == 2 then
                    if score > best then best = score end
                    if best > alpha then alpha = best end
                else
                    if score < best then best = score end
                    if best < beta then beta = best end
                end
                if beta <= alpha then return best end
            end
        end
    end
    return best
end

function M:cellScore(x, y, p)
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
        if count >= self.win_len then
            score = score + 100000
        elseif count >= self.win_len - 1 and open > 0 then
            score = score + 4000 + open * 300
        elseif count >= self.win_len - 2 and open > 1 then
            score = score + 400
        else
            score = score + count * count * 3 + open
        end
    end
    return score
end

function M:computerMove()
    if self.finished or self._closed then return end
    local move
    if self.n == 3 then
        local best = -1000
        for y = 1, 3 do
            for x = 1, 3 do
                if self.board[y][x] == 0 then
                    self.board[y][x] = 2
                    local s = self:minimax(1, 0, -1000, 1000)
                    self.board[y][x] = 0
                    if s > best then
                        best = s
                        move = { x, y }
                    end
                end
            end
        end
    else
        local best_score, best_cell
        for y = 1, self.n do
            for x = 1, self.n do
                if self.board[y][x] == 0 then
                    local atk = self:cellScore(x, y, 2)
                    local def = self:cellScore(x, y, 1)
                    local s = atk * 1.05 + def + math.random() * 3
                    if not best_score or s > best_score then
                        best_score = s
                        best_cell = { x, y }
                    end
                end
            end
        end
        move = best_cell
    end
    self.busy = false
    if move then
        self:place(move[1], move[2], 2)
    else
        self.finished = true
        self:refresh("full")
    end
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function M:drawContent(bb, area)
    self.grid = U.grid(area, self.n, self.n)
    local g = self.grid
    local thick = math.max(2, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    for i = 0, self.n do
        U.vline(bb, g.x + i * g.cw, g.y, g.h, thick)
        U.hline(bb, g.x, g.y + i * g.ch, g.w, thick)
    end

    for y = 1, self.n do
        for x = 1, self.n do
            local r = U.cell(g, x, y)
            local p = self.board[y][x]
            local inset = math.max(4, math.floor(g.cw * 0.2))
            if p == 1 then
                U.line(bb, r.x + inset, r.y + inset, r.x + r.w - inset, r.y + r.h - inset,
                    math.max(2, math.floor(g.cw * 0.09)))
                U.line(bb, r.x + r.w - inset, r.y + inset, r.x + inset, r.y + r.h - inset,
                    math.max(2, math.floor(g.cw * 0.09)))
            elseif p == 2 then
                U.ring(bb, r.x + r.w / 2, r.y + r.h / 2,
                    math.floor(math.min(r.w, r.h) / 2) - inset,
                    math.max(2, math.floor(g.cw * 0.09)))
            end
        end
    end

    if self.win_cells then
        local a = self.win_cells[1]
        local b = self.win_cells[#self.win_cells]
        local ra = U.cell(g, a[1], a[2])
        local rb = U.cell(g, b[1], b[2])
        U.line(bb, ra.x + ra.w / 2, ra.y + ra.h / 2,
            rb.x + rb.w / 2, rb.y + rb.h / 2,
            math.max(3, math.floor(g.cw * 0.12)))
    end
end

function M:getStatus()
    if self.winner then
        if self:opt("mode") == 1 then
            return self.winner == 1
                and string.format(_("你赢了！累计胜局 %d"), self.wins)
                or _("电脑获胜，点击“重新开始”再来一局")
        end
        return self.winner == 1 and _("X 方获胜！") or _("O 方获胜！")
    end
    if self.finished then return _("平局") end
    if self:opt("mode") == 1 then
        if self.turn == 1 then
            return string.format(_("你的回合（X）· 胜局 %d"), self.wins)
        end
        return _("电脑思考中…")
    end
    return self.turn == 1 and _("X 方回合") or _("O 方回合")
end

return M
