local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "sokoban",
    title = _("推箱子"),
    best_lower = true,
    help_text = _([[
    把每个箱子推到目标点上。

• 方向键、滑动或点击相邻格子移动工人
• 点击远处格子会朝该方向走一步
• 只能推箱子，不能拉；一次只能推一个
• 撤销可以回退每一步
• 全部箱子到达目标点即过关

菜单 → 设置可以选关，过关后也可以点“下一关”。]]),
    options = {
        { id = "level", label = _("关卡"), values = { _("第 1 关"), _("第 2 关"), _("第 3 关"), _("第 4 关"), _("第 5 关"), _("第 6 关") }, default = 1 },
    },
}

local LEVELS = {
    {
        "#######",
        "#     #",
        "# @$. #",
        "#     #",
        "#######",
    },
    {
        "#########",
        "#       #",
        "# @$ .  #",
        "#       #",
        "#  $ .  #",
        "#       #",
        "#########",
    },
    {
        "########",
        "#      #",
        "#  @   #",
        "#  $   #",
        "#  .   #",
        "#      #",
        "########",
    },
    {
        "#########",
        "#   #   #",
        "# @ $ . #",
        "#   #   #",
        "#   #   #",
        "#   #   #",
        "#########",
    },
    {
        "##########",
        "#        #",
        "# @$ .   #",
        "#        #",
        "#  $ .   #",
        "#        #",
        "#   $  . #",
        "#        #",
        "##########",
    },
    {
        "#########",
        "#       #",
        "#  $ .  #",
        "#   #   #",
        "#  @    #",
        "#  $ .  #",
        "#########",
    },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local lines = LEVELS[self:opt("level")] or LEVELS[1]
    self.rows = #lines
    self.cols = 1
    for _, line in ipairs(lines) do
        if #line > self.cols then self.cols = #line end
    end
    self.walls = {}
    self.goals = {}
    self.boxes = {}
    self.player = { x = 1, y = 1 }
    for y = 1, self.rows do
        self.walls[y] = {}
        self.goals[y] = {}
        for x = 1, self.cols do
            self.walls[y][x] = false
            self.goals[y][x] = false
        end
        local line = lines[y]
        for x = 1, #line do
            local ch = line:sub(x, x)
            if ch == "#" then
                self.walls[y][x] = true
            elseif ch == "." or ch == "*" or ch == "+" then
                self.goals[y][x] = true
            end
            if ch == "$" or ch == "*" then
                self.boxes[y * 100 + x] = true
            elseif ch == "@" or ch == "+" then
                self.player = { x = x, y = y }
            end
        end
    end
    self.moves = 0
    self.history = {}
    self.finished = false
    self.message = nil
    self.grid = nil
end

function M:isWall(x, y)
    if x < 1 or y < 1 or x > self.cols or y > self.rows then return true end
    return self.walls[y][x]
end

function M:boxAt(x, y)
    return self.boxes[y * 100 + x] == true
end

function M:saveState()
    local boxes = {}
    for k in pairs(self.boxes) do boxes[k] = true end
    self.history[#self.history + 1] = {
        boxes = boxes,
        player = { x = self.player.x, y = self.player.y },
        moves = self.moves,
    }
end

function M:tryMove(dx, dy)
    if self.finished then return false end
    local nx, ny = self.player.x + dx, self.player.y + dy
    if self:isWall(nx, ny) then return false end
    if self:boxAt(nx, ny) then
        local bx, by = nx + dx, ny + dy
        if self:isWall(bx, by) or self:boxAt(bx, by) then return false end
        self:saveState()
        self.boxes[ny * 100 + nx] = nil
        self.boxes[by * 100 + bx] = true
        self.player = { x = nx, y = ny }
    else
        self:saveState()
        self.player = { x = nx, y = ny }
    end
    self.moves = self.moves + 1
    self:checkWin()
    return true
end

function M:checkWin()
    for y = 1, self.rows do
        for x = 1, self.cols do
            if self.goals[y][x] and not self:boxAt(x, y) then return false end
        end
    end
    self.finished = true
    self.message = _("过关！")
    local key = "best" .. self:opt("level")
    self.new_record = self:setBest(self.moves, key)
    self:refresh("full")
    return true
end

function M:onDirection(dir)
    local dx, dy = 0, 0
    if dir == "up" then dy = -1
    elseif dir == "down" then dy = 1
    elseif dir == "left" then dx = -1
    elseif dir == "right" then dx = 1 end
    if dx ~= 0 or dy ~= 0 then self:tryMove(dx, dy) end
end

function M:onContentTap(x, y)
    if not self.grid or self.finished then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    local dx, dy = cx - self.player.x, cy - self.player.y
    if math.abs(dx) <= 1 and math.abs(dy) <= 1 and (dx ~= 0 or dy ~= 0) then
        self:tryMove(dx, dy)
    elseif math.abs(dx) > math.abs(dy) then
        self:tryMove(dx > 0 and 1 or -1, 0)
    elseif dy ~= 0 then
        self:tryMove(0, dy > 0 and 1 or -1)
    end
end

function M:onControl(id)
    if id == "undo" then
        local st = table.remove(self.history)
        if st then
            self.boxes = {}
            for k in pairs(st.boxes) do self.boxes[k] = true end
            self.player = st.player
            self.moves = st.moves
            self.finished = false
            self.message = nil
        end
    elseif id == "restart" then
        self:newGame()
    elseif id == "next" then
        self:setLevel((self:opt("level") % #LEVELS) + 1)
    end
end

function M:setLevel(n)
    self.opts["level"] = n
    G_reader_settings:saveSetting(self:_optionKey("level"), n)
    self:newGame()
end

function M:getControls()
    return {
        { { label = _("撤销"), id = "undo", disabled = self.history and #self.history == 0 }, { label = _("重玩"), id = "restart" }, { label = _("下一关"), id = "next" } },
    }
end

function M:getStatus()
    if self.finished then
        local key = "best" .. self:opt("level")
        return string.format(_("%s 步数 %d · 最佳 %s"), _("过关！"), self.moves, self:formatRecord(key))
    end
    local key = "best" .. self:opt("level")
    return string.format(_("第 %d 关 · 步数 %d · 最佳 %s"),
        self:opt("level"), self.moves, self:formatRecord(key))
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.cols, self.rows)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    for y = 1, self.rows do
        for x = 1, self.cols do
            local r = U.cell(g, x, y)
            if self.walls[y][x] then
                U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
            else
                U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
                U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
                if self.goals[y][x] then
                    local d = math.max(2, math.floor(r.w * 0.16))
                    U.ring(bb, r.x + r.w / 2, r.y + r.h / 2, d, thin, U.BLACK)
                end
            end
        end
    end
    for y = 1, self.rows do
        for x = 1, self.cols do
            if self:boxAt(x, y) then
                local r = U.cell(g, x, y)
                local pad = math.max(2, math.floor(r.w * 0.12))
                U.fill(bb, r.x + pad, r.y + pad, r.w - pad * 2, r.h - pad * 2, U.WHITE)
                U.border(bb, r.x + pad, r.y + pad, r.w - pad * 2, r.h - pad * 2, thick, U.BLACK)
                if self.goals[y][x] then
                    U.disc(bb, r.x + r.w / 2, r.y + r.h / 2, math.max(2, r.w * 0.16), U.BLACK)
                else
                    U.line(bb, r.x + pad + 3, r.y + pad + 3,
                        r.x + r.w - pad - 4, r.y + r.h - pad - 4, thin)
                end
            end
        end
    end
    local p = self.player
    local pr = U.cell(g, p.x, p.y)
    U.disc(bb, pr.x + pr.w / 2, pr.y + pr.h / 2, math.max(3, math.floor(pr.w * 0.3)), U.BLACK)
    if self.goals[p.y][p.x] then
        U.ring(bb, pr.x + pr.w / 2, pr.y + pr.h / 2, math.max(2, math.floor(pr.w * 0.14)), thin, U.WHITE)
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick)
end

return M
