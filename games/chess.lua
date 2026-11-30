local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "chess",
    title = _("国际象棋"),
    help_text = _([[
    白方先行，将死对方的王即获胜。

• 点击自己的棋子选中，再点击圆点目标走子
• 支持王车易位、吃过路兵和兵升变（自动升后）
• 方向键移动光标，确认键选中/落子
• 无子可走且被将军为负，否则为和棋

菜单 → 设置可切换人机对战、双人以及电脑棋力。]]),
    options = {
        { id = "mode", label = _("对手"), values = { _("人机（执白）"), _("双人对战") }, default = 1 },
        { id = "level", label = _("棋力"), values = { _("普通"), _("较强") }, default = 1 },
    },
}

local PIECE_NAME = { K = _("王"), Q = _("后"), R = _("车"), B = _("象"), N = _("马"), P = _("兵") }
local VALUE = { P = 100, N = 320, B = 330, R = 500, Q = 900, K = 20000 }
local FILES = "abcdefgh"

local function pc(side, kind) return { side = side, kind = kind } end

local function initial()
    local b = {}
    for y = 1, 8 do b[y] = {} end
    local back = { "R", "N", "B", "Q", "K", "B", "N", "R" }
    for x = 1, 8 do
        b[1][x] = pc(1, back[x])
        b[2][x] = pc(1, "P")
        b[7][x] = pc(2, "P")
        b[8][x] = pc(2, back[x])
    end
    return b, { wk = true, wq = true, bk = true, bq = true, ep = nil }
end

local function copyBoard(b)
    local n = {}
    for y = 1, 8 do
        n[y] = {}
        for x = 1, 8 do n[y][x] = b[y][x] end
    end
    return n
end

local function copyState(s)
    return { wk = s.wk, wq = s.wq, bk = s.bk, bq = s.bq, ep = s.ep }
end

local function inBoard(x, y) return x >= 1 and x <= 8 and y >= 1 and y <= 8 end

local function attacked(b, x, y, bySide)
    local function enemy(px, py, kind)
        local p = inBoard(px, py) and b[py][px]
        return p and p.side == bySide and (kind == nil or p.kind == kind)
    end
    local pawn_y = bySide == 1 and y - 1 or y + 1
    if enemy(x - 1, pawn_y, "P") or enemy(x + 1, pawn_y, "P") then return true end
    for _, d in ipairs({ { 1, 2 }, { 2, 1 }, { 2, -1 }, { 1, -2 }, { -1, -2 }, { -2, -1 }, { -2, 1 }, { -1, 2 } }) do
        if enemy(x + d[1], y + d[2], "N") then return true end
    end
    for _, d in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        if enemy(x + d[1], y + d[2], "K") then return true end
    end
    for _, d in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local diag = d[1] ~= 0 and d[2] ~= 0
        local nx, ny = x + d[1], y + d[2]
        while inBoard(nx, ny) do
            local p = b[ny][nx]
            if p then
                if p.side == bySide then
                    if p.kind == "Q" or (diag and p.kind == "B") or (not diag and p.kind == "R") then
                        return true
                    end
                end
                break
            end
            nx, ny = nx + d[1], ny + d[2]
        end
    end
    return false
end

local function findKing(b, side)
    for y = 1, 8 do
        for x = 1, 8 do
            local p = b[y][x]
            if p and p.side == side and p.kind == "K" then return x, y end
        end
    end
end

local function inCheck(b, side)
    local x, y = findKing(b, side)
    if not x then return true end
    return attacked(b, x, y, 3 - side)
end

