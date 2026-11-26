local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "go",
    title = _("围棋"),
    help_text = _([[
    黑先白后，轮流在交叉点落子。

• 棋子周围没有空点（气）就被提掉
• 不能自杀，也不能立刻提回形成劫争
• 点击交叉点落子；无子可下时点“停一手”
• 双方连续停一手后按中国规则数子，白棋贴目 6.5

菜单 → 设置可切换棋盘大小和对手。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "9×9", "13×13" }, default = 1 },
        { id = "mode", label = _("对手"), values = { _("人机（执黑）"), _("双人对战") }, default = 1 },
    },
}

function M:onOptionChanged()
    self:newGame()
end

local function copyBoard(b)
    local n = {}
    for y = 1, #b do
        n[y] = {}
        for x = 1, #b do n[y][x] = b[y][x] end
    end
    return n
end

function M:initSize()
    self.n = self:opt("size") == 1 and 9 or 13
    local n = self.n
    self.board = {}
    for y = 1, n do
        self.board[y] = {}
        for x = 1, n do self.board[y][x] = 0 end
    end
end

function M:resetGame()
    self:initSize()
    self.turn = 1
    self.captures = { [1] = 0, [2] = 0 }
    self.passes = 0
    self.last = nil
    self.history = {}
    self.finished = false
    self.result = nil
    self.wins = self:getBest("wins") or 0
    self.message = nil
    self.territory = nil
    self.prev_hash = nil
    self.busy = false
    self.geom = nil
    self.ai_token = 0
end

