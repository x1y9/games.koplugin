local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "klotski",
    title = _("华容道"),
    best_lower = true,
    help_text = _([[
    移动棋子，让 2×2 的“曹操”从底部中央出口离开。

• 点击棋子选中（粗边框），然后用方向键/滑动移动
• 也可以选中后点击棋子旁边的空格
• 棋子只能平移到相邻的空位，不能旋转或重叠
• 步数越少越好

经典“横刀立马”布局，试着用最少的步数放走曹操。]]),
}

local LAYOUT = {
    { name = _("曹操"), x = 2, y = 1, w = 2, h = 2, big = true },
    { name = _("张飞"), x = 1, y = 1, w = 1, h = 2 },
    { name = _("赵云"), x = 4, y = 1, w = 1, h = 2 },
    { name = _("马超"), x = 1, y = 3, w = 1, h = 2 },
    { name = _("黄忠"), x = 4, y = 3, w = 1, h = 2 },
    { name = _("关羽"), x = 2, y = 3, w = 2, h = 1 },
    { name = _("卒"), x = 1, y = 5, w = 1, h = 1, pawn = true },
    { name = _("卒"), x = 2, y = 4, w = 1, h = 1, pawn = true },
    { name = _("卒"), x = 3, y = 4, w = 1, h = 1, pawn = true },
    { name = _("卒"), x = 4, y = 5, w = 1, h = 1, pawn = true },
}

function M:resetGame()
    self.cols, self.rows = 4, 5
    self.pieces = {}
    for i, p in ipairs(LAYOUT) do
        self.pieces[i] = {
            name = p.name, x = p.x, y = p.y,
            w = p.w, h = p.h, big = p.big, pawn = p.pawn,
        }
    end
    self.selected = nil
    self.moves = 0
    self.history = {}
    self.finished = false
    self.message = nil
    self.grid = nil
end

function M:occupant(cx, cy, ignore)
    for i, p in ipairs(self.pieces) do
        if i ~= ignore and cx >= p.x and cx < p.x + p.w and cy >= p.y and cy < p.y + p.h then
            return i
        end
    end
    return nil
end

function M:canMove(index, dx, dy)
    local p = self.pieces[index]
    local nx, ny = p.x + dx, p.y + dy
    if nx < 1 or ny < 1 or nx + p.w - 1 > self.cols or ny + p.h - 1 > self.rows then
        return false
    end
    for yy = ny, ny + p.h - 1 do
        for xx = nx, nx + p.w - 1 do
            local other = self:occupant(xx, yy, index)
            if other then return false end
        end
    end
    return true
end

function M:move(index, dx, dy)
    if self.finished or not self:canMove(index, dx, dy) then return false end
    local p = self.pieces[index]
    self.history[#self.history + 1] = { index = index, dx = dx, dy = dy }
    p.x = p.x + dx
    p.y = p.y + dy
    self.moves = self.moves + 1
    self:checkWin()
    return true
end

function M:checkWin()
    local cc = self.pieces[1]
    if cc.x == 2 and cc.y == 4 then
        self.finished = true
        self.selected = nil
        self.new_record = self:setBest(self.moves, "best")
        self.message = _("曹操成功脱身！")
        self:refresh("full")
    end
end

function M:onDirection(dir)
    if self.finished or not self.selected then return end
    local dx, dy = 0, 0
    if dir == "up" then dy = -1
    elseif dir == "down" then dy = 1
    elseif dir == "left" then dx = -1
    elseif dir == "right" then dx = 1 end
    self:move(self.selected, dx, dy)
end

function M:onContentTap(x, y)
    if self.finished or not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    local idx = self:occupant(cx, cy)
    if idx then
        self.selected = (self.selected == idx) and nil or idx
        return
    end
    if not self.selected then return end
    local p = self.pieces[self.selected]
    local dx, dy = 0, 0
    if cx < p.x then dx = -1
    elseif cx > p.x + p.w - 1 then dx = 1
    elseif cy < p.y then dy = -1
    elseif cy > p.y + p.h - 1 then dy = 1 end
    if dx ~= 0 or dy ~= 0 then
        if dx ~= 0 and not self:canMove(self.selected, dx, 0) then
            dx = 0
            if cy < p.y then dy = -1 elseif cy > p.y + p.h - 1 then dy = 1 end
        end
        self:move(self.selected, dx, dy)
    end
end

function M:onControl(id)
    if id == "undo" then
        local h = table.remove(self.history)
        if h then
            local p = self.pieces[h.index]
            p.x = p.x - h.dx
            p.y = p.y - h.dy
            self.moves = math.max(0, self.moves - 1)
            self.finished = false
            self.message = nil
        end
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("悔棋"), id = "undo", disabled = self.history and #self.history == 0 }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        return string.format(_("脱身！步数 %d · 最佳 %s"), self.moves, self:formatRecord("best"))
    end
    local who = self.selected and self.pieces[self.selected].name or _("未选中")
    return string.format(_("步数 %d · 最佳 %s · 选中：%s"),
        self.moves, self:formatRecord("best"), who)
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.cols, self.rows)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    -- exit zone
    local exit = U.rect(g.x + g.cw, g.y + g.ch * 3, g.cw * 2, g.ch * 2)
    U.dither(bb, exit.x, exit.y, exit.w, exit.h, U.BLACK, 4)
    U.border(bb, g.x, g.y, g.w, g.h, thick, U.BLACK)
    for i = 1, self.cols - 1 do
        U.vline(bb, g.x + i * g.cw, g.y, g.h, thin)
    end
    for i = 1, self.rows - 1 do
        U.hline(bb, g.x, g.y + i * g.ch, g.w, thin)
    end
    for i, p in ipairs(self.pieces) do
        local r = U.rect(g.x + (p.x - 1) * g.cw, g.y + (p.y - 1) * g.ch,
            p.w * g.cw, p.h * g.ch)
        local pad = math.max(2, math.floor(g.cw * 0.06))
        r = U.rect(r.x + pad, r.y + pad, r.w - pad * 2, r.h - pad * 2)
        U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
        local sel = self.selected == i
        U.border(bb, r.x, r.y, r.w, r.h, sel and math.max(3, thick + 1) or thick, U.BLACK)
        if sel then
            U.border(bb, r.x + 3, r.y + 3, r.w - 6, r.h - 6, thin, U.BLACK)
        end
        local face = p.big and self.face_big or (p.pawn and self.face_text or self.face_title)
        U.text(bb, face, U.fit(face, p.name, r.w - 8, true), r.x + 4, r.y, r.w - 8, r.h, "center", true)
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

return M
