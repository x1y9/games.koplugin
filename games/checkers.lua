local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "checkers",
    title = _("跳棋"),
    best_lower = true,
    help_text = _([[
    把自己的 10 颗棋子全部移到对面的三角区。

• 点击自己的棋子选中，再点击有圆点的空位
• 棋子可以走一步，也可以连续跳过相邻的棋子
• 人人对战或人机对战（执黑，目标在下方）
• 步数越少越好

菜单 → 设置可切换对手。]]),
    options = {
        { id = "mode", label = _("对手"), values = { _("人机（执黑）"), _("双人") }, default = 1 },
    },
}

local WIDTHS = { 1, 2, 3, 4, 13, 12, 11, 10, 9, 10, 11, 12, 13, 4, 3, 2, 1 }
local SQRT3_2 = 0.8660254

local function buildHoles()
    local holes = {}
    for r = 1, #WIDTHS do
        local w = WIDTHS[r]
        local x0 = 7 - (w - 1) / 2
        for i = 1, w do
            holes[#holes + 1] = { x = x0 + i - 1, y = r * SQRT3_2, row = r }
        end
    end
    local neighbors = {}
    local jumps = {}
    for i = 1, #holes do
        neighbors[i] = {}
        jumps[i] = {}
    end
    for i = 1, #holes do
        for j = i + 1, #holes do
            local dx = holes[i].x - holes[j].x
            local dy = holes[i].y - holes[j].y
            local d2 = dx * dx + dy * dy
            if d2 < 1.01 then
                neighbors[i][#neighbors[i] + 1] = j
                neighbors[j][#neighbors[j] + 1] = i
            end
        end
    end
    for i = 1, #holes do
        for _, j in ipairs(neighbors[i]) do
            for _, k in ipairs(neighbors[j]) do
                if k ~= i then
                    local dx = holes[i].x - holes[k].x
                    local dy = holes[i].y - holes[k].y
                    local d2 = dx * dx + dy * dy
                    if d2 > 3.9 and d2 < 4.1 then
                        jumps[i][#jumps[i] + 1] = { over = j, land = k }
                    end
                end
            end
        end
    end
    return holes, neighbors, jumps
end

local HOLES, NEIGHBORS, JUMPS = buildHoles()
local TOP, BOTTOM = {}, {}
for i = 1, 10 do TOP[i] = true end
for i = #HOLES - 9, #HOLES do BOTTOM[i] = true end

local function goalOf(side)
    return side == 1 and BOTTOM or TOP
end

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.pieces = {}
    for i = 1, #HOLES do self.pieces[i] = 0 end
    for i = 1, 10 do self.pieces[i] = 1 end
    for i = #HOLES - 9, #HOLES do self.pieces[i] = 2 end
    self.turn = 1
    self.selected = nil
    self.reachable = nil
    self.history = {}
    self.moves = 0
    self.last = nil
    self.wins = self:getBest("wins") or 0
    self.finished = false
    self.result = nil
    self.message = nil
    self.busy = false
    self.geom = nil
    self.ai_token = 0
end

function M:computeReachable(from)
    local marks, queue = {}, { from }
    for _, j in ipairs(NEIGHBORS[from]) do
        if self.pieces[j] == 0 then
            marks[j] = true
        end
    end
    local qi = 1
    while qi <= #queue do
        local cur = queue[qi]
        qi = qi + 1
        for _, jmp in ipairs(JUMPS[cur]) do
            if self.pieces[jmp.over] ~= 0 and self.pieces[jmp.land] == 0 and not marks[jmp.land] then
                marks[jmp.land] = true
                queue[#queue + 1] = jmp.land
            end
        end
    end
    return marks
end

function M:makeMove(from, to)
    local side = self.pieces[from]
    if not side or side ~= self.turn then return false end
    self.history[#self.history + 1] = { from = from, to = to, turn = self.turn, moves = self.moves }
    self.pieces[to] = side
    self.pieces[from] = 0
    self.last = { from = from, to = to }
    self.moves = self.moves + 1
    self.selected = nil
    self.reachable = nil
    self.message = nil
    local goal = goalOf(side)
    local count = 0
    for i = 1, #HOLES do
        if self.pieces[i] == side then
            if not goal[i] then
                count = -1
                break
            end
            count = count + 1
        end
    end
    if count == 10 then
        self.finished = true
        self.result = string.format(_("%s到达对方阵地！"), side == 1 and _("黑方") or _("白方"))
        self.new_record = self:setBest(self.moves, "best")
        if side == 1 and self:opt("mode") == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        end
        self:refresh("full")
        return true
    end
    self.turn = 3 - self.turn
    if self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self.ai_token = (self.ai_token or 0) + 1
        local token = self.ai_token
        self:after(0.35, function() self:computerMove(token) end)
    end
    return true
end

function M:chooseMove()
    local side = self.turn
    local goal = goalOf(side)
    local best, bf, bt = -1e9, nil, nil
    for from = 1, #HOLES do
        if self.pieces[from] == side then
            for to in pairs(self:computeReachable(from)) do
                local progress = (HOLES[to].y - HOLES[from].y) * (side == 1 and 1 or -1)
                local score = progress * 12 + (goal[to] and 25 or 0)
                    + math.random() * 2
                if score > best then best, bf, bt = score, from, to end
            end
        end
    end
    return bf, bt
end

function M:computerMove(token)
    if self._closed or self.finished then return end
    if token and token ~= self.ai_token then return end
    local from, to = self:chooseMove()
    self.busy = false
    if from then
        self:makeMove(from, to)
    else
        self.message = _("电脑无子可走")
    end
    self:refresh()
end

function M:onContentTap(x, y)
    if self.finished or self.busy or not self.geom then return end
    local g = self.geom
    local best, idx = g.cell * g.cell * 0.36, nil
    for i, h in ipairs(HOLES) do
        local px, py = g.x + (h.x - 7) * g.cell, g.y + (h.y - 7.794) * g.cell
        local d = (x - px) ^ 2 + (y - py) ^ 2
        if d < best then best, idx = d, i end
    end
    if not idx then return end
    if self.selected then
        if self.reachable and self.reachable[idx] then
            self:makeMove(self.selected, idx)
            return
        end
        if idx == self.selected then
            self.selected, self.reachable = nil, nil
            return
        end
    end
    if self.pieces[idx] == self.turn then
        self.selected = idx
        self.reachable = self:computeReachable(idx)
    end
end

function M:onControl(id)
    if id == "undo" then
        self.ai_token = (self.ai_token or 0) + 1
        local function restore(h)
            self.pieces[h.from] = self.pieces[h.to]
            self.pieces[h.to] = 0
            self.turn = h.turn
            self.moves = h.moves
        end
        local h = table.remove(self.history)
        if h then restore(h) end
        if self:opt("mode") == 1 and self.turn == 2 then
            local h2 = table.remove(self.history)
            if h2 then restore(h2) end
        end
        self.selected, self.reachable = nil, nil
        self.finished, self.result, self.busy = false, nil, false
        self.message = h and _("已撤销") or nil
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("悔棋"), id = "undo" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        return string.format(_("%s · 步数 %d · 最佳 %s"), self.result or "", self.moves, self:formatRecord("best"))
    end
    return string.format(_("%s走棋 · 步数 %d · 最佳 %s%s"),
        self.turn == 1 and _("黑方") or _("白方"), self.moves, self:formatRecord("best"),
        self.message and (" · " .. self.message) or "")
end

function M:drawContent(bb, area)
    local cell = math.floor(math.min(area.w / 14, area.h / (17 * SQRT3_2 + 1)))
    if cell < 4 then cell = 4 end
    local gx = area.x + area.w / 2
    local gy = area.y + area.h / 2
    self.geom = { x = gx, y = gy, cell = cell }
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    local hole_r = math.max(2, math.floor(cell * 0.12))
    local piece_r = math.floor(cell * 0.38)
    for i, h in ipairs(HOLES) do
        local px, py = gx + (h.x - 7) * cell, gy + (h.y - 7.794) * cell
        if TOP[i] or BOTTOM[i] then
            U.ring(bb, px, py, hole_r + 2, thin, U.BLACK)
        end
        U.ring(bb, px, py, hole_r, thin, U.BLACK)
    end
    if self.reachable then
        for i in pairs(self.reachable) do
            local h = HOLES[i]
            local px, py = gx + (h.x - 7) * cell, gy + (h.y - 7.794) * cell
            U.disc(bb, px, py, math.max(2, math.floor(cell * 0.13)), U.BLACK)
        end
    end
    for i, v in ipairs(self.pieces) do
        if v ~= 0 then
            local h = HOLES[i]
            local px, py = gx + (h.x - 7) * cell, gy + (h.y - 7.794) * cell
            if v == 1 then
                U.disc(bb, px, py, piece_r, U.BLACK)
            else
                U.disc(bb, px, py, piece_r, U.WHITE)
                U.ring(bb, px, py, piece_r, thick, U.BLACK)
            end
            if self.selected == i then
                U.ring(bb, px, py, piece_r + math.max(3, thick), thick, U.BLACK)
            end
            if self.last and (self.last.from == i or self.last.to == i) then
                U.border(bb, px - piece_r - 2, py - piece_r - 2,
                    (piece_r + 2) * 2, (piece_r + 2) * 2, thin, U.BLACK)
            end
        end
    end
end

return M
