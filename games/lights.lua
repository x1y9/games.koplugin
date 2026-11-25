local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "lights",
    title = _("点灯游戏"),
    help_text = _([[
点击任意灯，它和上下左右相邻的灯会一起改变状态。

目标：把所有灯都点亮。

• 菜单 → 设置可切换 4×4 / 5×5 / 6×6
• “提示”会算出当前局面的一步最优解
• 步数越少越好，记录保存在本机]]),
    best_lower = true,
    options = {
        { id = "size", label = _("棋盘"), values = { "4×4", "5×5", "6×6" }, default = 2 },
    },
}

local NAMES = { 4, 5, 6 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = NAMES[self:opt("size")] or 5
    self.grid = {}
    self.moves = 0
    self.finished = false
    self.hint_cell = nil
    for y = 1, self.n do
        self.grid[y] = {}
        for x = 1, self.n do self.grid[y][x] = 1 end
    end
    -- Start from the solved (all on) board and scramble it with real moves,
    -- which guarantees the puzzle is solvable.
    local presses = U.randInt(self.n * 2, self.n * 3)
    for _ = 1, presses do
        local x, y = U.randInt(self.n), U.randInt(self.n)
        self:toggle(x, y)
    end
    if self:isSolved() then
        self:toggle(1, 1)
    end
    self.best = self:getBest()
end

function M:toggle(x, y)
    local cells = {
        { x, y }, { x - 1, y }, { x + 1, y }, { x, y - 1 }, { x, y + 1 },
    }
    for _, c in ipairs(cells) do
        local cx, cy = c[1], c[2]
        if cx >= 1 and cy >= 1 and cx <= self.n and cy <= self.n then
            self.grid[cy][cx] = 1 - self.grid[cy][cx]
        end
    end
end

function M:isSolved()
    for y = 1, self.n do
        for x = 1, self.n do
            if self.grid[y][x] ~= 1 then return false end
        end
    end
    return true
end

function M:onContentTap(x, y)
    if self.finished then return end
    local cx, cy = U.cellAt(self.grid_rect or U.grid(self.content, self.n, self.n), x, y)
    if not cx then return end
    self.hint_cell = nil
    self:toggle(cx, cy)
    self.moves = self.moves + 1
    if self:isSolved() then
        self.finished = true
        if self:setBest(self.moves) then
            self.message = _("新纪录！")
        end
        self:refresh("full")
    end
end

--------------------------------------------------------------------------
-- solver: chase the lights (works for every size up to 6x6)
--------------------------------------------------------------------------

function M:solve()
    local n = self.n
    local best_presses, best_count
    for mask = 0, 2 ^ n - 1 do
        local press = {}
        local count = 0
        for y = 1, n do
            press[y] = {}
            for x = 1, n do press[y][x] = false end
        end
        for x = 1, n do
            if math.floor(mask / 2 ^ (x - 1)) % 2 == 1 then
                press[1][x] = true
                count = count + 1
            end
        end
        -- chase
        for y = 1, n - 1 do
            for x = 1, n do
                local lit = self.grid[y][x]
                if press[y][x] then lit = 1 - lit end
                if x > 1 and press[y][x - 1] then lit = 1 - lit end
                if x < n and press[y][x + 1] then lit = 1 - lit end
                if y > 1 and press[y - 1][x] then lit = 1 - lit end
                if lit == 0 then
                    press[y + 1][x] = true
                    count = count + 1
                end
            end
        end
        -- verify last row
        local ok = true
        for x = 1, n do
            local lit = self.grid[n][x]
            if press[n][x] then lit = 1 - lit end
            if x > 1 and press[n][x - 1] then lit = 1 - lit end
            if x < n and press[n][x + 1] then lit = 1 - lit end
            if press[n - 1][x] then lit = 1 - lit end
            if lit ~= 1 then ok = false break end
        end
        if ok and (not best_count or count < best_count) then
            best_count = count
            best_presses = press
        end
    end
    return best_presses, best_count
end

function M:showHint()
    if self.finished then return end
    local press = self:solve()
    if not press then
        self.message = _("当前局面无解，请重新开始")
        return
    end
    for y = 1, self.n do
        for x = 1, self.n do
            if press[y][x] then
                self.hint_cell = { x, y }
                self.message = _("提示：点击闪烁的灯")
                return
            end
        end
    end
end

function M:onControl(id)
    if id == "hint" then
        self:showHint()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("提示"), id = "hint" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local best = self.best and string.format(_("· 最佳 %d 步"), self.best) or ""
    if self.finished then
        return string.format(_("全部点亮！用了 %d 步 %s"), self.moves, best)
    end
    return string.format(_("步数 %d %s%s"), self.moves, best,
        self.message and (" · " .. self.message) or "")
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick)
    for i = 0, self.n do
        U.vline(bb, g.x + i * g.cw, g.y, g.h, thick)
        U.hline(bb, g.x, g.y + i * g.ch, g.w, thick)
    end
    local radius = math.floor(g.cw * 0.30)
    for y = 1, self.n do
        for x = 1, self.n do
            local r = U.cell(g, x, y)
            local cx, cy = r.x + r.w / 2, r.y + r.h / 2
            if self.grid[y][x] == 1 then
                -- lit bulb
                U.disc(bb, cx, cy, radius, U.BLACK)
                -- rays
                local rr = math.floor(g.cw * 0.42)
                local ray = math.max(2, math.floor(g.cw * 0.05))
                U.fill(bb, cx - ray / 2, cy - rr, ray, math.max(2, radius - 2), U.BLACK)
                U.fill(bb, cx - ray / 2, cy + radius, ray, math.max(2, rr - radius), U.BLACK)
                U.fill(bb, cx - rr, cy - ray / 2, math.max(2, radius - 2), ray, U.BLACK)
                U.fill(bb, cx + radius, cy - ray / 2, math.max(2, rr - radius), ray, U.BLACK)
            else
                U.ring(bb, cx, cy, radius, math.max(2, math.floor(g.cw * 0.06)))
            end
            if self.hint_cell and self.hint_cell[1] == x and self.hint_cell[2] == y then
                U.border(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, thick)
            end
        end
    end
end

return M