function M:neighbors(x, y)
    local out = {}
    if x > 1 then out[#out + 1] = { x - 1, y } end
    if x < self.n then out[#out + 1] = { x + 1, y } end
    if y > 1 then out[#out + 1] = { x, y - 1 } end
    if y < self.n then out[#out + 1] = { x, y + 1 } end
    return out
end

--- Flood-fill a group, returning its stones and number of liberties.
function M:group(b, x, y)
    local color = b[y][x]
    local stones, seen, libs = {}, {}, {}
    local queue = { { x, y } }
    seen[y * 1000 + x] = true
    local qi = 1
    while qi <= #queue do
        local c = queue[qi]
        qi = qi + 1
        stones[#stones + 1] = c
        for _, nb in ipairs(self:neighbors(c[1], c[2])) do
            local nx, ny = nb[1], nb[2]
            local key = ny * 1000 + nx
            if b[ny][nx] == 0 then
                libs[key] = true
            elseif b[ny][nx] == color and not seen[key] then
                seen[key] = true
                queue[#queue + 1] = { nx, ny }
            end
        end
    end
    local liberties = 0
    for _ in pairs(libs) do liberties = liberties + 1 end
    return stones, liberties
end

function M:hash(b)
    local rows = {}
    for y = 1, self.n do
        local chars = {}
        for x = 1, self.n do chars[x] = string.char(48 + b[y][x]) end
        rows[y] = table.concat(chars)
    end
    return table.concat(rows, "|")
end

--- Try a move on a copy. Returns new board and captured count, or nil.
function M:tryBoard(b, x, y, side)
    if x < 1 or y < 1 or x > self.n or y > self.n or b[y][x] ~= 0 then return nil end
    local nb = copyBoard(b)
    nb[y][x] = side
    local captured = 0
    for _, c in ipairs(self:neighbors(x, y)) do
        local nx, ny = c[1], c[2]
        if nb[ny][nx] == 3 - side then
            local stones, libs = self:group(nb, nx, ny)
            if libs == 0 then
                for _, s in ipairs(stones) do
                    nb[s[2]][s[1]] = 0
                    captured = captured + 1
                end
            end
        end
    end
    local _, my_libs = self:group(nb, x, y)
    if my_libs == 0 then return nil end
    return nb, captured
end

function M:isEye(b, x, y, side)
    local own, opp = 0, 0
    for _, c in ipairs(self:neighbors(x, y)) do
        local v = b[c[2]][c[1]]
        if v == side then own = own + 1
        elseif v == 3 - side then opp = opp + 1 end
    end
    return own >= 2 and opp == 0
end

function M:pushHistory()
    self.history[#self.history + 1] = {
        board = copyBoard(self.board), captures = U.copy(self.captures),
        turn = self.turn, passes = self.passes, last = self.last,
        prev_hash = self.prev_hash,
    }
end

function M:play(x, y)
    if self.finished or self.busy then return false end
    local nb, captured = self:tryBoard(self.board, x, y, self.turn)
    if not nb then
        self.message = _("这里不能落子")
        return false
    end
    local h = self:hash(nb)
    if self.prev_hash and h == self.prev_hash then
        self.message = _("劫争，不能马上提回")
        return false
    end
    self:pushHistory()
    self.prev_hash = self:hash(self.board)
    self.board = nb
    self.captures[self.turn] = self.captures[self.turn] + captured
    self.last = { x = x, y = y, side = self.turn }
    self.passes = 0
    self.message = captured > 0 and string.format(_("提子 %d"), captured) or nil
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
    local best, bx, by = -1e9, nil, nil
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 0 and not self:isEye(self.board, x, y, self.turn) then
                local nb, captured = self:tryBoard(self.board, x, y, self.turn)
                if nb then
                    local _, libs = self:group(nb, x, y)
                    local score = captured * 12 + math.min(libs, 8) * 2
                    local mid = (self.n + 1) / 2
                    score = score + (mid - math.abs(x - mid)) * 0.5
                        + (mid - math.abs(y - mid)) * 0.5
                    for _, c in ipairs(self:neighbors(x, y)) do
                        local v = self.board[c[2]][c[1]]
                        if v == 3 - self.turn then
                            local _, el = self:group(self.board, c[1], c[2])
                            if el == 1 then score = score + 6 end
                        end
                    end
                    if libs == 1 then score = score - 4 end
                    score = score + math.random() * 2
                    if score > best then best, bx, by = score, x, y end
                end
            end
        end
    end
    return bx, by
end

function M:computerMove(token)
    if self._closed or self.finished then return end
    if token and token ~= self.ai_token then return end
    local x, y = self:chooseMove()
    self.busy = false
    if x then
        self:play(x, y)
    else
        self:pass(true)
    end
    self:refresh()
end

function M:pass(from_ai)
    if self.finished or self.busy then return end
    self:pushHistory()
    self.passes = self.passes + 1
    self.last = nil
    if self.passes >= 2 then
        self:finishScore()
        return
    end
    self.message = _("停一手") .. (from_ai and _("（电脑）") or "")
    self.turn = 3 - self.turn
    if self:opt("mode") == 1 and self.turn == 2 then
        self.busy = true
        self.ai_token = (self.ai_token or 0) + 1
        local token = self.ai_token
        self:after(0.3, function() self:computerMove(token) end)
    end
end

function M:finishScore()
    self.finished = true
    self.busy = false
    local black, white = 0, 0
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 1 then black = black + 1
            elseif self.board[y][x] == 2 then white = white + 1 end
        end
    end
    local seen = {}
    local terr = {}
    for y = 1, self.n do
        terr[y] = {}
        for x = 1, self.n do terr[y][x] = 0 end
    end
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 0 and not seen[y * 1000 + x] then
                local queue = { { x, y } }
                seen[y * 1000 + x] = true
                local borders, qi = {}, 1
                while qi <= #queue do
                    local c = queue[qi]
                    qi = qi + 1
                    for _, nb in ipairs(self:neighbors(c[1], c[2])) do
                        local nx, ny = nb[1], nb[2]
                        local v = self.board[ny][nx]
                        if v == 0 and not seen[ny * 1000 + nx] then
                            seen[ny * 1000 + nx] = true
                            queue[#queue + 1] = { nx, ny }
                        elseif v ~= 0 then
                            borders[v] = true
                        end
                    end
                end
                local owner = 0
                if borders[1] and not borders[2] then owner = 1
                elseif borders[2] and not borders[1] then owner = 2 end
                for _, c in ipairs(queue) do terr[c[2]][c[1]] = owner end
                if owner == 1 then black = black + #queue end
                if owner == 2 then white = white + #queue end
            end
        end
    end
    self.territory = terr
    local w_total = white + 6.5
    self.result = string.format(_("黑 %d 目 · 白 %.1f 目（含贴目） · %s胜"),
        black, w_total, black > w_total and _("黑") or _("白"))
    if self:opt("mode") == 1 and black > w_total then
        self.wins = self.wins + 1
        G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        self:setBest(self.wins, "wins")
    end
    self:refresh("full")
end

function M:pos(x, y)
    local g = self.geom
    return g.x + (x - 1) * g.cell, g.y + (y - 1) * g.cell
end

function M:onContentTap(x, y)
    if self.finished or self.busy or not self.geom then return end
    local g = self.geom
    local cx = math.floor((x - g.x) / g.cell + 0.5) + 1
    local cy = math.floor((y - g.y) / g.cell + 0.5) + 1
    if cx < 1 or cy < 1 or cx > self.n or cy > self.n then return end
    local px, py = self:pos(cx, cy)
    if (x - px) ^ 2 + (y - py) ^ 2 > (g.cell * 0.55) ^ 2 then return end
    self:play(cx, cy)
end

function M:onControl(id)
    if id == "pass" then
        self:pass()
    elseif id == "undo" then
        self.ai_token = (self.ai_token or 0) + 1
        local function restore(h)
            self.board = h.board
            self.captures = h.captures
            self.turn = h.turn
            self.passes = h.passes
            self.last = h.last
            self.prev_hash = h.prev_hash
        end
        local h = table.remove(self.history)
        if h then restore(h) end
        if self:opt("mode") == 1 and self.turn == 2 then
            local h2 = table.remove(self.history)
            if h2 then restore(h2) end
        end
        self.finished = false
        self.busy = false
        self.result = nil
        self.territory = nil
        self.message = h and _("已撤销") or nil
    elseif id == "resign" then
        if self.finished then return end
        self.finished = true
        self.busy = false
        self.result = string.format(_("%s认输，%s胜"),
            self.turn == 1 and _("黑方") or _("白方"),
            self.turn == 1 and _("白方") or _("黑方"))
        self:refresh("full")
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("停一手"), id = "pass" }, { label = _("悔棋"), id = "undo" },
          { label = _("认输"), id = "resign" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then return self.result or _("对局结束") end
    local s = string.format(_("%s落子 · 提子 黑%d/白%d · 胜局 %d"),
        self.turn == 1 and _("黑方") or _("白方"),
        self.captures[1], self.captures[2], self.wins)
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local n = self.n
    local cell = math.floor(math.min(area.w / n, area.h / n))
    if cell < 6 then cell = 6 end
    local size = cell * (n - 1)
    local gx = area.x + math.floor((area.w - size) / 2)
    local gy = area.y + math.floor((area.h - size) / 2)
    self.geom = { x = gx, y = gy, cell = cell }
    local thin = math.max(1, U.scale(1))
    for i = 1, n do
        U.hline(bb, gx, gy + (i - 1) * cell, size, thin)
        U.vline(bb, gx + (i - 1) * cell, gy, size, thin)
    end
    local stars
    if n == 9 then
        stars = { { 3, 3 }, { 3, 7 }, { 5, 5 }, { 7, 3 }, { 7, 7 } }
    else
        stars = { { 4, 4 }, { 4, 7 }, { 4, 10 }, { 7, 4 }, { 7, 7 }, { 7, 10 },
            { 10, 4 }, { 10, 7 }, { 10, 10 } }
    end
    for _, s in ipairs(stars) do
        local px, py = self:pos(s[1], s[2])
        U.disc(bb, px, py, math.max(2, math.floor(cell * 0.11)), U.BLACK)
    end
    if self.territory then
        for y = 1, n do
            for x = 1, n do
                if self.board[y][x] == 0 and self.territory[y][x] ~= 0 then
                    local px, py = self:pos(x, y)
                    U.disc(bb, px, py, math.max(1, math.floor(cell * 0.07)), U.BLACK)
                end
            end
        end
    end
    for y = 1, n do
        for x = 1, n do
            local v = self.board[y][x]
            if v ~= 0 then
                local px, py = self:pos(x, y)
                local rad = math.floor(cell * 0.46)
                if v == 1 then
                    U.disc(bb, px, py, rad, U.BLACK)
                else
                    U.disc(bb, px, py, rad, U.WHITE)
                    U.ring(bb, px, py, rad, math.max(2, thin), U.BLACK)
                end
                if self.last and self.last.x == x and self.last.y == y then
                    U.disc(bb, px, py, math.max(2, math.floor(cell * 0.13)),
                        v == 1 and U.WHITE or U.BLACK)
                end
            end
        end
    end
end

return M
