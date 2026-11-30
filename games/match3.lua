local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "match3",
    title = _("消消乐"),
    help_text = _([[
    交换相邻的两个图案，让三个或更多相同图案连成一线。

• 点击一个图案，再点击相邻图案交换；也可从图案向相邻方向滑动
• 交换后不能消除会自动换回来
• 消除后上方图案落下，可能产生连锁
• 没有可消的组合时会自动重排

分数越高越好。菜单 → 设置可切换图案种类。]]),
    options = {
        { id = "kinds", label = _("图案种类"), values = { _("5 种"), _("6 种") }, default = 1 },
    },
}

local N = 8

function M:onOptionChanged()
    self:newGame()
end

function M:fillCell(x, y)
    local kinds = self:opt("kinds") == 1 and 5 or 6
    local bad = {}
    if x >= 3 and self.board[y][x - 1] == self.board[y][x - 2] then
        bad[self.board[y][x - 1]] = true
    end
    if y >= 3 and self.board[y - 1][x] == self.board[y - 2][x] then
        bad[self.board[y - 1][x]] = true
    end
    local choices = {}
    for k = 1, kinds do
        if not bad[k] then choices[#choices + 1] = k end
    end
    if #choices == 0 then
        for k = 1, kinds do choices[#choices + 1] = k end
    end
    return choices[U.randInt(#choices)]
end

function M:resetGame()
    self.gen = (self.gen or 0) + 1
    self.n = N
    self.board = {}
    for y = 1, N do
        self.board[y] = {}
        for x = 1, N do
            self.board[y][x] = 0
        end
    end
    for y = 1, N do
        for x = 1, N do
            self.board[y][x] = self:fillCell(x, y)
        end
    end
    self.selected = nil
    self.score = 0
    self.moves = 0
    self.combo = 0
    self.busy = false
    self.finished = false
    self.message = nil
    self.grid = nil
    if not self:hasMoves() then self:reshuffle() end
end

function M:findMatches()
    local marks = {}
    local count = 0
    for y = 1, N do
        local run = 1
        for x = 2, N + 1 do
            local same = x <= N and self.board[y][x] ~= 0 and self.board[y][x] == self.board[y][x - 1]
            if same then
                run = run + 1
            else
                if run >= 3 then
                    for k = x - run, x - 1 do
                        local key = y * 100 + k
                        if not marks[key] then marks[key] = true; count = count + 1 end
                    end
                end
                run = 1
            end
        end
    end
    for x = 1, N do
        local run = 1
        for y = 2, N + 1 do
            local same = y <= N and self.board[y][x] ~= 0 and self.board[y][x] == self.board[y - 1][x]
            if same then
                run = run + 1
            else
                if run >= 3 then
                    for k = y - run, y - 1 do
                        local key = k * 100 + x
                        if not marks[key] then marks[key] = true; count = count + 1 end
                    end
                end
                run = 1
            end
        end
    end
    return marks, count
end

function M:applyGravity()
    for x = 1, N do
        local write = N
        for y = N, 1, -1 do
            if self.board[y][x] ~= 0 then
                self.board[write][x] = self.board[y][x]
                write = write - 1
            end
        end
        for y = write, 1, -1 do
            self.board[y][x] = self:fillCell(x, y)
        end
    end
end

function M:resolve()
    local gen = self.gen
    local marks, count = self:findMatches()
    if count == 0 then
        self.busy = false
        self.combo = 0
        if not self:hasMoves() then
            self:reshuffle()
            self.message = _("没有可消的组合，已自动重排")
        end
        self.new_record = self:setBest(self.score, "best")
        self:refresh()
        return
    end
    self.combo = self.combo + 1
    self.score = self.score + count * 10 * self.combo
    for key in pairs(marks) do
        local y = math.floor(key / 100)
        local x = key % 100
        self.board[y][x] = 0
    end
    self.message = string.format(_("+%d 分"), count * 10 * self.combo)
    self:applyGravity()
    self:refresh()
    self:after(0.32, function()
        if self._closed or gen ~= self.gen then return end
        self:resolve()
    end)
end

function M:canSwap(x1, y1, x2, y2)
    if math.abs(x1 - x2) + math.abs(y1 - y2) ~= 1 then return false end
    self.board[y1][x1], self.board[y2][x2] = self.board[y2][x2], self.board[y1][x1]
    local _, count = self:findMatches()
    if count == 0 then
        self.board[y1][x1], self.board[y2][x2] = self.board[y2][x2], self.board[y1][x1]
        return false
    end
    -- keep swapped
    return true
end

function M:performSwap(x1, y1, x2, y2)
    if not self:canSwap(x1, y1, x2, y2) then
        self.selected = { x = x2, y = y2 }
        self.message = _("这两个图案不能交换")
        return false
    end
    self.selected = nil
    self.moves = self.moves + 1
    self.busy = true
    self.combo = 0
    self:resolve()
    return true
end

function M:hasMoves()
    for y = 1, N do
        for x = 1, N do
            if x < N then
                self.board[y][x], self.board[y][x + 1] = self.board[y][x + 1], self.board[y][x]
                local _, c = self:findMatches()
                self.board[y][x], self.board[y][x + 1] = self.board[y][x + 1], self.board[y][x]
                if c > 0 then return true end
            end
            if y < N then
                self.board[y][x], self.board[y + 1][x] = self.board[y + 1][x], self.board[y][x]
                local _, c = self:findMatches()
                self.board[y][x], self.board[y + 1][x] = self.board[y + 1][x], self.board[y][x]
                if c > 0 then return true end
            end
        end
    end
    return false
end

function M:reshuffle()
    local values = {}
    for y = 1, N do
        for x = 1, N do values[#values + 1] = self.board[y][x] end
    end
    for _ = 1, 60 do
        U.shuffle(values)
        local k = 1
        for y = 1, N do
            for x = 1, N do
                self.board[y][x] = values[k]
                k = k + 1
            end
        end
        local _, count = self:findMatches()
        if count == 0 and self:hasMoves() then break end
    end
    self.selected = nil
end

function M:onContentTap(x, y)
    if self.busy or self.finished or not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    if not self.selected then
        self.selected = { x = cx, y = cy }
        return
    end
    local a = self.selected
    if a.x == cx and a.y == cy then
        self.selected = nil
        return
    end
    self:performSwap(a.x, a.y, cx, cy)
end

function M:onContentSwipe(dir, x, y)
    if self.busy or self.finished or not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    local dx, dy = 0, 0
    if dir == "left" then dx = -1
    elseif dir == "right" then dx = 1
    elseif dir == "up" then dy = -1
    elseif dir == "down" then dy = 1
    else return end
    local tx, ty = cx + dx, cy + dy
    if tx < 1 or tx > N or ty < 1 or ty > N then return end
    self:performSwap(cx, cy, tx, ty)
end

function M:onControl(id)
    if id == "shuffle" and not self.busy then
        self:reshuffle()
        self.message = _("已重排")
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("重排"), id = "shuffle" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:statusValue()
    return string.format(_("分数 %d · 最佳 %s · 步数 %d%s"), self.score,
        self:formatRecord("best"), self.moves,
        self.message and (" · " .. self.message) or "")
end

function M:getStatus()
    return self:statusValue()
end

function M:drawSymbol(bb, r, kind)
    local cx, cy = r.x + r.w / 2, r.y + r.h / 2
    local rad = math.floor(math.min(r.w, r.h) * 0.28)
    local thick = math.max(2, math.floor(rad * 0.42))
    if kind == 1 then
        U.disc(bb, cx, cy, rad, U.BLACK)
    elseif kind == 2 then
        U.ring(bb, cx, cy, rad, thick, U.BLACK)
    elseif kind == 3 then
        U.line(bb, cx - rad, cy - rad, cx + rad, cy + rad, thick)
        U.line(bb, cx + rad, cy - rad, cx - rad, cy + rad, thick)
    elseif kind == 4 then
        U.border(bb, cx - rad, cy - rad, rad * 2, rad * 2, thick)
    elseif kind == 5 then
        U.line(bb, cx, cy - rad, cx + rad, cy + rad, thick)
        U.line(bb, cx + rad, cy + rad, cx - rad, cy + rad, thick)
        U.line(bb, cx - rad, cy + rad, cx, cy - rad, thick)
    else
        U.line(bb, cx - rad, cy, cx + rad, cy, thick)
        U.line(bb, cx, cy - rad, cx, cy + rad, thick)
    end
end

function M:drawContent(bb, area)
    local g = U.grid(area, N, N)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    for y = 1, N do
        for x = 1, N do
            local r = U.cell(g, x, y)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            local sel = self.selected and self.selected.x == x and self.selected.y == y
            if sel then
                U.dither(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK, 4)
                U.border(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, math.max(3, thick), U.BLACK)
            end
            local v = self.board[y][x]
            if v and v > 0 then
                local inner = U.rect(r.x + r.w * 0.16, r.y + r.h * 0.16, r.w * 0.68, r.h * 0.68)
                self:drawSymbol(bb, inner, v)
            end
        end
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

return M
