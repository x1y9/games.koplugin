local Base = require("games/lib/base")
local U = require("games/lib/util")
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
local VALUE = { K = 100000, R = 900, C = 500, H = 450, A = 200, E = 200, P = 100 }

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

local function inBoard(x, y) return x >= 1 and x <= 9 and y >= 1 and y <= 10 end

local function palace(side, x, y)
    if x < 4 or x > 6 then return false end
    if side == 1 then return y >= 8 and y <= 10 end
    return y >= 1 and y <= 3
end

local function pseudoMoves(b, side)
    local out = {}
    local function add(x, y, tx, ty)
        if not inBoard(tx, ty) then return end
        local t = b[ty][tx]
        if not t or t.side ~= side then
            out[#out + 1] = { x = x, y = y, tx = tx, ty = ty }
        end
    end
    for y = 1, 10 do
        for x = 1, 9 do
            local p = b[y][x]
            if p and p.side == side then
                local k = p.kind
                if k == "K" then
                    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                        local nx, ny = x + d[1], y + d[2]
                        if palace(side, nx, ny) then add(x, y, nx, ny) end
                    end
                elseif k == "A" then
                    for _, d in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
                        local nx, ny = x + d[1], y + d[2]
                        if palace(side, nx, ny) then add(x, y, nx, ny) end
                    end
                elseif k == "E" then
                    for _, d in ipairs({ { 2, 2 }, { 2, -2 }, { -2, 2 }, { -2, -2 } }) do
                        local nx, ny = x + d[1], y + d[2]
                        local ex, ey = x + d[1] / 2, y + d[2] / 2
                        local own = side == 1 and ny >= 6 or ny <= 5
                        if inBoard(nx, ny) and own and not b[ey][ex] then add(x, y, nx, ny) end
                    end
                elseif k == "H" then
                    local jumps = {
                        { 1, 2, 0, 1 }, { -1, 2, 0, 1 }, { 1, -2, 0, -1 }, { -1, -2, 0, -1 },
                        { 2, 1, 1, 0 }, { 2, -1, 1, 0 }, { -2, 1, -1, 0 }, { -2, -1, -1, 0 },
                    }
                    for _, j in ipairs(jumps) do
                        local nx, ny = x + j[1], y + j[2]
                        if inBoard(nx, ny) and not b[y + j[4]][x + j[3]] then add(x, y, nx, ny) end
                    end
                elseif k == "R" or k == "C" then
                    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                        local nx, ny = x + d[1], y + d[2]
                        local screen = 0
                        while inBoard(nx, ny) do
                            local t = b[ny][nx]
                            if k == "R" then
                                if not t then
                                    out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                else
                                    if t.side ~= side then
                                        out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                    end
                                    break
                                end
                            else
                                if screen == 0 then
                                    if not t then
                                        out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                    else
                                        screen = 1
                                    end
                                else
                                    if t then
                                        if t.side ~= side then
                                            out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                        end
                                        break
                                    end
                                end
                            end
                            nx, ny = nx + d[1], ny + d[2]
                        end
                    end
                elseif k == "P" then
                    local dy = side == 1 and -1 or 1
                    add(x, y, x, y + dy)
                    local crossed = side == 1 and y <= 5 or y >= 6
                    if crossed then
                        add(x, y, x - 1, y)
                        add(x, y, x + 1, y)
                    end
                end
            end
        end
    end
    return out
end

local function findKing(b, side)
    for y = 1, 10 do
        for x = 1, 9 do
            local p = b[y][x]
            if p and p.side == side and p.kind == "K" then return x, y end
        end
    end
end

--- Is (x, y) attacked by `bySide`? (includes flying generals only via safe()).
local function attacked(b, x, y, bySide)
    local function enemy(px, py, kind)
        local p = inBoard(px, py) and b[py][px]
        return p and p.side == bySide and p.kind == kind
    end
    -- pawns / soldiers: forward attack plus sideways after crossing the river
    local pawn_from_y = bySide == 1 and y + 1 or y - 1
    if enemy(x, pawn_from_y, "P") then return true end
    local crossed = bySide == 1 and y <= 5 or y >= 6
    if crossed and (enemy(x - 1, y, "P") or enemy(x + 1, y, "P")) then return true end
    -- horses, respecting the leg of the attacking horse
    local jumps = {
        { 1, 2, 0, 1 }, { -1, 2, 0, 1 }, { 1, -2, 0, -1 }, { -1, -2, 0, -1 },
        { 2, 1, 1, 0 }, { 2, -1, 1, 0 }, { -2, 1, -1, 0 }, { -2, -1, -1, 0 },
    }
    for _, j in ipairs(jumps) do
        local ax, ay = x - j[1], y - j[2]
        local lx, ly = ax + j[3], ay + j[4]
        if enemy(ax, ay, "H") and inBoard(lx, ly) and not b[ly][lx] then return true end
    end
    -- advisors (only inside their palace)
    for _, d in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
        local ax, ay = x + d[1], y + d[2]
        if palace(bySide, ax, ay) and enemy(ax, ay, "A") then return true end
    end
    -- king / general next to the square
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        if enemy(x + d[1], y + d[2], "K") then return true end
    end
    -- rook / cannon along the four rays
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local nx, ny = x + d[1], y + d[2]
        local seen = 0
        while inBoard(nx, ny) do
            local p = b[ny][nx]
            if p then
                if seen == 0 then
                    if p.side == bySide and p.kind == "R" then return true end
                    seen = 1
                else
                    if p.side == bySide and p.kind == "C" then return true end
                    break
                end
            end
            nx, ny = nx + d[1], ny + d[2]
        end
    end
    return false
end

local function safe(b, side)
    local kx, ky = findKing(b, side)
    if not kx then return false end
    local ox, oy = findKing(b, 3 - side)
    if ox and ox == kx then
        local clear = true
        local lo, hi = math.min(ky, oy) + 1, math.max(ky, oy) - 1
        for yy = lo, hi do
            if b[yy][kx] then clear = false end
        end
        if clear then return false end
    end
    return not attacked(b, kx, ky, 3 - side)
end

local function apply(b, m)
    local n = copyBoard(b)
    n[m.ty][m.tx] = n[m.y][m.x]
    n[m.y][m.x] = nil
    return n
end

local function legalMoves(b, side)
    local out = {}
    for _, m in ipairs(pseudoMoves(b, side)) do
        if safe(apply(b, m), side) then out[#out + 1] = m end
    end
    return out
end

local function evaluate(b, side)
    local score = 0
    for y = 1, 10 do
        for x = 1, 9 do
            local p = b[y][x]
            if p then
                local v = VALUE[p.kind] or 0
                if p.kind == "P" then
                    local adv = p.side == 1 and (10 - y) or (y - 1)
                    v = v + adv * 6
                end
                score = score + (p.side == side and v or -v)
            end
        end
    end
    return score + (math.random() - 0.5) * 4
end

local function negamax(b, side, depth, alpha, beta)
    if depth <= 0 then return evaluate(b, side) end
    local moves = legalMoves(b, side)
    if #moves == 0 then return -90000 + depth end
    local best = -1e9
    for _, m in ipairs(moves) do
        local s = -negamax(apply(b, m), 3 - side, depth - 1, -beta, -alpha)
        if s > best then best = s end
        if best > alpha then alpha = best end
        if alpha >= beta then break end
    end
    return best
end

local function bestMove(b, side, depth)
    local moves = legalMoves(b, side)
    if #moves == 0 then return nil end
    local best, bm = -1e9, moves[1]
    for _, m in ipairs(moves) do
        local s = -negamax(apply(b, m), 3 - side, depth - 1, -1e9, 1e9)
        if s > best then best, bm = s, m end
    end
    return bm
end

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
    self.history[#self.history + 1] = { board = copyBoard(self.board), turn = self.turn, moves = self.moves }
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
    local depth = self:opt("level") == 1 and 1 or 2
    local m = bestMove(self.board, self.turn, depth)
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
        local m = bestMove(self.board, self.turn, 1)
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
