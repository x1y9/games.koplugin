local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "linkgame",
    title = _("连连看"),
    best_lower = true,
    help_text = _([[
    找出两个相同的图案，用不超过两次转弯的线连起来。

• 点击第一个图案，再点击相同的第二个图案
• 连线可以穿过空白格，也可以绕到棋盘外面
• 消除所有图案即获胜
• “重排”会打乱剩下的图案

用时越短越好。]]),
}

local COLS, ROWS = 8, 10
local SYMBOLS = { "一", "二", "三", "四", "五", "六", "七", "八" }

function M:resetGame()
    self.cols, self.rows = COLS, ROWS
    self.board = {}
    for y = 1, self.rows + 2 do
        self.board[y] = {}
        for x = 1, self.cols + 2 do self.board[y][x] = 0 end
    end
    local values = {}
    local total = COLS * ROWS
    for i = 1, total do
        values[i] = ((i - 1) % #SYMBOLS) + 1
    end
    U.shuffle(values)
    local k = 1
    for y = 2, self.rows + 1 do
        for x = 2, self.cols + 1 do
            self.board[y][x] = values[k]
            k = k + 1
        end
    end
    if not self:hasMoves() then self:shuffleBoard() end
    self.selected = nil
    self.remaining = total
    self.start_time = nil
    self.elapsed = 0
    self.path = nil
    self.moves = 0
    self.finished = false
    self.message = nil
    self.grid = nil
end

function M:hasMoves()
    local cells = {}
    for y = 2, self.rows + 1 do
        for x = 2, self.cols + 1 do
            if self.board[y][x] ~= 0 then cells[#cells + 1] = { x, y } end
        end
    end
    for i = 1, #cells do
        for j = i + 1, #cells do
            local a, b = cells[i], cells[j]
            if self.board[a[2]][a[1]] == self.board[b[2]][b[1]] then
                if self:findPath(a[1], a[2], b[1], b[2]) then return true end
            end
        end
    end
    return false
end

function M:shuffleBoard()
    local values = {}
    for y = 2, self.rows + 1 do
        for x = 2, self.cols + 1 do
            if self.board[y][x] ~= 0 then values[#values + 1] = self.board[y][x] end
        end
    end
    for _ = 1, 40 do
        U.shuffle(values)
        local k = 1
        for y = 2, self.rows + 1 do
            for x = 2, self.cols + 1 do
                if self.board[y][x] ~= 0 then
                    self.board[y][x] = values[k]
                    k = k + 1
                end
            end
        end
        if self:hasMoves() then break end
    end
end

function M:empty(x, y)
    return self.board[y] and self.board[y][x] == 0
end

function M:lineClear(x1, y1, x2, y2)
    if x1 == x2 then
        local lo, hi = math.min(y1, y2), math.max(y1, y2)
        for y = lo + 1, hi - 1 do
            if not self:empty(x1, y) then return false end
        end
        return true
    elseif y1 == y2 then
        local lo, hi = math.min(x1, x2), math.max(x1, x2)
        for x = lo + 1, hi - 1 do
            if not self:empty(x, y1) then return false end
        end
        return true
    end
    return false
end

--- Returns a list of corner points (including both ends) or nil.
function M:findPath(x1, y1, x2, y2)
    if x1 == x2 and y1 == y2 then return nil end
    if (x1 == x2 or y1 == y2) and self:lineClear(x1, y1, x2, y2) then
        return { { x1, y1 }, { x2, y2 } }
    end
    -- one turn
    local corners = { { x1, y2 }, { x2, y1 } }
    for _, c in ipairs(corners) do
        if self:empty(c[1], c[2]) and self:lineClear(x1, y1, c[1], c[2])
            and self:lineClear(c[1], c[2], x2, y2) then
            return { { x1, y1 }, { c[1], c[2] }, { x2, y2 } }
        end
    end
    -- two turns: walk along the row / column of the first piece
    for x = 0, self.cols + 1 do
        if self:empty(x, y1) and self:lineClear(x1, y1, x, y1) then
            local c1 = { x, y1 }
            local c2 = { x, y2 }
            if self:empty(c2[1], c2[2]) and self:lineClear(c1[1], c1[2], c2[1], c2[2])
                and self:lineClear(c2[1], c2[2], x2, y2) then
                return { { x1, y1 }, c1, c2, { x2, y2 } }
            end
        end
    end
    for y = 0, self.rows + 1 do
        if self:empty(x1, y) and self:lineClear(x1, y1, x1, y) then
            local c1 = { x1, y }
            local c2 = { x2, y }
            if self:empty(c2[1], c2[2]) and self:lineClear(c1[1], c1[2], c2[1], c2[2])
                and self:lineClear(c2[1], c2[2], x2, y2) then
                return { { x1, y1 }, c1, c2, { x2, y2 } }
            end
        end
    end
    return nil
end

function M:clearPathSoon()
    if self.path_token then self:cancelAfter(self.path_token) end
    self.path_token = self:after(0.7, function()
        self.path = nil
        self.path_token = nil
        self:refresh()
    end)
end

function M:onContentTap(x, y)
    if self.finished or not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    cx, cy = cx + 1, cy + 1
    local v = self.board[cy][cx]
    if v == 0 then return end
    if not self.start_time then self.start_time = os.time() end
    if not self.selected then
        self.selected = { x = cx, y = cy }
        return
    end
    if self.selected.x == cx and self.selected.y == cy then
        self.selected = nil
        return
    end
    local a = self.selected
    if self.board[a.y][a.x] == v then
        local path = self:findPath(a.x, a.y, cx, cy)
        if path then
            self.board[a.y][a.x] = 0
            self.board[cy][cx] = 0
            self.remaining = self.remaining - 2
            self.moves = self.moves + 1
            self.path = path
            self.selected = nil
            self:clearPathSoon()
            self:checkEnd()
            return
        end
    end
    self.selected = { x = cx, y = cy }
end

function M:checkEnd()
    if self.remaining <= 0 then
        self.finished = true
        self.elapsed = self.start_time and (os.time() - self.start_time) or 0
        self.new_record = self:setBest(self.elapsed, "best")
        self.message = _("全部消除！")
        self:refresh("full")
    elseif not self:hasMoves() then
        self:shuffleBoard()
        self.message = _("没有可连的图案，已自动重排")
        self:refresh("full")
    end
end

function M:onControl(id)
    if id == "shuffle" then
        self:shuffleBoard()
        self.selected = nil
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

function M:getStatus()
    if self.finished then
        return string.format(_("胜利！用时 %s · 最佳 %s"),
            U.formatTime(self.elapsed), self:formatRecord("best", "time"))
    end
    if self.start_time then self.elapsed = os.time() - self.start_time end
    return string.format(_("剩余 %d 对 · 用时 %s · 最佳 %s%s"),
        math.floor(self.remaining / 2), U.formatTime(self.elapsed),
        self:formatRecord("best", "time"), self.selected and _(" · 已选中") or "")
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.cols, self.rows)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    for y = 1, self.rows do
        for x = 1, self.cols do
            local r = U.cell(g, x, y)
            local v = self.board[y + 1][x + 1]
            if v ~= 0 then
                U.fill(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.WHITE)
                U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
                local sel = self.selected and self.selected.x == x + 1 and self.selected.y == y + 1
                if sel then
                    U.border(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, math.max(3, thick), U.BLACK)
                end
                U.text(bb, self.face_big, SYMBOLS[v], r.x, r.y, r.w, r.h, "center", true)
            end
        end
    end
    if self.path then
        local lw = math.max(2, thick)
        for i = 1, #self.path - 1 do
            local a, b = self.path[i], self.path[i + 1]
            local ax, ay = g.x + (a[1] - 1.5) * g.cw, g.y + (a[2] - 1.5) * g.ch
            local bx, by = g.x + (b[1] - 1.5) * g.cw, g.y + (b[2] - 1.5) * g.ch
            U.line(bb, ax, ay, bx, by, lw, U.BLACK)
        end
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

return M
