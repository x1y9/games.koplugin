local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "tetris",
    title = _("俄罗斯方块"),
    help_text = _([[
    把下落的方块拼成完整的横行，即可消除得分。

• 方向键、滑动或按钮左右移动，旋转按钮旋转
• “下落”直接把方块落到底部
• 每消 10 行速度提升一级
• 方块堆到顶部则游戏结束

首次操作后开始下落，可随时暂停。]]),
}

local SHAPES = {
    I = { "....", "XXXX", "....", "...." },
    O = { "XX", "XX" },
    T = { ".X.", "XXX", "..." },
    S = { ".XX", "XX.", "..." },
    Z = { "XX.", ".XX", "..." },
    J = { "X..", "XXX", "..." },
    L = { "..X", "XXX", "..." },
}
local KEYS = { "I", "O", "T", "S", "Z", "J", "L" }
local COLS, ROWS = 10, 20

local function matrix(rows)
    local m = {}
    for y = 1, #rows do
        m[y] = {}
        for x = 1, #rows do m[y][x] = rows[y]:sub(x, x) == "X" end
    end
    return m
end

local function rotateCW(m)
    local n = #m
    local r = {}
    for y = 1, n do
        r[y] = {}
        for x = 1, n do r[y][x] = m[n - x + 1][y] end
    end
    return r
end

local function widthOf(m)
    local lo, hi = 99, 0
    for y = 1, #m do
        for x = 1, #m do
            if m[y][x] then lo = math.min(lo, x) hi = math.max(hi, x) end
        end
    end
    return hi - lo + 1, lo
end

function M:resetGame()
    self.board = {}
    for y = 1, ROWS do
        self.board[y] = {}
        for x = 1, COLS do self.board[y][x] = false end
    end
    self.bag = {}
    self.score = 0
    self.lines = 0
    self.level = 1
    self.started = false
    self.over = false
    self.best = self:getBest("best") or 0
    self.message = nil
    self.current = nil
    self.next = self:takeFromBag()
    self:spawn()
    self.geom = nil
    self:stopTimer()
end

