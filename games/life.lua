local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "life",
    title = _("生命游戏"),
    help_text = _([[
    康威生命游戏：每个格子按邻居数量一代代演化。

• 活细胞有 2 或 3 个邻居时存活，否则死亡
• 死细胞恰好有 3 个邻居时诞生新细胞
• 点击格子切换生死，长按也可以切换
• “运行”连续演化；“单步”只演算一代

菜单 → 设置可切换棋盘大小与演化速度。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "20×20", "30×30", "40×40" }, default = 2 },
        { id = "speed", label = _("速度"), values = { _("慢"), _("中"), _("快") }, default = 2 },
    },
}

local INTERVALS = { 0.35, 0.18, 0.09 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = ({ 20, 30, 40 })[self:opt("size")] or 30
    self.cells = {}
    self.next_cells = {}
    for y = 1, self.n do
        self.cells[y] = {}
        self.next_cells[y] = {}
        for x = 1, self.n do
            self.cells[y][x] = math.random() < 0.28 and 1 or 0
            self.next_cells[y][x] = 0
        end
    end
    self.generation = 0
    self.running = false
    self.grid = nil
    self:stopTimer()
end

function M:alive()
    local count = 0
    for y = 1, self.n do
        for x = 1, self.n do
            if self.cells[y][x] == 1 then count = count + 1 end
        end
    end
    return count
end

function M:step()
    local n = self.n
    for y = 1, n do
        for x = 1, n do
            local count = 0
            for dy = -1, 1 do
                for dx = -1, 1 do
                    if dx ~= 0 or dy ~= 0 then
                        local nx = ((x + dx - 1) % n) + 1
                        local ny = ((y + dy - 1) % n) + 1
                        count = count + self.cells[ny][nx]
                    end
                end
            end
            local v = self.cells[y][x]
            if v == 1 then
                self.next_cells[y][x] = (count == 2 or count == 3) and 1 or 0
            else
                self.next_cells[y][x] = count == 3 and 1 or 0
            end
        end
    end
    self.cells, self.next_cells = self.next_cells, self.cells
    self.generation = self.generation + 1
end

function M:toggle(x, y)
    if x < 1 or y < 1 or x > self.n or y > self.n then return end
    self.cells[y][x] = self.cells[y][x] == 1 and 0 or 1
end

function M:cellAtPoint(x, y)
    if not self.grid then return end
    return U.cellAt(self.grid, x, y)
end

function M:onContentTap(x, y)
    local cx, cy = self:cellAtPoint(x, y)
    if cx then self:toggle(cx, cy) end
end

function M:onContentHold(x, y)
    local cx, cy = self:cellAtPoint(x, y)
    if cx then self:toggle(cx, cy) end
end

function M:toggleRun()
    self.running = not self.running
    if self.running then
        self:startTimer(INTERVALS[self:opt("speed")] or INTERVALS[2])
    else
        self:stopTimer()
    end
    self:refreshControls()
end

function M:onControl(id)
    if id == "run" then
        self:toggleRun()
    elseif id == "step" then
        if self.running then self:stopTimer() self.running = false end
        self:step()
    elseif id == "random" then
        if self.running then self:stopTimer() self.running = false end
        for y = 1, self.n do
            for x = 1, self.n do
                self.cells[y][x] = math.random() < 0.28 and 1 or 0
            end
        end
        self.generation = 0
    elseif id == "clear" then
        if self.running then self:stopTimer() self.running = false end
        for y = 1, self.n do
            for x = 1, self.n do self.cells[y][x] = 0 end
        end
        self.generation = 0
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = self.running and _("暂停") or _("运行"), id = "run" },
          { label = _("单步"), id = "step" }, { label = _("随机"), id = "random" },
          { label = _("清空"), id = "clear" }, { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    return string.format(_("%d×%d · 第 %d 代 · 存活 %d · %s"),
        self.n, self.n, self.generation, self:alive(),
        self.running and _("演化中") or _("已暂停"))
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    for y = 1, self.n do
        for x = 1, self.n do
            if self.cells[y][x] == 1 then
                local r = U.cell(g, x, y)
                U.fill(bb, r.x + 1, r.y + 1, r.w - 1, r.h - 1, U.BLACK)
            end
        end
    end
    for i = 1, self.n - 1 do
        U.vline(bb, g.x + i * g.cw, g.y, g.h, thin)
        U.hline(bb, g.x, g.y + i * g.ch, g.w, thin)
    end
    U.border(bb, g.x - thin, g.y - thin, g.w + thin * 2, g.h + thin * 2, math.max(2, thin), U.BLACK)
end

return M
