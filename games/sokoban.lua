local Base = require("games/lib/base")
local U = require("games/lib/util")
local ButtonDialog = require("ui/widget/buttondialog")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local M = Base:extend{
    name = "sokoban",
    title = _("推箱子"),
    best_lower = true,
    help_text = _([[
    把每个箱子推到目标点上。

• 方向键、滑动，或点击工人旁边的格子移动
• 点击远处的格子，会朝那个方向走一步
• 只能推箱子，不能拉；一次只能推一个
• 撤销可以回退每一步
• 全部箱子到达目标点即过关

图标说明：
• 砖墙 = 墙壁
• 方框打叉 = 箱子
• 菱形准星 = 目标点
• 反色箱子 = 已经放好的箱子

菜单 → 选择关卡可以跳关。共 20 关，从入门到挑战。]]),
}

-- 关卡来自 David W. Skinner 的 Microban 系列（已挑选并按难度排序）。
local LEVELS = {
    {
        "####",
        "# .#",
        "#  ###",
        "#*@  #",
        "#  $ #",
        "#  ###",
        "####",
    },
    {
        "######",
        "#    #",
        "# #@ #",
        "# $* #",
        "# .* #",
        "#    #",
        "######",
    },
    {
        " #######",
        " #     #",
        " # .$. #",
        "## $@$ #",
        "#  .$. #",
        "#      #",
        "########",
    },
    {
        "#######",
        "#     #",
        "# .$. #",
        "# $.$ #",
        "# .$. #",
        "# $.$ #",
        "#  @  #",
        "#######",
    },
    {
        "#####",
        "# @ #",
        "#...#",
        "#$$$##",
        "#    #",
        "#    #",
        "######",
    },
    {
        " ####",
        " #  ###",
        " # $$ #",
        "##... #",
        "#  @$ #",
        "#   ###",
        "#####",
    },
    {
        "#######",
        "#  *  #",
        "#     #",
        "## # ##",
        " #$@.#",
        " #   #",
        " #####",
    },
    {
        " #####",
        " #   #",
        "##   ##",
        "# $$$ #",
        "# .+. #",
        "#######",
    },
    {
        "  ####",
        "###  ####",
        "#       #",
        "#@$***. #",
        "#       #",
        "#########",
    },
    {
        " ######",
        "##    #",
        "#  ## #",
        "# # $ #",
        "#  * .#",
        "## #@##",
        " #   #",
        " #####",
    },
    {
        "######",
        "#... #",
        "#  $ #",
        "# #$##",
        "#  $ #",
        "#  @ #",
        "######",
    },
    {
        "####",
        "#  ###",
        "#    ###",
        "#  $*@ #",
        "### .# #",
        "  #    #",
        "  ######",
    },
    {
        " ########",
        " #  @   #",
        " # $  $ #",
        "### ## ###",
        "#  $..$  #",
        "#   ..   #",
        "##########",
    },
    {
        "######",
        "# @  #",
        "# $# #",
        "# $  #",
        "# $ ##",
        "### ####",
        " #  #  #",
        " #...  #",
        " #     #",
        " #######",
    },
    {
        "  #######",
        "###     #",
        "# $ $   #",
        "# ### #####",
        "# @ . .   #",
        "#   ###   #",
        "##### #####",
    },
    {
        "###########",
        "#     #   ###",
        "# $@$ # .  .#",
        "# ## ### ## #",
        "# #       # #",
        "# #   #   # #",
        "# ######### #",
        "#           #",
        "#############",
    },
    {
        " #########",
        " #       #",
        "##@##### #",
        "#  #   # #",
        "#  #   $.#",
        "#  ##$##.#",
        "##$##  #.#",
        "#   $  #.#",
        "#   #  ###",
        "########",
    },
    {
        "   ##########",
        "####    ##  #",
        "#  $$$....$@#",
        "#      ###  #",
        "#   #### ####",
        "#####",
    },
    {
        " #######",
        "##     ##",
        "#  $ $  #",
        "# $ $ $ #",
        "## ### ####",
        " #@  .....#",
        " ##     ###",
        "  #######",
    },
    {
        " #### ####",
        "##  ###  ##",
        "#   # #   #",
        "#  *. .*  #",
        "###$   $###",
        " #   @   #",
        "###$   $###",
        "#  *. .*  #",
        "#   # #   #",
        "##  ###  ##",
        " #### ####",
    },
}

local function levelKey(n)
    -- A fresh key space so old (much easier) records do not leak into v2.
    return "v2_best_" .. n
end

function M:onInit()
    local n = tonumber(G_reader_settings:readSetting(self:_optionKey("level")))
    if not n or n < 1 or n > #LEVELS then n = 1 end
    self.opts = self.opts or {}
    self.opts.level = n
    -- Refresh button states for the restored level.
    self:updateLayout()
end