function M:takeFromBag()
    if #self.bag == 0 then
        self.bag = {}
        for _, k in ipairs(KEYS) do self.bag[#self.bag + 1] = k end
        U.shuffle(self.bag)
    end
    return table.remove(self.bag)
end

function M:spawn()
    local key = self.next
    self.next = self:takeFromBag()
    local m = matrix(SHAPES[key])
    local w, lo = widthOf(m)
    local ox = math.floor((COLS - w) / 2) + 2 - lo
    self.current = { key = key, m = m, x = ox, y = 0 }
    if not self:fits(m, ox, 0) then
        self.over = true
        self:stopTimer()
        self.message = _("方块堆到顶了")
        self:setBest(self.score, "best")
    end
end

function M:fits(m, ox, oy)
    for y = 1, #m do
        for x = 1, #m do
            if m[y][x] then
                local bx, by = ox + x - 1, oy + y - 1
                if bx < 1 or bx > COLS or by > ROWS then return false end
                if by >= 1 and self.board[by][bx] then return false end
            end
        end
    end
    return true
end

function M:interval()
    return math.max(0.09, 0.48 - (self.level - 1) * 0.035)
end

function M:startGame()
    if self.over or self.started then return end
    self.started = true
    self.paused = false
    self.message = nil
    self:startTimer(self:interval())
end

function M:togglePause()
    if self.over then return end
    if not self.started then self:startGame() return end
    self.paused = not self.paused
    if self.paused then self:stopTimer() else self:startTimer(self:interval()) end
    self:refreshControls()
end

function M:move(dx)
    if self.over or not self.started or self.paused then return end
    local c = self.current
    if self:fits(c.m, c.x + dx, c.y) then c.x = c.x + dx end
end

function M:rotate()
    if self.over or not self.started or self.paused then return end
    local c = self.current
    local r = rotateCW(c.m)
    for _, dx in ipairs({ 0, -1, 1, -2, 2 }) do
        if self:fits(r, c.x + dx, c.y) then
            c.m, c.x = r, c.x + dx
            return
        end
    end
end

function M:hardDrop()
    if self.over or not self.started or self.paused then return end
    local c = self.current
    while self:fits(c.m, c.x, c.y + 1) do c.y = c.y + 1 end
    self:lock()
end

function M:lock()
    local c = self.current
    local top_out = false
    for y = 1, #c.m do
        for x = 1, #c.m do
            if c.m[y][x] then
                local bx, by = c.x + x - 1, c.y + y - 1
                if by < 1 then top_out = true
                elseif by <= ROWS then self.board[by][bx] = true end
            end
        end
    end
    local cleared = 0
    local kept = {}
    for y = 1, ROWS do
        local full = true
        for x = 1, COLS do
            if not self.board[y][x] then full = false break end
        end
        if full then
            cleared = cleared + 1
        else
            kept[#kept + 1] = self.board[y]
        end
    end
    if cleared > 0 then
        while #kept < ROWS do
            local row = {}
            for x = 1, COLS do row[x] = false end
            table.insert(kept, 1, row)
        end
        self.board = kept
    end
    if cleared > 0 then
        self.score = self.score + ({ 0, 100, 300, 500, 800 })[cleared] * self.level
        self.lines = self.lines + cleared
        if self.score > self.best then
            self.best = self.score
            self:setBest(self.score, "best")
        end
        local lv = math.floor(self.lines / 10) + 1
        if lv ~= self.level then
            self.level = lv
            if self.started and not self.paused then self:startTimer(self:interval()) end
        end
        self.message = string.format(_("消除 %d 行！"), cleared)
    end
    if top_out then
        self.over = true
        self:stopTimer()
        self.message = _("游戏结束")
        self:setBest(self.score, "best")
    else
        self:spawn()
    end
end

function M:step()
    if self.over or not self.started or self.paused then return end
    local c = self.current
    if self:fits(c.m, c.x, c.y + 1) then
        c.y = c.y + 1
    else
        self:lock()
    end
end

function M:onDirection(dir)
    if not self.started or self.over then self:startGame() end
    if self.paused then self:togglePause() end
    if dir == "left" then self:move(-1)
    elseif dir == "right" then self:move(1)
    elseif dir == "down" then self:step()
    elseif dir == "up" then self:rotate() end
end

function M:onSelect()
    self:startGame()
end

function M:onContentTap(x, y)
    if self.over then
        self:newGame()
        self:startGame()
        return
    end
    if not self.geom then return end
    if not self.started then self:startGame() end
    local gx = self.geom.x + self.geom.cw * COLS / 2
    if x < gx then self:move(-1) else self:move(1) end
end

function M:onControl(id)
    if id == "left" then self:onDirection("left")
    elseif id == "right" then self:onDirection("right")
    elseif id == "rotate" then self:onDirection("up")
    elseif id == "drop" then
        if not self.started then self:startGame() end
        self:hardDrop()
    elseif id == "pause" then self:togglePause()
    elseif id == "restart" then self:newGame() end
end

function M:getControls()
    return {
        { { label = "◀", id = "left" }, { label = _("旋转"), id = "rotate" },
          { label = "▶", id = "right" }, { label = _("下落"), id = "drop" } },
        { { label = self.paused and _("继续") or _("暂停"), id = "pause" },
          { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local state = self.over and _("游戏结束") or
        ((not self.started) and _("点击棋盘开始") or (self.paused and _("已暂停") or _("进行中")))
    return string.format(_("分数 %d · 最佳 %d · 消除 %d 行 · 等级 %d · %s"),
        self.score, self.best, self.lines, self.level, state)
end

function M:drawContent(bb, area)
    local panel_w = math.min(math.floor(area.w * 0.24), U.scale(110))
    local gap = math.max(6, U.scale(8))
    local cell = math.floor(math.min((area.w - panel_w - gap) / COLS, area.h / ROWS))
    if cell < 4 then cell = 4 end
    local bw, bh = cell * COLS, cell * ROWS
    local bx = area.x + math.floor((area.w - panel_w - gap - bw) / 2)
    local by = area.y + math.floor((area.h - bh) / 2)
    self.geom = { x = bx, y = by, cw = cell, ch = cell }
    local thin = math.max(1, U.scale(1))
    U.fill(bb, bx, by, bw, bh, U.WHITE)
    for x = 1, COLS do U.vline(bb, bx + x * cell, by, bh, thin) end
    for y = 1, ROWS do U.hline(bb, bx, by + y * cell, bw, thin) end
    U.border(bb, bx - thin, by - thin, bw + thin * 2, bh + thin * 2, math.max(2, thin), U.BLACK)
    for y = 1, ROWS do
        for x = 1, COLS do
            if self.board[y][x] then
                U.fill(bb, bx + (x - 1) * cell + 1, by + (y - 1) * cell + 1, cell - 1, cell - 1, U.BLACK)
            end
        end
    end
    if self.current then
        local c = self.current
        local gy = c.y
        while self:fits(c.m, c.x, gy + 1) do gy = gy + 1 end
        for y = 1, #c.m do
            for x = 1, #c.m do
                if c.m[y][x] then
                    local gx = bx + (c.x + x - 2) * cell
                    local py = by + (gy + y - 2) * cell
                    if py >= by then
                        U.border(bb, gx + 2, py + 2, cell - 4, cell - 4, thin, U.BLACK)
                    end
                end
            end
        end
        for y = 1, #c.m do
            for x = 1, #c.m do
                if c.m[y][x] then
                    local px = bx + (c.x + x - 2) * cell
                    local py = by + (c.y + y - 2) * cell
                    if py >= by then
                        U.fill(bb, px + 1, py + 1, cell - 1, cell - 1, U.BLACK)
                    end
                end
            end
        end
    end
    local px = bx + bw + gap
    U.text(bb, self.face_small, _("下一个"), px, by, panel_w, U.scale(18), "left")
    local pm = matrix(SHAPES[self.next] or "....")
    local mini = math.max(4, math.floor(cell * 0.5))
    for y = 1, #pm do
        for x = 1, #pm do
            if pm[y][x] then
                U.fill(bb, px + (x - 1) * mini + 2, by + U.scale(22) + (y - 1) * mini + 2,
                    mini - 1, mini - 1, U.BLACK)
            end
        end
    end
    U.paragraph(bb, self.face_small,
        string.format(_("分数\n%d\n\n消除\n%d\n\n等级\n%d"), self.score, self.lines, self.level),
        px, by + U.scale(100), panel_w, U.scale(120), U.scale(4))
end

return M
