local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "schulte",
    title = _("舒尔特方格"),
    help_text = _([[
按 1、2、3… 的顺序依次点出所有数字。

• 第一次点击开始计时
• 点错会增加失误次数，但不会中断计时
• 菜单 → 设置可切换 3×3 到 6×6

用时越短越好，记录按棋盘大小分别保存。]]),
    best_lower = true,
    options = {
        { id = "size", label = _("棋盘"), values = { "3×3", "4×4", "5×5", "6×6" }, default = 3 },
    },
}

local SIZES = { 3, 4, 5, 6 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = SIZES[self:opt("size")] or 5
    self.count = self.n * self.n
    self.numbers = {}
    for i = 1, self.count do self.numbers[i] = i end
    U.shuffle(self.numbers)
    self.next = 1
    self.errors = 0
    self.start_time = nil
    self.elapsed = 0
    self.finished = false
    self.best = self:getBest("best" .. self.n)
end

function M:onContentTap(x, y)
    if self.finished then return end
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    local idx = (cy - 1) * self.n + cx
    local value = self.numbers[idx]
    if self.start_time == nil then
        self.start_time = os.time()
    end
    if value == self.next then
        self.next = self.next + 1
        if self.next > self.count then
            self.finished = true
            self.elapsed = os.time() - self.start_time
            if self:setBest(self.elapsed, "best" .. self.n) then
                self.message = _("新纪录！")
            end
            self:refresh("full")
        end
    else
        self.errors = self.errors + 1
        self.message = string.format(_("点错了，下一个是 %d"), self.next)
    end
end

function M:onControl(id)
    if id == "restart" then self:newGame() end
end

function M:getControls()
    return { { { label = _("重新开始"), id = "restart" } } }
end

function M:getStatus()
    local best = self.best and string.format(_("· 最佳 %s"), U.formatTime(self.best)) or ""
    if self.finished then
        return string.format(_("完成！用时 %s · 失误 %d %s%s"),
            U.formatTime(self.elapsed), self.errors, best,
            self.message and (" · " .. self.message) or "")
    end
    if self.start_time then
        self.elapsed = os.time() - self.start_time
    end
    return string.format(_("找 %d · 用时 %s · 失误 %d %s%s"),
        self.next, U.formatTime(self.elapsed), self.errors, best,
        self.message and (" · " .. self.message) or "")
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid_rect = g
    local thick = math.max(2, U.scale(1))
    local face = g.cw >= U.scale(58) and self.face_big or self.face_text
    for cy = 1, self.n do
        for cx = 1, self.n do
            local idx = (cy - 1) * self.n + cx
            local r = U.cell(g, cx, cy)
            local v = self.numbers[idx]
            U.fill(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thick)
            if v < self.next then
                U.fill(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, U.BLACK)
                U.text(bb, face, v, r.x, r.y, r.w, r.h, "center", true, U.WHITE)
            else
                U.text(bb, face, v, r.x, r.y, r.w, r.h, "center", true)
                if v == self.next then
                    local inset = math.max(3, math.floor(g.cw * 0.08))
                    U.border(bb, r.x + inset, r.y + inset,
                        r.w - inset * 2, r.h - inset * 2, thick)
                end
            end
        end
    end
end

return M
