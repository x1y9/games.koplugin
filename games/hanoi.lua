local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "hanoi",
    title = _("汉诺塔"),
    help_text = _([[
把所有圆盘从最左边的柱子移到最右边的柱子。

• 每次只能移动一个圆盘
• 大盘不能压在小盘上面
• 点击柱子拿起最上面的圆盘，再点击另一根柱子放下
• 最少步数：2ⁿ−1

菜单 → 设置可调整圆盘数量与柱子数量（3 或 4 根）。]]),
    best_lower = true,
    options = {
        { id = "disks", label = _("圆盘"), values = { "3", "4", "5", "6", "7" }, default = 4 },
        { id = "pegs", label = _("柱子"), values = { "3", "4" }, default = 1 },
    },
}

local DISKS = { 3, 4, 5, 6, 7 }

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.n = DISKS[self:opt("disks")] or 4
    self.peg_count = self:opt("pegs") == 2 and 4 or 3
    self.pegs = {}
    for i = 1, self.peg_count do self.pegs[i] = {} end
    for d = self.n, 1, -1 do
        table.insert(self.pegs[1], d)
    end
    self.selected = nil
    self.moves = 0
    self.history = {}
    self.finished = false
    self.best = self:getBest()
end

function M:top(i)
    local p = self.pegs[i]
    return p[#p]
end

function M:pegAt(x)
    if not self.peg_rects then return nil end
    for i, r in ipairs(self.peg_rects) do
        if x >= r.x and x < r.x + r.w then return i end
    end
    return nil
end

function M:onContentTap(x, y)
    if self.finished then return end
    local i = self:pegAt(x)
    if not i then return end
    if self.selected == nil then
        if #self.pegs[i] > 0 then
            self.selected = i
            self.message = _("已拿起圆盘")
        end
        return
    end
    if self.selected == i then
        self.selected = nil
        self.message = nil
        return
    end
    local moving = self:top(self.selected)
    local dest = self:top(i)
    if dest and dest < moving then
        self.message = _("大盘不能压在小盘上")
        return
    end
    table.remove(self.pegs[self.selected])
    table.insert(self.pegs[i], moving)
    self.history[#self.history + 1] = { self.selected, i }
    self.moves = self.moves + 1
    self.selected = nil
    self.message = nil
    if #self.pegs[self.peg_count] == self.n then
        self.finished = true
        local optimal = 2 ^ self.n - 1
        self.message = self.moves == optimal and _("完美！") or nil
        if self:setBest(self.moves) then
            self.message = _("新纪录！")
        end
        self:refresh("full")
    end
end

function M:onControl(id)
    if id == "undo" then
        local last = table.remove(self.history)
        if last then
            local disk = table.remove(self.pegs[last[2]])
            table.insert(self.pegs[last[1]], disk)
            self.moves = math.max(0, self.moves - 1)
            self.selected = nil
            self.finished = false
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
    local optimal = 2 ^ self.n - 1
    local best = self.best and string.format(_("· 最佳 %d 步"), self.best) or ""
    if self.finished then
        return string.format(_("完成！%d 步（最少 %d 步）%s%s"), self.moves, optimal, best,
            self.message and (" · " .. self.message) or "")
    end
    return string.format(_("%d 盘 · %d 步 · 最少 %d 步 %s%s"), self.n, self.moves, optimal, best,
        self.message and (" · " .. self.message) or "")
end

function M:drawContent(bb, area)
    local n = self.n
    local pc = self.peg_count
    local peg_gap = math.floor(area.w / pc)
    local disk_h = math.max(6, math.min(math.floor(area.h / (n + 2)), U.scale(22)))
    local base_y = area.y + area.h - math.max(U.scale(18), 10)
    local top_y = base_y - disk_h * n - U.scale(8)
    local max_disk_w = math.floor(peg_gap * 0.84)

    self.peg_rects = {}
    for i = 1, pc do
        local cx = area.x + peg_gap * (i - 1) + peg_gap / 2
        self.peg_rects[i] = U.rect(area.x + peg_gap * (i - 1), area.y, peg_gap, area.h)
        local selected = self.selected == i
        U.vline(bb, cx - math.max(2, U.scale(2)), top_y,
            base_y - top_y, math.max(2, U.scale(2)), U.BLACK)
        local stack = self.pegs[i]
        for k = 1, #stack do
            local d = stack[k]
            local w = math.floor(max_disk_w * (d + 1) / (n + 1))
            local x = math.floor(cx - w / 2)
            local y = base_y - disk_h * k
            local r = U.rect(x, y + 1, w, disk_h - 2)
            if d % 2 == 0 then
                U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
                U.border(bb, r.x, r.y, r.w, r.h, math.max(2, U.scale(1)))
            else
                U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
            end
        end
        if selected and #stack > 0 then
            local d = stack[#stack]
            local w = math.floor(max_disk_w * (d + 1) / (n + 1))
            local x = math.floor(cx - w / 2)
            local y = base_y - disk_h * #stack
            U.border(bb, x - 3, y, w + 6, disk_h, math.max(2, U.scale(2)))
        end
    end
    U.hline(bb, area.x, base_y, area.w, math.max(3, U.scale(2)))
end

return M
