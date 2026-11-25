local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "connect4",
    title = _("四子棋"),
    help_text = _([[
点击任意一列，棋子会落在该列最下面。

• 横、竖、斜任意方向先连成四子者获胜
• 黑棋先行（你执黑）
• “悔棋”会同时退回电脑的一手

电脑会提前计算四步，想赢它可不容易。]]),
}

local COLS, ROWS = 7, 6

function M:resetGame()
    self.board = {}
    for r = 1, ROWS do
        self.board[r] = {}
        for c = 1, COLS do self.board[r][c] = 0 end
    end
    self.turn = 1
    self.history = {}
    self.finished = false
    self.winner = nil
    self.busy = false
    self.last_move = nil
    self.wins = self:getBest("wins") or 0
end

function M:dropRow(col)
    for r = 1, ROWS do
        if self.board[r][col] == 0 then return r end
    end
    return nil
end

function M:checkWinAt(cx, cy, p)
    local dirs = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }
    for _, d in ipairs(dirs) do
        local count = 1
        for s = 1, 3 do
            local x, y = cx + d[1] * s, cy + d[2] * s
            if x < 1 or y < 1 or x > COLS or y > ROWS or self.board[y][x] ~= p then break end
            count = count + 1
        end
        for s = 1, 3 do
            local x, y = cx - d[1] * s, cy - d[2] * s
            if x < 1 or y < 1 or x > COLS or y > ROWS or self.board[y][x] ~= p then break end
            count = count + 1
        end
        if count >= 4 then return true end
    end
    return false
end

function M:place(col, p)
    local row = self:dropRow(col)
    if not row then return false end
    self.board[row][col] = p
    self.history[#self.history + 1] = { col = col, p = p }
    self.last_move = { col, row }
    if self:checkWinAt(col, row, p) then
        self.winner = p
        self.finished = true
        if p == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        end
        self:refresh("full")
        return true
    end
    local full = true
    for c = 1, COLS do
        if self.board[ROWS][c] == 0 then full = false break end
    end
    if full then
        self.finished = true
        self:refresh("full")
        return true
    end
    self.turn = 3 - p
    if self.turn == 2 then
        self.busy = true
        self:after(0.35, function() self:computerMove() end)
    end
    self:refresh()
    return false
end

function M:onContentTap(x, y)
    if self.finished or self.busy then return end
    local g = self.grid_rect
    if not g then return end
    local cx = U.cellAt(g, x, y)
    if not cx then return end
    if self.board[ROWS][cx] ~= 0 then
        self.message = _("这一列已经满了")
        return
    end
    self.message = nil
    self:place(cx, 1)
end

function M:onControl(id)
    if id == "undo" then
        if self.busy then return end
        local pops = 0
        while #self.history > 0 and pops < 2 do
            local m = table.remove(self.history)
            local row = self:dropRow(m.col)
            if not row then row = ROWS else row = row - 1 end
            if row >= 1 then self.board[row][m.col] = 0 end
            pops = pops + 1
            if m.p == 1 then break end
        end
        if pops > 0 then
            self.finished = false
            self.winner = nil
            self.turn = 1
            self.last_move = nil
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

function M:evaluate(p)
    local score = 0
    local function win4(cells)
        local mine, theirs, empty = 0, 0, 0
        for _, cell in ipairs(cells) do
            local v = self.board[cell[2]][cell[1]]
            if v == p then mine = mine + 1
            elseif v == 3 - p then theirs = theirs + 1
            else empty = empty + 1 end
        end
        if mine == 4 then return 100000 end
        if theirs == 4 then return -100000 end
        if mine == 3 and empty == 1 then return 500 end
        if mine == 2 and empty == 2 then return 30 end
        if theirs == 3 and empty == 1 then return -600 end
        if theirs == 2 and empty == 2 then return -35 end
        return 0
    end
    for r = 1, ROWS do
        for c = 1, COLS do
            if c <= COLS - 3 then
                score = score + win4({ { c, r }, { c + 1, r }, { c + 2, r }, { c + 3, r } })
            end
            if r <= ROWS - 3 then
                score = score + win4({ { c, r }, { c, r + 1 }, { c, r + 2 }, { c, r + 3 } })
            end
            if c <= COLS - 3 and r <= ROWS - 3 then
                score = score + win4({ { c, r }, { c + 1, r + 1 }, { c + 2, r + 2 }, { c + 3, r + 3 } })
            end
            if c <= COLS - 3 and r >= 4 then
                score = score + win4({ { c, r }, { c + 1, r - 1 }, { c + 2, r - 2 }, { c + 3, r - 3 } })
            end
        end
    end
    return score
end

function M:minimax(depth, alpha, beta, p)
    local best = (p == 2) and -1000000 or 1000000
    local any = false
    local cols = { 4, 3, 5, 2, 6, 1, 7 }
    for _, c in ipairs(cols) do
        local row = self:dropRow(c)
        if row then
            any = true
            self.board[row][c] = p
            local score
            if self:checkWinAt(c, row, p) then
                score = (p == 2) and (100000 + depth) or (-100000 - depth)
            elseif depth <= 0 then
                score = self:evaluate(2)
            else
                score = self:minimax(depth - 1, alpha, beta, 3 - p)
            end
            self.board[row][c] = 0
            if p == 2 then
                if score > best then best = score end
                if best > alpha then alpha = best end
            else
                if score < best then best = score end
                if best < beta then beta = best end
            end
            if alpha >= beta then break end
        end
    end
    if not any then return self:evaluate(2) end
    return best
end

function M:computerMove()
    if self.finished or self._closed then return end
    local best_col, best_score
    for c = 1, COLS do
        if not self.board[ROWS][c] or self.board[ROWS][c] == 0 then
            local row = self:dropRow(c)
            self.board[row][c] = 2
            local score = self:minimax(3, -1000000, 1000000, 1)
            self.board[row][c] = 0
            if not best_score or score > best_score then
                best_score = score
                best_col = c
            end
        end
    end
    self.busy = false
    if best_col then
        self:place(best_col, 2)
    end
end

function M:getStatus()
    if self.winner then
        return self.winner == 1
            and string.format(_("你赢了！累计胜局 %d"), self.wins)
            or _("电脑获胜，试试悔棋或重新开始")
    end
    if self.finished then return _("棋盘已满，平局") end
    local suffix = self.message and (" · " .. self.message) or ""
    if self.busy then return _("电脑思考中…") end
    return string.format(_("你的回合（黑棋）· 胜局 %d%s"), self.wins, suffix)
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function M:drawContent(bb, area)
    local g = U.grid(area, COLS, ROWS)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    U.border(bb, g.x, g.y, g.w, g.h, thick)
    local radius = math.max(4, math.floor(g.cw * 0.40))
    for r = 1, ROWS do
        local disp = ROWS - r + 1
        for c = 1, COLS do
            local cell = U.cell(g, c, disp)
            local cx, cy = cell.x + cell.w / 2, cell.y + cell.h / 2
            local v = self.board[r][c]
            if v == 1 then
                U.disc(bb, cx, cy, radius, U.BLACK)
            elseif v == 2 then
                U.ring(bb, cx, cy, radius, math.max(2, math.floor(radius * 0.3)))
            else
                U.ring(bb, cx, cy, radius, 1)
            end
            if self.last_move and self.last_move[1] == c and self.last_move[2] == r and v ~= 0 then
                U.fill(bb, cx - 2, cy - 2, 4, 4, v == 1 and U.WHITE or U.BLACK)
            end
        end
    end
end

return M
