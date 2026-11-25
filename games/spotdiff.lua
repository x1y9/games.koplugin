local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "spotdiff",
    title = _("找不同"),
    help_text = _([[
左右两张图案看起来一样，其实有几处不同。

• 在右边的图案里找出所有不同的格子
• 点对了会画上圆圈，点错会记为失误
• 菜单 → 设置可调整难度

用时越短越好。]]),
    best_lower = true,
    options = {
        { id = "level", label = _("难度"), values = { _("简单"), _("普通"), _("困难") }, default = 2 },
    },
}

local SYMBOLS = { "春", "夏", "秋", "冬", "日", "月", "山", "水", "风", "花", "雪", "云" }
local LEVELS = {
    { n = 6, diffs = 4 },
    { n = 8, diffs = 6 },
    { n = 10, diffs = 8 },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local lv = LEVELS[self:opt("level")] or LEVELS[2]
    self.n = lv.n
    self.diff_count = lv.diffs
    self.left = {}
    self.right = {}
    self.diffs = {}
    self.found = {}
    self.mistakes = 0
    self.start_time = nil
    self.elapsed = 0
    self.finished = false
    for y = 1, self.n do
        self.left[y] = {}
        self.right[y] = {}
        for x = 1, self.n do
            local s = SYMBOLS[U.randInt(#SYMBOLS)]
            self.left[y][x] = s
            self.right[y][x] = s
        end
    end
    local cells = {}
    for y = 1, self.n do
        for x = 1, self.n do cells[#cells + 1] = { x, y } end
    end
    U.shuffle(cells)
    for i = 1, self.diff_count do
        local x, y = cells[i][1], cells[i][2]
        local old = self.right[y][x]
        local s = old
        while s == old do s = SYMBOLS[U.randInt(#SYMBOLS)] end
        self.right[y][x] = s
        self.diffs[(y - 1) * self.n + x] = true
    end
    self.best = self:getBest("best" .. self:opt("level"))
end

function M:foundCount()
    local c = 0
    for _ in pairs(self.found) do c = c + 1 end
    return c
end

function M:onContentTap(x, y)
    if self.finished then return end
    local g = self.grid_right
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    local idx = (cy - 1) * self.n + cx
    if self.start_time == nil then self.start_time = os.time() end
    if self.found[idx] then return end
    if self.diffs[idx] then
        self.found[idx] = true
        self.message = nil
        if self:foundCount() >= self.diff_count then
            self.finished = true
            self.elapsed = os.time() - self.start_time
            if self:setBest(self.elapsed, "best" .. self:opt("level")) then
                self.message = _("新纪录！")
            end
            self:refresh("full")
        end
    else
        self.mistakes = self.mistakes + 1
        self.message = _("这里没有不同")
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
            U.formatTime(self.elapsed), self.mistakes, best,
            self.message and (" · " .. self.message) or "")
    end
    if self.start_time then self.elapsed = os.time() - self.start_time end
    return string.format(_("已找到 %d/%d · 失误 %d · 用时 %s %s%s"),
        self:foundCount(), self.diff_count, self.mistakes,
        U.formatTime(self.elapsed), best,
        self.message and (" · " .. self.message) or "")
end

function M:drawGrid(bb, g, cells, mark_found, is_right)
    local thick = math.max(2, U.scale(1))
    local face = g.cw >= U.scale(34) and self.face_text or self.face_small
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick)
    for y = 1, self.n do
        for x = 1, self.n do
            local r = U.cell(g, x, y)
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, 1, U.BLACK)
            U.text(bb, face, cells[y][x], r.x, r.y, r.w, r.h, "center")
            if is_right and self.found[(y - 1) * self.n + x] then
                U.ring(bb, r.x + r.w / 2, r.y + r.h / 2,
                    math.floor(math.min(r.w, r.h) / 2) - 2,
                    math.max(2, math.floor(thick * 1.5)))
            end
        end
    end
end

function M:drawContent(bb, area)
    local gap = math.max(U.scale(8), 6)
    local half = math.floor((area.w - gap) / 2)
    local left_area = U.rect(area.x, area.y, half, area.h)
    local right_area = U.rect(area.x + half + gap, area.y, half, area.h)
    self.grid_left = U.grid(left_area, self.n, self.n)
    self.grid_right = U.grid(right_area, self.n, self.n)
    self:drawGrid(bb, self.grid_left, self.left, false, false)
    self:drawGrid(bb, self.grid_right, self.right, true, true)
    U.text(bb, self.face_small, _("原图"), self.grid_left.x, self.grid_left.y - U.scale(18),
        self.grid_left.w, U.scale(16), "center")
    U.text(bb, self.face_small, _("找不同"), self.grid_right.x, self.grid_right.y - U.scale(18),
        self.grid_right.w, U.scale(16), "center")
end

return M
