local Base = require("games/lib/base")
local U = require("games/lib/util")
local AI = require("games/lib/xiangqi_ai")
local _ = require("gettext")

local M = Base:extend{
    name = "xiangqi",
    title = _("中国象棋"),
    help_text = _([[
    红方先行，吃掉对方的将/帅或使其无路可走即胜。

• 点击自己的棋子选中，再点击带圆点的位置落子
• 方向键可以移动光标，确认键选中/落子
• 炮需要隔一个棋子才能吃子；马有蹩马腿限制
• 将、士不能出九宫；相不能过河；兵过河后可横走

菜单 → 设置可切换人机对战、双人以及电脑棋力。]]),
    options = {
        { id = "mode", label = _("对手"), values = { _("人机（执红）"), _("双人对战") }, default = 1 },
        { id = "level", label = _("棋力"), values = { _("普通"), _("较强") }, default = 1 },
    },
}

local GLYPH = {
    K = { "帅", "将" }, A = { "仕", "士" }, E = { "相", "象" },
    H = { "马", "马" }, R = { "车", "车" }, C = { "炮", "炮" }, P = { "兵", "卒" },
}
local function piece(side, kind) return { side = side, kind = kind } end

local function initialBoard()
    local b = {}
    for y = 1, 10 do b[y] = {} end
    local back = { "R", "H", "E", "A", "K", "A", "E", "H", "R" }
    for x = 1, 9 do
        b[1][x] = piece(2, back[x])
        b[10][x] = piece(1, back[x])
    end
    b[3][2], b[3][8] = piece(2, "C"), piece(2, "C")
    b[8][2], b[8][8] = piece(1, "C"), piece(1, "C")
    for _, x in ipairs({ 1, 3, 5, 7, 9 }) do
        b[4][x] = piece(2, "P")
        b[7][x] = piece(1, "P")
    end
    return b
end

local function copyBoard(b)
    local n = {}
    for y = 1, 10 do
        n[y] = {}
        for x = 1, 9 do n[y][x] = b[y][x] end
    end
    return n
end

local legalMoves = AI.legalMoves
local findKing = AI.findKing
local attacked = AI.attacked
local bestMove = AI.bestMove

function M:resetGame()
    self.board = initialBoard()
    self.turn = 1
    self.selected = nil
    self.legal = nil
    self.cursor = { x = 5, y = 10 }
    self.last = nil
    self.history = {}
    self.moves = 0
    self.busy = false
    self.checked = false
    self.wins = self:getBest("wins") or 0
    self.last_ai_move = nil
    self.finished = false
    self.winner = nil
    self.message = nil
    self.geom = nil
    self.ai_token = 0
end

function M:onOptionChanged()
    self:newGame()
end

function M:sideName(side)
    return side == 1 and _("红方") or _("黑方")
end

function M:moveLabel(m, mover)
    mover = mover or (self.board[m.y] and self.board[m.y][m.x])
    if not mover then return string.format("(%d,%d)→(%d,%d)", m.x, m.y, m.tx, m.ty) end
    return string.format("%s%s(%d,%d)→(%d,%d)", self:sideName(mover.side),
        GLYPH[mover.kind][mover.side], m.x, m.y, m.tx, m.ty)
end

