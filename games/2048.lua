local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "2048",
    title = _("2048"),
    help_text = _([[
    滑动或按方向键合并相同数字，目标是合成 2048。

• 每次移动后会在空格中出现一个新数字
• 相同数字相撞合并，得分增加合并后的数字
• 棋盘填满且无法合并时游戏结束
• 可以撤销上一步

菜单 → 设置可切换 4×4 / 5×5 棋盘。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "4×4", "5×5" }, default = 1 },
    },
}

function M:onOptionChanged()
    self:newGame()
end

local function copyGrid(g)
    local n = {}
    for y = 1, #g do
        n[y] = {}
        for x = 1, #g do n[y][x] = g[y][x] end
    end
    return n
end

function M:resetGame()
    self.n = self:opt("size") == 1 and 4 or 5
    self.grid = {}
    for y = 1, self.n do
        self.grid[y] = {}
        for x = 1, self.n do self.grid[y][x] = 0 end
    end
    self.score = 0
    self.best = self:getBest("best") or 0
    self.history = {}
    self.over = false
    self.won = false
    self.message = nil
    self.grid_geom = nil
    self:addTile()
    self:addTile()
end

function M:addTile()
    local free = {}
    for y = 1, self.n do
        for x = 1, self.n do
            if self.grid[y][x] == 0 then free[#free + 1] = { x, y } end
        end
    end
    if #free == 0 then return end
    local c = free[U.randInt(#free)]
    self.grid[c[2]][c[1]] = math.random() < 0.9 and 2 or 4
end

function M:combine(seq)
    local values, gains = {}, 0
    local i = 1
    while i <= #seq do
        if seq[i] == 0 then
            i = i + 1
        else
            local v = seq[i]
            local j = i + 1
            while j <= #seq and seq[j] == 0 do j = j + 1 end
            if j <= #seq and seq[j] == v then
                values[#values + 1] = v * 2
                gains = gains + v * 2
                i = j + 1
            else
                values[#values + 1] = v
                i = i + 1
            end
        end
    end
    while #values < self.n do values[#values + 1] = 0 end
    return values, gains
end

function M:move(dir)
    if self.over then return end
    local old = copyGrid(self.grid)
    local old_score = self.score
    local changed, gain = false, 0
    for i = 1, self.n do
        local coords = {}
        for j = 1, self.n do
            if dir == "left" then coords[#coords + 1] = { j, i }
            elseif dir == "right" then coords[#coords + 1] = { self.n - j + 1, i }
            elseif dir == "up" then coords[#coords + 1] = { i, j }
            else coords[#coords + 1] = { i, self.n - j + 1 } end
        end
        local seq = {}
        for _, c in ipairs(coords) do seq[#seq + 1] = self.grid[c[2]][c[1]] end
        local result, g = self:combine(seq)
        gain = gain + g
        for k, c in ipairs(coords) do
            if self.grid[c[2]][c[1]] ~= result[k] then changed = true end
            self.grid[c[2]][c[1]] = result[k]
        end
    end
    if not changed then return end
    self.history[#self.history + 1] = { grid = old, score = old_score, won = self.won }
    self.score = self.score + gain
    if self.score > self.best then
        self.best = self.score
        self:setBest(self.score, "best")
    end
    self.message = nil
    self:addTile()
    if not self.won then
        for y = 1, self.n do
            for x = 1, self.n do
                if self.grid[y][x] >= 2048 then
                    self.won = true
                    self.message = _("达成 2048！可以继续挑战")
                end
            end
        end
    end
    if not self:hasMoves() then
        self.over = true
        self.message = _("没有可以移动的格子了")
        self:refresh("full")
    end
end

function M:hasMoves()
    for y = 1, self.n do
        for x = 1, self.n do
            local v = self.grid[y][x]
            if v == 0 then return true end
            if x < self.n and self.grid[y][x + 1] == v then return true end
            if y < self.n and self.grid[y + 1][x] == v then return true end
        end
    end
    return false
end

function M:onDirection(dir)
    self:move(dir)
end

function M:onContentTap(x, y)
    if not self.grid_geom or self.over then return end
    local g = self.grid_geom
    local cx = (x - g.x - g.w / 2) / (g.w / 2)
    local cy = (y - g.y - g.h / 2) / (g.h / 2)
    if math.abs(cx) > math.abs(cy) then
        self:move(cx > 0 and "right" or "left")
    else
        self:move(cy > 0 and "down" or "up")
    end
end

function M:onControl(id)
    if id == "undo" then
        local h = table.remove(self.history)
        if h then
            self.grid = h.grid
            self.score = h.score
            self.won = h.won
            self.over = false
            self.message = _("已撤销")
        end
    elseif id == "restart" then
        self:newGame()
    elseif id == "left" then self:move("left")
    elseif id == "right" then self:move("right")
    elseif id == "up" then self:move("up")
    elseif id == "down" then self:move("down") end
end

function M:getControls()
    return {
        { { label = "◀", id = "left" }, { label = "▲", id = "up" },
          { label = "▼", id = "down" }, { label = "▶", id = "right" },
          { label = _("撤销"), id = "undo" }, { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    local s = string.format(_("分数 %d · 最佳 %d · %d×%d"), self.score, self.best, self.n, self.n)
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local gap = math.max(4, U.scale(5))
    local cell = math.floor(math.min((area.w - gap * (self.n - 1)) / self.n,
        (area.h - gap * (self.n - 1)) / self.n))
    if cell < 8 then cell = 8 end
    local w = cell * self.n + gap * (self.n - 1)
    local h = w
    local gx = area.x + math.floor((area.w - w) / 2)
    local gy = area.y + math.floor((area.h - h) / 2)
    self.grid_geom = U.rect(gx, gy, w, h)
    local thin = math.max(1, U.scale(1))
    U.fill(bb, gx, gy, w, h, U.WHITE)
    for y = 1, self.n do
        for x = 1, self.n do
            local r = U.rect(gx + (x - 1) * (cell + gap), gy + (y - 1) * (cell + gap), cell, cell)
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            local v = self.grid[y][x]
            if v > 0 then
                local face = v < 1000 and self.face_big or self.face_text
                if v >= 128 then
                    U.fill(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK)
                    U.text(bb, face, v, r.x + 2, r.y + 2, r.w - 4, r.h - 4, "center", true, U.WHITE)
                else
                    U.text(bb, face, v, r.x + 2, r.y + 2, r.w - 4, r.h - 4, "center", true)
                end
            end
        end
    end
    U.border(bb, gx - thin, gy - thin, w + thin * 2, h + thin * 2, math.max(2, thin), U.BLACK)
end

return M
