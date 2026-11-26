local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "snake",
    title = _("贪吃蛇"),
    help_text = _([[
    吃掉食物让蛇变长，不要撞墙或撞到自己。

• 方向键、滑动或下方按钮控制方向
• 也可以点击棋盘朝点击方向前进
• 首次操作后游戏开始，可随时暂停
• 分数越高越好

菜单 → 设置可调节速度。]]),
    options = {
        { id = "speed", label = _("速度"), values = { _("慢"), _("中"), _("快") }, default = 2 },
    },
}

local INTERVALS = { 0.34, 0.23, 0.15 }
local N = 18

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = N
    local cx, cy = math.floor(N / 2), math.floor(N / 2)
    self.snake = { { x = cx, y = cy }, { x = cx - 1, y = cy }, { x = cx - 2, y = cy } }
    self.dir = { x = 1, y = 0 }
    self.pending = nil
    self.food = nil
    self.score = 0
    self.started = false
    self.over = false
    self.message = nil
    self.best = self:getBest("best") or 0
    self:placeFood()
    self.grid = nil
    self:stopTimer()
end

function M:placeFood()
    local free = {}
    for y = 1, self.n do
        for x = 1, self.n do
            local used = false
            for _, s in ipairs(self.snake) do
                if s.x == x and s.y == y then used = true break end
            end
            if not used then free[#free + 1] = { x, y } end
        end
    end
    if #free == 0 then
        self.food = nil
        return
    end
    local c = free[U.randInt(#free)]
    self.food = { x = c[1], y = c[2] }
end

function M:startGame()
    if self.over or self.started then return end
    self.started = true
    self.paused = false
    self:startTimer(INTERVALS[self:opt("speed")] or INTERVALS[2])
    self.message = nil
end

function M:togglePause()
    if self.over then return end
    if not self.started then self:startGame() return end
    self.paused = not self.paused
    if self.paused then
        self:stopTimer()
    else
        self:startTimer(INTERVALS[self:opt("speed")] or INTERVALS[2])
    end
    self:refreshControls()
end

function M:setDirection(x, y)
    if self.over then return end
    self:startGame()
    if self.paused then self:togglePause() end
    local d = self.pending or self.dir
    if d.x == -x and d.y == -y then return end
    self.pending = { x = x, y = y }
end

function M:onDirection(dir)
    if dir == "up" then self:setDirection(0, -1)
    elseif dir == "down" then self:setDirection(0, 1)
    elseif dir == "left" then self:setDirection(-1, 0)
    elseif dir == "right" then self:setDirection(1, 0) end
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
    if not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    local head = self.snake[1]
    local dx, dy = cx - head.x, cy - head.y
    if math.abs(dx) >= math.abs(dy) and dx ~= 0 then
        self:setDirection(dx > 0 and 1 or -1, 0)
    elseif dy ~= 0 then
        self:setDirection(0, dy > 0 and 1 or -1)
    else
        self:startGame()
    end
end

function M:step()
    if self.over or not self.started or self.paused then return end
    if self.pending then
        self.dir = self.pending
        self.pending = nil
    end
    local head = self.snake[1]
    local nx, ny = head.x + self.dir.x, head.y + self.dir.y
    if nx < 1 or ny < 1 or nx > self.n or ny > self.n then
        self:gameOver()
        return
    end
    local eating = self.food and self.food.x == nx and self.food.y == ny
    for i, s in ipairs(self.snake) do
        if s.x == nx and s.y == ny and (i < #self.snake or eating) then
            self:gameOver()
            return
        end
    end
    table.insert(self.snake, 1, { x = nx, y = ny })
    if eating then
        self.score = self.score + 10
        if self.score > self.best then
            self.best = self.score
            self:setBest(self.score, "best")
        end
        self:placeFood()
    else
        table.remove(self.snake)
    end
end

function M:gameOver()
    self.over = true
    self:stopTimer()
    self.message = _("撞到了！点击棋盘重新开始")
    self:refresh("full")
end

function M:onControl(id)
    if id == "left" then self:setDirection(-1, 0)
    elseif id == "right" then self:setDirection(1, 0)
    elseif id == "up" then self:setDirection(0, -1)
    elseif id == "down" then self:setDirection(0, 1)
    elseif id == "pause" then
        self:togglePause()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = "◀", id = "left" }, { label = "▲", id = "up" },
          { label = "▼", id = "down" }, { label = "▶", id = "right" } },
        { { label = self.over and _("重新开始") or (self.paused and _("继续") or _("暂停")), id = "pause" },
          { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    local state
    if self.over then state = _("游戏结束")
    elseif not self.started then state = _("点击棋盘或按方向键开始")
    elseif self.paused then state = _("已暂停") else state = _("进行中") end
    return string.format(_("分数 %d · 最佳 %d · %s"), self.score, self.best, state)
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    for i = 1, self.n - 1 do
        U.vline(bb, g.x + i * g.cw, g.y, g.h, thin)
        U.hline(bb, g.x, g.y + i * g.ch, g.w, thin)
    end
    U.border(bb, g.x - thin, g.y - thin, g.w + thin * 2, g.h + thin * 2, math.max(2, thin), U.BLACK)
    if self.food then
        local r = U.cell(g, self.food.x, self.food.y)
        U.ring(bb, r.x + r.w / 2, r.y + r.h / 2, math.floor(math.min(r.w, r.h) * 0.3),
            math.max(2, math.floor(g.cw * 0.12)), U.BLACK)
        U.disc(bb, r.x + r.w / 2, r.y + r.h / 2, math.max(1, math.floor(g.cw * 0.09)), U.BLACK)
    end
    for i, s in ipairs(self.snake) do
        local r = U.cell(g, s.x, s.y)
        local pad = math.max(1, math.floor(g.cw * 0.06))
        U.fill(bb, r.x + pad, r.y + pad, r.w - pad * 2, r.h - pad * 2, U.BLACK)
        if i == 1 then
            U.fill(bb, r.x + r.w / 2 - 1, r.y + r.h / 2 - 1, 2, 2, U.WHITE)
        end
    end
end

return M