function M:setLevel(n)
    if n < 1 then n = 1 end
    if n > #LEVELS then n = #LEVELS end
    self.opts.level = n
    G_reader_settings:saveSetting(self:_optionKey("level"), n)
    self:updateLayout()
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
    self.goal_count = 0
    self.box_count = 0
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
                self.goal_count = self.goal_count + 1
            end
            if ch == "$" or ch == "*" then
                self.boxes[y * 100 + x] = true
                self.box_count = self.box_count + 1
            elseif ch == "@" or ch == "+" then
                self.player = { x = x, y = y }
            end
        end
    end

    -- Everything reachable from the worker (ignoring boxes) is playable floor.
    -- Cells outside the walls get a light dither so shaped levels read better.
    self.inside = {}
    for y = 1, self.rows do
        self.inside[y] = {}
    end
    local queue = { { self.player.x, self.player.y } }
    self.inside[self.player.y][self.player.x] = true
    local head = 1
    while head <= #queue do
        local cx, cy = queue[head][1], queue[head][2]
        head = head + 1
        local neighbors = { { cx + 1, cy }, { cx - 1, cy }, { cx, cy + 1 }, { cx, cy - 1 } }
        for _, cell in ipairs(neighbors) do
            local nx, ny = cell[1], cell[2]
            if nx >= 1 and ny >= 1 and nx <= self.cols and ny <= self.rows
                and not self.walls[ny][nx] and not self.inside[ny][nx] then
                self.inside[ny][nx] = true
                queue[#queue + 1] = { nx, ny }
            end
        end
    end

    self.moves = 0
    self.history = {}
    self.finished = false
    self.new_record = false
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

function M:boxesOnGoals()
    local n = 0
    for y = 1, self.rows do
        for x = 1, self.cols do
            if self.goals[y][x] and self:boxAt(x, y) then n = n + 1 end
        end
    end
    return n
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
    -- Sokoban moves are strictly horizontal or vertical.
    if (dx == 0 and dy == 0) or (dx ~= 0 and dy ~= 0) then return false end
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
    local last = self:opt("level") >= #LEVELS
    self.message = last and _("全部通关！") or _("过关！")
    self.new_record = self:setBest(self.moves, levelKey(self:opt("level")))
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
    if dx == 0 and dy == 0 then return end
    if math.abs(dx) + math.abs(dy) == 1 then
        self:tryMove(dx, dy)
        return
    end
    -- Anything farther away: take one step along the main axis. Never move
    -- diagonally, even when the tapped cell touches the worker at a corner.
    if math.abs(dx) >= math.abs(dy) then
        self:tryMove(dx > 0 and 1 or -1, 0)
    else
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
            self.new_record = false
            self.message = nil
        end
    elseif id == "restart" then
        self:newGame()
    elseif id == "prev" then
        if self:opt("level") > 1 then
            self:setLevel(self:opt("level") - 1)
        end
    elseif id == "next" then
        if self:opt("level") < #LEVELS then
            self:setLevel(self:opt("level") + 1)
        end
    end
end

function M:getControls()
    local lv = self:opt("level")
    return {
        {
            { label = _("撤销"), id = "undo" },
            { label = _("重玩"), id = "restart" },
            { label = _("上一关"), id = "prev", disabled = lv <= 1 },
            { label = _("下一关"), id = "next", disabled = lv >= #LEVELS },
        },
    }
end

function M:getStatus()
    local lv = self:opt("level")
    local best = self:formatRecord(levelKey(lv))
    if self.finished then
        local prefix = lv >= #LEVELS and _("全部通关！") or _("过关！")
        if self.new_record then
            return string.format(_("%s %d 步 · 新纪录！"), prefix, self.moves)
        end
        return string.format(_("%s %d 步 · 最佳 %s"), prefix, self.moves, best)
    end
    return string.format(_("第 %d/%d 关  %d/%d 箱  %d 步  最佳 %s"),
        lv, #LEVELS, self:boxesOnGoals(), self.box_count, self.moves, best)
end

local function drawWall(bb, r)
    local pad = math.max(2, math.floor(r.w * 0.06))
    local mortar = math.max(1, math.floor(r.w * 0.035))
    U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
    local ix, iy = r.x + pad, r.y + pad
    local iw, ih = r.w - pad * 2, r.h - pad * 2
    if iw < 8 or ih < 8 then return end

    local row_h = math.floor(ih / 3)
    -- Two horizontal mortar courses.
    U.fill(bb, ix, iy + row_h, iw, mortar, U.WHITE)
    U.fill(bb, ix, iy + row_h * 2, iw, mortar, U.WHITE)
    -- Staggered vertical joints, like a brick wall.
    local half = math.floor(iw * 0.5)
    local quarter = math.floor(iw * 0.25)
    local three_quarter = math.floor(iw * 0.75)
    U.fill(bb, ix + half, iy, mortar, row_h, U.WHITE)
    U.fill(bb, ix + quarter, iy + row_h + mortar, mortar, row_h - mortar, U.WHITE)
    U.fill(bb, ix + three_quarter, iy + row_h + mortar, mortar, row_h - mortar, U.WHITE)
    U.fill(bb, ix + half, iy + row_h * 2 + mortar, mortar, ih - row_h * 2 - mortar, U.WHITE)
end

local function drawGoal(bb, r, thin)
    local cx = r.x + r.w / 2
    local cy = r.y + r.h / 2
    local rad = r.w * 0.29
    local x0, y0 = cx, cy - rad
    local x1, y1 = cx + rad, cy
    local x2, y2 = cx, cy + rad
    local x3, y3 = cx - rad, cy
    U.line(bb, x0, y0, x1, y1, thin)
    U.line(bb, x1, y1, x2, y2, thin)
    U.line(bb, x2, y2, x3, y3, thin)
    U.line(bb, x3, y3, x0, y0, thin)
    U.disc(bb, cx, cy, math.max(1, math.floor(r.w * 0.045)), U.BLACK)
end

local function drawBox(bb, r, on_goal, thin, thick)
    local pad = math.max(3, math.floor(r.w * 0.11))
    local x, y = r.x + pad, r.y + pad
    local w, h = r.w - pad * 2, r.h - pad * 2
    if on_goal then
        -- Inverted crate: white braces on black, reads as "done" at a glance.
        local ip = math.max(2, math.floor(w * 0.13))
        U.fill(bb, x, y, w, h, U.BLACK)
        U.border(bb, x + ip, y + ip, w - ip * 2, h - ip * 2, thin, U.WHITE)
        U.line(bb, x + ip, y + ip, x + w - ip - 1, y + h - ip - 1, thin, U.WHITE)
        U.line(bb, x + w - ip - 1, y + ip, x + ip, y + h - ip - 1, thin, U.WHITE)
    else
        U.fill(bb, x, y, w, h, U.WHITE)
        U.border(bb, x, y, w, h, thick, U.BLACK)
        -- Diagonal braces from edge to edge: a plain crate, not a picture frame.
        local xin, yin = x + thick, y + thick
        local xend, yend = x + w - thick - 1, y + h - thick - 1
        U.line(bb, xin, yin, xend, yend, thin, U.BLACK)
        U.line(bb, xend, yin, xin, yend, thin, U.BLACK)
    end
end

local function drawPlayer(bb, r)
    local cx = r.x + r.w / 2
    local head_r = math.max(3, math.floor(r.w * 0.15 + 0.5))
    local head_cy = r.y + r.h * 0.30
    local top = math.floor(r.y + r.h * 0.48)
    local waist = math.floor(r.y + r.h * 0.72)
    local bottom = math.floor(r.y + r.h * 0.88)
    local half_top = math.max(head_r + 1, math.floor(r.w * 0.22 + 0.5))
    local half_waist = math.max(head_r, math.floor(r.w * 0.18 + 0.5))
    local span = math.max(1, waist - top)
    for yy = top, waist do
        local t = (yy - top) / span
        local half = math.floor(half_top + (half_waist - half_top) * t + 0.5)
        U.fill(bb, math.floor(cx - half), yy, half * 2 + 1, 1, U.BLACK)
    end
    -- Two little legs make the silhouette read as a person rather than a pawn.
    local leg_w = math.max(2, math.floor(r.w * 0.13))
    local gap = math.max(2, math.floor(r.w * 0.06))
    U.fill(bb, math.floor(cx - gap / 2 - leg_w), waist, leg_w, bottom - waist, U.BLACK)
    U.fill(bb, math.floor(cx + gap / 2), waist, leg_w, bottom - waist, U.BLACK)
    U.disc(bb, cx, head_cy, head_r, U.BLACK)
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.cols, self.rows)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1) + 1)

    for y = 1, self.rows do
        for x = 1, self.cols do
            local r = U.cell(g, x, y)
            if self.walls[y][x] then
                drawWall(bb, r)
            else
                U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
                if not self.inside[y][x] then
                    U.dither(bb, r.x, r.y, r.w, r.h, U.BLACK, 5)
                else
                    -- Light grid helps judge distance when tapping a cell.
                    U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
                end
            end
        end
    end

    for y = 1, self.rows do
        for x = 1, self.cols do
            if self.goals[y][x] then
                drawGoal(bb, U.cell(g, x, y), thin)
            end
        end
    end

    for y = 1, self.rows do
        for x = 1, self.cols do
            if self:boxAt(x, y) then
                drawBox(bb, U.cell(g, x, y), self.goals[y][x], thin, thick)
            end
        end
    end

    drawPlayer(bb, U.cell(g, self.player.x, self.player.y))
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

function M:showLevelSelect()
    self:closeDialog()
    local rows = {}
    local row = {}
    for i = 1, #LEVELS do
        local best = self:getBest(levelKey(i))
        row[#row + 1] = {
            text = best and string.format("%d · %d 步", i, best) or string.format("%d", i),
            callback = function()
                self:closeDialog()
                self:setLevel(i)
            end,
        }
        if #row == 4 then
            rows[#rows + 1] = row
            row = {}
        end
    end
    if #row > 0 then rows[#rows + 1] = row end
    rows[#rows + 1] = { { text = _("关闭"), callback = function() self:closeDialog() end } }
    self.dialog = ButtonDialog:new{
        title = _("选择关卡（数字为最佳步数）"),
        buttons = rows,
    }
    UIManager:show(self.dialog)
end

function M:getMenuButtons()
    return {
        {
            text = _("选择关卡"),
            callback = function() self:showLevelSelect() end,
        },
    }
end

return M