local function pseudo(b, st, side)
    local out = {}
    local function add(x, y, tx, ty, extra)
        if not inBoard(tx, ty) then return end
        local t = b[ty][tx]
        if not t or t.side ~= side then
            local m = { x = x, y = y, tx = tx, ty = ty }
            if extra then
                for k, v in pairs(extra) do m[k] = v end
            end
            out[#out + 1] = m
        end
    end
    for y = 1, 8 do
        for x = 1, 8 do
            local p = b[y][x]
            if p and p.side == side then
                local dir = side == 1 and 1 or -1
                local start = side == 1 and 2 or 7
                local last = side == 1 and 8 or 1
                if p.kind == "P" then
                    local fy = y + dir
                    if inBoard(x, fy) then
                        if not b[fy][x] then
                            add(x, y, x, fy, fy == last and { promo = true } or nil)
                            if y == start and not b[y + dir * 2][x] then
                                add(x, y, x, y + dir * 2, { double = true })
                            end
                        end
                        for _, dx in ipairs({ -1, 1 }) do
                            local tx = x + dx
                            if inBoard(tx, fy) then
                                if b[fy][tx] and b[fy][tx].side ~= side then
                                    add(x, y, tx, fy, fy == last and { promo = true } or nil)
                                elseif st.ep and st.ep.x == tx and st.ep.y == fy and not b[fy][tx] then
                                    add(x, y, tx, fy, { ep = true })
                                end
                            end
                        end
                    end
                elseif p.kind == "N" then
                    for _, d in ipairs({ { 1, 2 }, { 2, 1 }, { 2, -1 }, { 1, -2 }, { -1, -2 }, { -2, -1 }, { -2, 1 }, { -1, 2 } }) do
                        add(x, y, x + d[1], y + d[2])
                    end
                elseif p.kind == "K" then
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            if dx ~= 0 or dy ~= 0 then add(x, y, x + dx, y + dy) end
                        end
                    end
                    local home = side == 1 and 1 or 8
                    if y == home and x == 5 and not inCheck(b, side) then
                        local kr = side == 1 and "wk" or "bk"
                        local qr = side == 1 and "wq" or "bq"
                        if st[kr] and not b[home][6] and not b[home][7]
                            and not attacked(b, 6, home, 3 - side)
                            and not attacked(b, 7, home, 3 - side) then
                            out[#out + 1] = { x = 5, y = home, tx = 7, ty = home, castle = "k" }
                        end
                        if st[qr] and not b[home][4] and not b[home][3] and not b[home][2]
                            and not attacked(b, 4, home, 3 - side)
                            and not attacked(b, 3, home, 3 - side) then
                            out[#out + 1] = { x = 5, y = home, tx = 3, ty = home, castle = "q" }
                        end
                    end
                else
                    local dirs = {}
                    if p.kind == "B" or p.kind == "Q" then
                        dirs = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
                    end
                    if p.kind == "R" or p.kind == "Q" then
                        dirs[#dirs + 1] = { 1, 0 }
                        dirs[#dirs + 1] = { -1, 0 }
                        dirs[#dirs + 1] = { 0, 1 }
                        dirs[#dirs + 1] = { 0, -1 }
                    end
                    for _, d in ipairs(dirs) do
                        local nx, ny = x + d[1], y + d[2]
                        while inBoard(nx, ny) do
                            if not b[ny][nx] then
                                add(x, y, nx, ny)
                            else
                                if b[ny][nx].side ~= side then add(x, y, nx, ny) end
                                break
                            end
                            nx, ny = nx + d[1], ny + d[2]
                        end
                    end
                end
            end
        end
    end
    return out
end

local function applyMove(b, st, m)
    local n = copyBoard(b)
    local ns = copyState(st)
    local moving = n[m.y][m.x]
    n[m.y][m.x] = nil
    if m.ep then
        n[m.y][m.tx] = nil
    end
    if m.castle == "k" then
        n[m.ty][8] = nil
        n[m.ty][7] = moving
        n[m.ty][6] = pc(moving.side, "R")
    elseif m.castle == "q" then
        n[m.ty][1] = nil
        n[m.ty][3] = moving
        n[m.ty][4] = pc(moving.side, "R")
    end
    if m.promo then
        moving = pc(moving.side, "Q")
    end
    n[m.ty][m.tx] = moving
    if moving.kind == "K" then
        if moving.side == 1 then ns.wk, ns.wq = false, false else ns.bk, ns.bq = false, false end
    end
    if (m.x == 1 and m.y == 1) or (m.tx == 1 and m.ty == 1) then ns.wq = false end
    if (m.x == 8 and m.y == 1) or (m.tx == 8 and m.ty == 1) then ns.wk = false end
    if (m.x == 1 and m.y == 8) or (m.tx == 1 and m.ty == 8) then ns.bq = false end
    if (m.x == 8 and m.y == 8) or (m.tx == 8 and m.ty == 8) then ns.bk = false end
    ns.ep = m.double and { x = m.x, y = (m.y + m.ty) / 2 } or nil
    return n, ns
end

local function legal(b, st, side)
    local out = {}
    for _, m in ipairs(pseudo(b, st, side)) do
        local nb = applyMove(b, st, m)
        if not inCheck(nb, side) then out[#out + 1] = m end
    end
    return out
end

local function evaluate(b, side)
    local score = 0
    for y = 1, 8 do
        for x = 1, 8 do
            local p = b[y][x]
            if p then
                local v = VALUE[p.kind] or 0
                local forward = p.side == 1 and (8 - y) or (y - 1)
                if p.kind == "P" then v = v + forward * 8 end
                if p.kind == "N" or p.kind == "B" then
                    v = v + (4 - math.abs(x - 4.5)) * 4 + (4 - math.abs(y - 4.5)) * 3
                end
                score = score + (p.side == side and v or -v)
            end
        end
    end
    return score + (math.random() - 0.5) * 4
end

local function negamax(b, st, side, depth, alpha, beta)
    if depth <= 0 then return evaluate(b, side) end
    local moves = legal(b, st, side)
    if #moves == 0 then
        if inCheck(b, side) then return -90000 + depth end
        return 0
    end
    local best = -1e9
    for _, m in ipairs(moves) do
        local nb, ns = applyMove(b, st, m)
        local s = -negamax(nb, ns, 3 - side, depth - 1, -beta, -alpha)
        if s > best then best = s end
        if best > alpha then alpha = best end
        if alpha >= beta then break end
    end
    return best
end

local function bestMove(b, st, side, depth)
    local moves = legal(b, st, side)
    if #moves == 0 then return nil end
    local best, bm = -1e9, moves[1]
    for _, m in ipairs(moves) do
        local nb, ns = applyMove(b, st, m)
        local s = -negamax(nb, ns, 3 - side, depth - 1, -1e9, 1e9)
        if s > best then best, bm = s, m end
    end
    return bm
end

function M:resetGame()
    self.board, self.state = initial()
    self.turn = 1
    self.selected = nil
    self.legal = nil
    self.cursor = { x = 5, y = 4 }
    self.last = nil
    self.history = {}
    self.moves = 0
    self.busy = false
    self.checked = false
    self.result = nil
    self.winner = nil
    self.wins = self:getBest("wins") or 0
    self.finished = false
    self.message = nil
    self.grid = nil
    self.ai_token = 0
end

function M:onOptionChanged()
    self:newGame()
end

function M:sideName(side)
    return side == 1 and _("白方") or _("黑方")
end

function M:square(x, y)
    return FILES:sub(x, x) .. tostring(9 - y)
end

function M:moveName(m)
    local p = self.board[m.y][m.x]
    if not p then return "" end
    return string.format("%s%s %s→%s", self:sideName(p.side), PIECE_NAME[p.kind],
        self:square(m.x, m.y), self:square(m.tx, m.ty))
end

function M:selectAt(x, y)
    if self.busy or self.finished then return end
    if self.selected then
        for _, m in ipairs(self.legal or {}) do
            if m.tx == x and m.ty == y then
                self:doMove(m)
                return
            end
        end
    end
    local p = self.board[y] and self.board[y][x]
    if p and p.side == self.turn then
        self.selected = { x = x, y = y }
        self.cursor = { x = x, y = y }
        local all = legal(self.board, self.state, self.turn)
        self.legal = {}
        for _, m in ipairs(all) do
            if m.x == x and m.y == y then self.legal[#self.legal + 1] = m end
        end
        self.message = nil
    else
        self.selected = nil
        self.legal = nil
    end
end

function M:doMove(m)
    local name = self:moveName(m)
    self.history[#self.history + 1] = {
        board = copyBoard(self.board), state = copyState(self.state),
        turn = self.turn, moves = self.moves,
    }
    self.board, self.state = applyMove(self.board, self.state, m)
    self.last = { x = m.x, y = m.y, tx = m.tx, ty = m.ty }
    self.moves = self.moves + 1
    self.message = name .. (m.promo and _(" 升后") or "")
        .. (m.castle and _(" 易位") or "") .. (m.ep and _(" 吃过路兵") or "")
    self.selected, self.legal = nil, nil
    local opp = 3 - self.turn
    local replies = legal(self.board, self.state, opp)
    if #replies == 0 then
        self.finished = true
        self.winner = inCheck(self.board, opp) and self.turn or 0
        self.result = self.winner == 0 and _("和棋") or (self:sideName(self.winner) .. _("胜！"))
        if self:opt("mode") == 1 and self.winner == 1 then
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
            self:setBest(self.wins, "wins")
        end
        self:refresh("full")
        return
    end
    self.turn = opp
    self.checked = inCheck(self.board, opp)
    self.cursor = { x = self.last.tx, y = self.last.ty }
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
    local m = bestMove(self.board, self.state, self.turn, depth)
    self.busy = false
    if m then self:doMove(m) else self:refresh() end
end

function M:onDirection(dir)
    if self.busy or self.finished then return end
    if dir == "up" then self.cursor.y = math.max(1, self.cursor.y - 1)
    elseif dir == "down" then self.cursor.y = math.min(8, self.cursor.y + 1)
    elseif dir == "left" then self.cursor.x = math.max(1, self.cursor.x - 1)
    elseif dir == "right" then self.cursor.x = math.min(8, self.cursor.x + 1) end
end

function M:onSelect()
    if self.busy or self.finished then return end
    self:selectAt(self.cursor.x, self.cursor.y)
end

function M:onContentTap(x, y)
    if not self.grid or self.busy or self.finished then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if cx then self:selectAt(cx, cy) end
end

function M:onControl(id)
    if id == "undo" then
        self.ai_token = (self.ai_token or 0) + 1
        local function restore(st)
            self.board = st.board
            self.state = st.state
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
        self.finished, self.busy, self.result = false, false, nil
        self.winner, self.checked = nil, false
        self.message = st and _("已撤销") or nil
    elseif id == "hint" then
        if self.busy or self.finished then return end
        local m = bestMove(self.board, self.state, self.turn, 1)
        self.message = m and (_("建议：") .. self:moveName(m)) or _("无子可走")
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
        return string.format(_("%s · 共 %d 步 · 胜局 %d"), self.result or _("结束"), self.moves, self.wins)
    end
    local s = string.format(_("%s走棋 · 第 %d 步 · 胜局 %d"), self:sideName(self.turn), self.moves + 1, self.wins)
    if self.checked then s = s .. _(" · 将军！") end
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local g = U.grid(area, 8, 8)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    for y = 1, 8 do
        for x = 1, 8 do
            local r = U.cell(g, x, y)
            if (x + y) % 2 == 1 then
                U.dither(bb, r.x, r.y, r.w, r.h, U.BLACK, 3)
            end
        end
    end
    U.border(bb, g.x, g.y, g.w, g.h, thin, U.BLACK)
    if self.last then
        local r = U.cell(g, self.last.tx, self.last.ty)
        U.border(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, thin, U.BLACK)
    end
    if self.legal then
        for _, m in ipairs(self.legal) do
            local r = U.cell(g, m.tx, m.ty)
            local rad = math.max(2, math.floor(math.min(r.w, r.h) * 0.12))
            if self.board[m.ty][m.tx] then
                U.ring(bb, r.x + r.w / 2, r.y + r.h / 2, math.floor(math.min(r.w, r.h) * 0.4), thick)
            else
                U.disc(bb, r.x + r.w / 2, r.y + r.h / 2, rad, U.BLACK)
            end
        end
    end
    for y = 1, 8 do
        for x = 1, 8 do
            local p = self.board[y][x]
            if p then
                local r = U.cell(g, x, y)
                local rad = math.floor(math.min(r.w, r.h) * 0.40)
                local cx, cy = r.x + r.w / 2, r.y + r.h / 2
                if p.side == 2 then
                    U.disc(bb, cx, cy, rad, U.BLACK)
                    U.text(bb, self.face_title, PIECE_NAME[p.kind], cx - rad, cy - rad,
                        rad * 2, rad * 2, "center", true, U.WHITE)
                else
                    U.disc(bb, cx, cy, rad, U.WHITE)
                    U.ring(bb, cx, cy, rad, thick, U.BLACK)
                    U.text(bb, self.face_title, PIECE_NAME[p.kind], cx - rad, cy - rad,
                        rad * 2, rad * 2, "center", true)
                end
                if self.selected and self.selected.x == x and self.selected.y == y then
                    U.ring(bb, cx, cy, rad + math.max(3, thick), thick)
                elseif self.cursor.x == x and self.cursor.y == y then
                    U.border(bb, cx - rad - 2, cy - rad - 2, (rad + 2) * 2, (rad + 2) * 2, thin)
                end
            end
        end
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

return M
