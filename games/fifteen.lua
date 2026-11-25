local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "fifteen",
    title = _("数字华容道"),
    help_text = _([[
滑动数字，把 1、2、3… 按顺序排好，空位留在右下角。

• 点击空位旁边的数字即可移动，也可以滑动屏幕
• 打乱过程只走合法步，保证一定能还原
• 菜单 → 设置可切换 3×3 / 4×4 / 5×5

步数越少越好，记录按棋盘大小分别保存。]]),
    best_lower = true,
    options = {
        { id = "size", label = _("棋盘"), values = { "3×3", "4×4", "5×5" }, default = 2 },
    },
}

local SIZES = { 3, 4, 5 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = SIZES[self:opt("size")] or 4
    self.count = self.n * self.n
    self.board = {}
    for i = 1, self.count - 1 do self.board[i] = i end
    self.board[self.count] = 0
    self.blank = self.count
    self.moves = 0
    self.history = {}
    self.finished = false
    self.best = self:getBest("best" .. self.n)
    for _ = 1, self.n * self.n * 40 do
        local neighbors = self:neighbors(self.blank)
        self:swap(neighbors[U.randInt(#neighbors)])
    end
    if self:isSolved() then
        local neighbors = self:neighbors(self.blank)
        self:swap(neighbors[1])
    end
    self.moves = 0
    self.history = {}
end

function M:neighbors(idx)
    local n = self.n
    local x = (idx - 1) % n + 1
    local y = math.floor((idx - 1) / n) + 1
    local out = {}
    if x > 1 then out[#out + 1] = idx - 1 end
    if x < n then out[#out + 1] = idx + 1 end
    if y > 1 then out[#out + 1] = idx - n end
    if y < n then out[#out + 1] = idx + n end
    return out
end

function M:swap(idx)
    self.board[self.blank], self.board[idx] = self.board[idx], self.board[self.blank]
    self.blank = idx
end

function M:isSolved()
    for i = 1, self.count - 1 do
        if self.board[i] ~= i then return false end
    end
    return self.board[self.count] == 0
end

function M:move(idx)
    if self.finished then return end
    local ok = false
    for _, nb in ipairs(self:neighbors(self.blank)) do
        if nb == idx then ok = true break end
    end
    if not ok then return end
    self.history[#self.history + 1] = self.blank
    self:swap(idx)
    self.moves = self.moves + 1
    if self:isSolved() then
        self.finished = true
        if self:setBest(self.moves, "best" .. self.n) then
            self.message = _("新纪录！")
        end
        self:refresh("full")
    end
end

function M:onContentTap(x, y)
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    self:move((cy - 1) * self.n + cx)
end

function M:onDirection(dir)
    if self.finished then return end
    local n = self.n
    local bx = (self.blank - 1) % n + 1
    local by = math.floor((self.blank - 1) / n) + 1
    local tx, ty = bx, by
    if dir == "up" then ty = by + 1
    elseif dir == "down" then ty = by - 1
    elseif dir == "left" then tx = bx + 1
    elseif dir == "right" then tx = bx - 1
    end
    if tx < 1 or ty < 1 or tx > n or ty > n then return end
    self:move((ty - 1) * n + tx)
end

function M:onControl(id)
    if id == "undo" then
        local last = table.remove(self.history)
        if last then
            self:swap(last)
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
        { { label = _("悔棋"), id = "undo" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local best = self.best and string.format(_("· 最佳 %d 步"), self.best) or ""
    if self.finished then
        return string.format(_("完成！%d 步 %s%s"), self.moves, best,
            self.message and (" · " .. self.message) or "")
    end
    return string.format(_("%d×%d · %d 步 %s"), self.n, self.n, self.moves, best)
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    local face = g.cw >= U.scale(58) and self.face_big or self.face_text
    for y = 1, self.n do
        for x = 1, self.n do
            local idx = (y - 1) * self.n + x
            local r = U.cell(g, x, y)
            local v = self.board[idx]
            if v == 0 then
                U.dither(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK, 4)
                U.border(bb, r.x, r.y, r.w, r.h, thick)
            else
                U.fill(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.WHITE)
                U.border(bb, r.x, r.y, r.w, r.h, thick)
                U.text(bb, face, v, r.x, r.y, r.w, r.h, "center", true)
                -- corner marks for tiles that can move
                for _, nb in ipairs(self:neighbors(self.blank)) do
                    if nb == idx then
                        local d = math.max(3, math.floor(g.cw * 0.07))
                        U.fill(bb, r.x + 3, r.y + 3, d, d, U.BLACK)
                        U.fill(bb, r.x + r.w - 3 - d, r.y + 3, d, d, U.BLACK)
                        U.fill(bb, r.x + 3, r.y + r.h - 3 - d, d, d, U.BLACK)
                        U.fill(bb, r.x + r.w - 3 - d, r.y + r.h - 3 - d, d, d, U.BLACK)
                    end
                end
            end
        end
    end
end

return M