function M:selectAt(x, y)
    if self.busy or self.finished then return end
    local p = self.board[y] and self.board[y][x]
    if self.selected then
        for _, m in ipairs(self.legal or {}) do
            if m.tx == x and m.ty == y then
                self:doMove(m)
                return
            end
        end
    end
    if p and p.side == self.turn then
        self.selected = { x = x, y = y }
        self.cursor = { x = x, y = y }
        self.legal = {}
        for _, m in ipairs(legalMoves(self.board, self.turn)) do
            if m.x == x and m.y == y then self.legal[#self.legal + 1] = m end
        end
        self.message = nil
    else
        self.selected = nil
        self.legal = nil
    end
end

function M:doMove(m)
    local mover = self.board[m.y][m.x]
    local captured = self.board[m.ty][m.tx]
    local label = self:moveLabel(m, mover)
    self.history[#self.history + 1] = {
        board = copyBoard(self.board), turn = self.turn, moves = self.moves,
        last_ai_move = self.last_ai_move,
    }
    if mover.side == 2 then
        self.last_ai_move = { x = m.x, y = m.y, tx = m.tx, ty = m.ty }
    end
    self.board[m.ty][m.tx] = mover
    self.board[m.y][m.x] = nil
    self.last = { x = m.x, y = m.y, tx = m.tx, ty = m.ty }
    self.message = label .. (captured and _(" 吃子") or "")
    self.moves = self.moves + 1
    self.selected = nil
    self.legal = nil
    local opp = 3 - self.turn
    local replies = legalMoves(self.board, opp)
    if #replies == 0 then
        self.finished = true
        self.winner = self.turn
        if self:opt("mode") == 1 and self.turn == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
            self:setBest(self.wins, "wins")
        end
        self.message = string.format(_("%s胜！%s"), self:sideName(self.turn), self.message or "")
        self:refresh("full")
        return
    end
    local key = AI.positionKey(self.board, opp)
    local repeats = 0
    for _, st in ipairs(self.history) do
        if AI.positionKey(st.board, st.turn) == key then repeats = repeats + 1 end
    end
    if repeats >= 2 then
        self.finished = true
        self.winner = 0
        self.message = _("三次重复局面，和棋")
        self:refresh("full")
        return
    end
    self.turn = opp
    self.cursor = { x = self.last.tx, y = self.last.ty }
    local kx, ky = findKing(self.board, opp)
    self.checked = (kx and attacked(self.board, kx, ky, self.turn)) and true or false
    if self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self.ai_token = (self.ai_token or 0) + 1
        local token = self.ai_token
        self:after(0.35, function() self:computerMove(token) end)
    end
    self:refresh()
end

function M:computerMove(token)
    if self._closed or self.finished then return end
    if token and token ~= self.ai_token then return end
    local strong = self:opt("level") == 2
    local depth = strong and 4 or 3
    local time_limit = strong and 1.6 or 0.7
    local seen = {}
    for _, st in ipairs(self.history) do
        local key = AI.positionKey(st.board, st.turn)
        seen[key] = (seen[key] or 0) + 1
    end
    local cur = AI.positionKey(self.board, self.turn)
    seen[cur] = (seen[cur] or 0) + 1
    local m = bestMove(self.board, self.turn, depth, time_limit, {
        seen = seen,
        last_move = self.last_ai_move,
    })
    self.busy = false
    if m then
        self:doMove(m)
    else
        self.finished = true
    end
    self:refresh()
end

function M:onDirection(dir)
    if self.busy or self.finished then return end
    if dir == "up" then self.cursor.y = math.max(1, self.cursor.y - 1)
    elseif dir == "down" then self.cursor.y = math.min(10, self.cursor.y + 1)
    elseif dir == "left" then self.cursor.x = math.max(1, self.cursor.x - 1)
    elseif dir == "right" then self.cursor.x = math.min(9, self.cursor.x + 1) end
end

function M:onSelect()
    if self.busy or self.finished then return end
    self:selectAt(self.cursor.x, self.cursor.y)
end

function M:pos(x, y)
    local g = self.geom
    local yy = g.y + (y - 1) * g.cell
    if y >= 6 then yy = yy + g.river end
    return g.x + (x - 1) * g.cell, yy
end

function M:onContentTap(x, y)
    if not self.geom or self.busy or self.finished then return end
    local g = self.geom
    local best, bx, by = (g.cell * 0.62) ^ 2, nil, nil
    for cy = 1, 10 do
        for cx = 1, 9 do
            local px, py = self:pos(cx, cy)
            local d = (x - px) ^ 2 + (y - py) ^ 2
            if d < best then best, bx, by = d, cx, cy end
        end
    end
    if bx then self:selectAt(bx, by) end
end

function M:onControl(id)
    if id == "undo" then
        self.ai_token = (self.ai_token or 0) + 1
        local function restore(st)
            self.board = st.board
            self.turn = st.turn
            self.moves = st.moves
            self.last_ai_move = st.last_ai_move
        end
        local st = table.remove(self.history)
        if st then restore(st) end
        if self:opt("mode") == 1 and self.turn == 2 then
            local st2 = table.remove(self.history)
            if st2 then restore(st2) end
        end
        self.selected, self.legal, self.last = nil, nil, nil
        self.finished, self.busy, self.winner = false, false, nil
        self.checked = false
        self.message = st and _("已撤销") or nil
    elseif id == "hint" then
        if self.busy or self.finished then return end
        local seen = {}
        for _, st in ipairs(self.history) do
            local key = AI.positionKey(st.board, st.turn)
            seen[key] = (seen[key] or 0) + 1
        end
        local cur = AI.positionKey(self.board, self.turn)
        seen[cur] = (seen[cur] or 0) + 1
        local m = bestMove(self.board, self.turn, 3, 0.8, { seen = seen })
        if m then
            self.message = _("建议：") .. self:moveLabel(m)
        else
            self.message = _("无子可走")
        end
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("悔棋"), id = "undo" }, { label = _("提示"), id = "hint" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        if self.winner == 0 then
            return string.format(_("和棋 · 共 %d 步 · 胜局 %d"), self.moves, self.wins)
        end
        return string.format(_("%s胜！共 %d 步 · 胜局 %d"), self:sideName(self.winner or self.turn), self.moves, self.wins)
    end
    local s = string.format(_("%s走棋 · 第 %d 步 · 胜局 %d"), self:sideName(self.turn), self.moves + 1, self.wins)
    if self.checked then s = s .. _(" · 被将军！") end
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local cell = math.floor(math.min(area.w / 10, area.h / 11))
    if cell < 8 then cell = 8 end
    local river = math.floor(cell * 0.55)
    local gw, gh = cell * 8, cell * 9 + river
    local gx = area.x + math.floor((area.w - gw) / 2)
    local gy = area.y + math.floor((area.h - gh) / 2)
    self.geom = { x = gx, y = gy, cell = cell, river = river }
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    local top_h = 4 * cell
    local bot_y = gy + 5 * cell + river
    for i = 0, 8 do
        local px = gx + i * cell
        if i == 0 or i == 8 then
            U.vline(bb, px, gy, gh, thin)
        else
            U.vline(bb, px, gy, top_h, thin)
            U.vline(bb, px, bot_y, 4 * cell, thin)
        end
    end
    for y = 1, 5 do
        U.hline(bb, gx, gy + (y - 1) * cell, gw, thin)
    end
    for y = 6, 10 do
        local _, py = self:pos(1, y)
        U.hline(bb, gx, py, gw, thin)
    end
    for _, pts in ipairs({
        { { 4, 1 }, { 6, 3 } }, { { 6, 1 }, { 4, 3 } },
        { { 4, 8 }, { 6, 10 } }, { { 6, 8 }, { 4, 10 } },
    }) do
        local x1, y1 = self:pos(pts[1][1], pts[1][2])
        local x2, y2 = self:pos(pts[2][1], pts[2][2])
        U.line(bb, x1, y1, x2, y2, thin)
    end
    local river_y = gy + 4 * cell
    local river_h = cell + river
    U.text(bb, self.face_text, _("楚河"), gx, river_y, gw / 3, river_h, "center")
    U.text(bb, self.face_text, _("汉界"), gx + gw * 2 / 3, river_y, gw / 3, river_h, "center")
    if self.legal then
        for _, m in ipairs(self.legal) do
            local px, py = self:pos(m.tx, m.ty)
            U.disc(bb, px, py, math.max(2, math.floor(cell * 0.1)), U.BLACK)
        end
    end
    if self.last then
        local px, py = self:pos(self.last.tx, self.last.ty)
        U.border(bb, px - cell * 0.46, py - cell * 0.46, cell * 0.92, cell * 0.92, thin, U.BLACK)
    end
    for y = 1, 10 do
        for x = 1, 9 do
            local p = self.board[y][x]
            if p then
                local px, py = self:pos(x, y)
                local rad = math.floor(cell * 0.42)
                local glyph = GLYPH[p.kind][p.side]
                if p.side == 2 then
                    U.disc(bb, px, py, rad, U.BLACK)
                    U.text(bb, self.face_title, glyph, px - rad, py - rad, rad * 2, rad * 2, "center", true, U.WHITE)
                else
                    U.disc(bb, px, py, rad, U.WHITE)
                    U.ring(bb, px, py, rad, thick, U.BLACK)
                    U.text(bb, self.face_title, glyph, px - rad, py - rad, rad * 2, rad * 2, "center", true)
                end
                if self.selected and self.selected.x == x and self.selected.y == y then
                    U.ring(bb, px, py, rad + math.max(3, thick), thick, U.BLACK)
                elseif self.cursor.x == x and self.cursor.y == y then
                    U.border(bb, px - rad - 2, py - rad - 2, (rad + 2) * 2, (rad + 2) * 2, thin, U.BLACK)
                end
            end
        end
    end
end

return M
