local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "maze",
    title = _("迷宫"),
    best_lower = true,
    help_text = _([[
    从左上角走到右下角。

• 方向键、滑动或点击想去的方向移动一格
• 黑色是墙，白色是通道
• “提示”会用虚线画出通往终点的路线，移动后自动清除
• 用尽量少的步数到达终点

菜单 → 设置可切换迷宫大小。]]),
    options = {
        { id = "size", label = _("大小"), values = { _("小 15×15"), _("中 21×21"), _("大 27×27") }, default = 2 },
    },
}

local SIZES = { 15, 21, 27 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local n = SIZES[self:opt("size")] or 21
    self.n = n
    self.grid = {}
    self.walls = {}
    for y = 1, n do
        self.grid[y] = {}
        self.walls[y] = {}
        for x = 1, n do
            self.walls[y][x] = true
            self.grid[y][x] = false
        end
    end
    -- depth-first carving on odd cells
    local stack = { { 1, 1 } }
    self.walls[1][1] = false
    self.grid[1][1] = true
    local dirs = { { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 } }
    while #stack > 0 do
        local cur = stack[#stack]
        local cx, cy = cur[1], cur[2]
        local candidates = {}
        for _, d in ipairs(dirs) do
            local nx, ny = cx + d[1], cy + d[2]
            if nx >= 1 and ny >= 1 and nx <= n and ny <= n and self.walls[ny][nx] then
                candidates[#candidates + 1] = { nx, ny, cx + d[1] / 2, cy + d[2] / 2 }
            end
        end
        if #candidates == 0 then
            table.remove(stack)
        else
            local c = candidates[U.randInt(#candidates)]
            self.walls[c[4]][c[3]] = false
            self.grid[c[4]][c[3]] = true
            self.walls[c[2]][c[1]] = false
            self.grid[c[2]][c[1]] = true
            stack[#stack + 1] = { c[1], c[2] }
        end
    end
    self.player = { x = 1, y = 1 }
    self.goal = { x = n, y = n }
    self.moves = 0
    self.hint_path = nil
    self.finished = false
    self.message = nil
    self.maze_grid = nil
end

function M:passable(x, y)
    return x >= 1 and y >= 1 and x <= self.n and y <= self.n and not self.walls[y][x]
end

function M:tryMove(dx, dy)
    if self.finished then return false end
    local nx, ny = self.player.x + dx, self.player.y + dy
    if not self:passable(nx, ny) then return false end
    self.player = { x = nx, y = ny }
    self.moves = self.moves + 1
    self.hint_path = nil
    if nx == self.goal.x and ny == self.goal.y then
        self.finished = true
        self.new_record = self:setBest(self.moves, "best" .. self.n)
        self.message = _("到达终点！")
        self:refresh("full")
    end
    return true
end

function M:onDirection(dir)
    local dx, dy = 0, 0
    if dir == "up" then dy = -1
    elseif dir == "down" then dy = 1
    elseif dir == "left" then dx = -1
    elseif dir == "right" then dx = 1 end
    self:tryMove(dx, dy)
end

function M:onContentTap(x, y)
    if self.finished or not self.maze_grid then return end
    local cx, cy = U.cellAt(self.maze_grid, x, y)
    if not cx then return end
    local dx, dy = cx - self.player.x, cy - self.player.y
    if math.abs(dx) >= math.abs(dy) and dx ~= 0 then
        self:tryMove(dx > 0 and 1 or -1, 0)
    elseif dy ~= 0 then
        self:tryMove(0, dy > 0 and 1 or -1)
    end
end

function M:onControl(id)
    if id == "hint" then
        self:makeHint()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:makeHint()
    local n = self.n
    local prev = {}
    local queue = { { self.player.x, self.player.y } }
    prev[self.player.y * 1000 + self.player.x] = true
    local qi = 1
    local found = false
    while qi <= #queue and not found do
        local c = queue[qi]
        qi = qi + 1
        local cx, cy = c[1], c[2]
        local nbs = { { cx + 1, cy }, { cx - 1, cy }, { cx, cy + 1 }, { cx, cy - 1 } }
        for _, nb in ipairs(nbs) do
            local key = nb[2] * 1000 + nb[1]
            if self:passable(nb[1], nb[2]) and not prev[key] then
                prev[key] = { cx, cy }
                queue[#queue + 1] = { nb[1], nb[2] }
                if nb[1] == self.goal.x and nb[2] == self.goal.y then
                    found = true
                    break
                end
            end
        end
    end
    if not found then self.hint_path = nil; return end
    local path = {}
    local cx, cy = self.goal.x, self.goal.y
    while not (cx == self.player.x and cy == self.player.y) do
        table.insert(path, 1, { cx, cy })
        local p = prev[cy * 1000 + cx]
        if not p then break end
        cx, cy = p[1], p[2]
    end
    self.hint_path = path
    self.message = string.format(_("提示：还有 %d 步"), #path)
end

function M:getControls()
    return {
        { { label = _("提示"), id = "hint" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        return string.format(_("完成！%d 步 · 最佳 %s"), self.moves, self:formatRecord("best" .. self.n))
    end
    return string.format(_("%d×%d · 步数 %d · 最佳 %s%s"), self.n, self.n, self.moves,
        self:formatRecord("best" .. self.n), self.message and (" · " .. self.message) or "")
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.maze_grid = g
    -- paint walls as one block, then carve passages
    U.fill(bb, g.x, g.y, g.w, g.h, U.BLACK)
    for y = 1, self.n do
        for x = 1, self.n do
            if self.grid[y][x] then
                U.fill(bb, g.x + (x - 1) * g.cw, g.y + (y - 1) * g.ch, g.cw, g.ch, U.WHITE)
            end
        end
    end
    local thin = math.max(1, U.scale(1))
    if self.hint_path then
        for i = 1, #self.hint_path do
            local c = self.hint_path[i]
            if i % 2 == 1 then
                local r = U.cell(g, c[1], c[2])
                U.disc(bb, r.x + r.w / 2, r.y + r.h / 2, math.max(1, math.floor(g.cw * 0.08)), U.BLACK)
            end
        end
    end
    local gr = U.cell(g, self.goal.x, self.goal.y)
    U.ring(bb, gr.x + gr.w / 2, gr.y + gr.h / 2, math.max(3, math.floor(g.cw * 0.3)),
        math.max(2, thin), U.BLACK)
    local pr = U.cell(g, self.player.x, self.player.y)
    U.disc(bb, pr.x + pr.w / 2, pr.y + pr.h / 2, math.max(3, math.floor(g.cw * 0.3)), U.BLACK)
    U.border(bb, g.x - thin, g.y - thin, g.w + thin * 2, g.h + thin * 2, thin, U.BLACK)
end

return M
