local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "puzzle",
    title = _("拼图"),
    best_lower = true,
    help_text = _([[
    把被打乱的图块换回正确的位置。

• 点击一块，再点击另一块，两块就会交换
• 图块上的小数字是它原本的位置，可用来对照
• 图案是一张笑脸，位置正确时图案会连成整体
• 步数越少越好

菜单 → 设置可切换 3×3 / 4×4 / 5×5。]]),
    options = {
        { id = "size", label = _("难度"), values = { "3×3", "4×4", "5×5" }, default = 2 },
    },
}

local SIZES = { 3, 4, 5 }

function M:onOptionChanged()
    self:newGame()
end

function M:buildPattern(n)
    local res = n * 5
    local pat = {}
    for r = 1, res do
        pat[r] = {}
        for c = 1, res do
            local x = (c - 0.5) / res
            local y = (r - 0.5) / res
            local black = false
            local dx, dy = x - 0.5, y - 0.5
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist >= 0.34 and dist <= 0.41 then black = true end
            local ex, ey = x - 0.34, y - 0.36
            if ex * ex + ey * ey < 0.0022 then black = true end
            ex, ey = x - 0.66, y - 0.36
            if ex * ex + ey * ey < 0.0022 then black = true end
            local t = (x - 0.5) * 2
            local my = 0.60 + 0.16 * t * t
            if x > 0.27 and x < 0.73 and y > my and y < my + 0.055 then black = true end
            -- a few asymmetric hints so mirrored fragments do not look identical
            if x > 0.82 and y < 0.18 then black = true end
            if y > 0.86 and x > 0.86 then black = true end
            if math.abs((x - 0.08) - (0.92 - y)) < 0.018 and x < 0.25 and y > 0.7 then black = true end
            pat[r][c] = black
        end
    end
    return pat, res
end

function M:resetGame()
    local n = SIZES[self:opt("size")] or 4
    self.n = n
    local pat, res = self:buildPattern(n)
    self.pattern = pat
    self.res = res
    self.per = 5
    self.order = {}
    for i = 1, n * n do self.order[i] = i end
    local ok = false
    for _ = 1, 60 do
        U.shuffle(self.order)
        ok = true
        for i = 1, #self.order do
            if self.order[i] == i then ok = false; break end
        end
        if ok then break end
    end
    if not ok then
        -- deterministic derangement fallback
        for i = 1, #self.order do self.order[i] = (i % #self.order) + 1 end
    end
    self.selected = nil
    self.moves = 0
    self.finished = false
    self.message = nil
    self.grid = nil
end

function M:tileIndexAt(x, y)
    if not self.grid then return nil end
    return U.cellAt(self.grid, x, y)
end

function M:onContentTap(x, y)
    if self.finished then return end
    local cx, cy = self:tileIndexAt(x, y)
    if not cx then return end
    local idx = (cy - 1) * self.n + cx
    if not self.selected then
        self.selected = idx
        return
    end
    if self.selected == idx then
        self.selected = nil
        return
    end
    self.order[self.selected], self.order[idx] = self.order[idx], self.order[self.selected]
    self.moves = self.moves + 1
    self.selected = nil
    self:checkWin()
end

function M:checkWin()
    for i = 1, #self.order do
        if self.order[i] ~= i then return false end
    end
    self.finished = true
    self.new_record = self:setBest(self.moves, "best")
    self.message = _("拼好了！")
    self:refresh("full")
    return true
end

function M:onControl(id)
    if id == "restart" then
        self:newGame()
    elseif id == "shuffle" then
        U.shuffle(self.order)
        self.selected = nil
        self.moves = self.moves + 1
    end
end

function M:getControls()
    return {
        { { label = _("重新打乱"), id = "shuffle" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        return string.format(_("完成！%d 步 · 最佳 %s"), self.moves, self:formatRecord("best"))
    end
    return string.format(_("%d×%d · 步数 %d · 最佳 %s%s"), self.n, self.n, self.moves,
        self:formatRecord("best"), self.selected and _(" · 再点一块交换") or "")
end

function M:drawTile(bb, r, orig, is_selected)
    local n = self.n
    local t = orig - 1
    local tx = t % n
    local ty = math.floor(t / n)
    local per = self.per
    local cellw = r.w / per
    local cellh = r.h / per
    U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
    for py = 1, per do
        for px = 1, per do
            local gry = ty * per + py
            local grx = tx * per + px
            if self.pattern[gry] and self.pattern[gry][grx] then
                U.fill(bb, r.x + (px - 1) * cellw, r.y + (py - 1) * cellh,
                    math.ceil(cellw), math.ceil(cellh), U.BLACK)
            end
        end
    end
    local thick = math.max(1, U.scale(1))
    if is_selected then
        U.border(bb, r.x, r.y, r.w, r.h, math.max(3, thick + 1), U.BLACK)
        U.border(bb, r.x + 3, r.y + 3, r.w - 6, r.h - 6, thick, U.BLACK)
    else
        U.border(bb, r.x, r.y, r.w, r.h, thick, U.BLACK)
    end
    local label = tostring(orig)
    local lw = math.max(U.textWidth(self.face_small, label) + 4, math.floor(r.w * 0.18))
    U.fill(bb, r.x + 1, r.y + 1, lw, math.floor(r.h * 0.16), U.WHITE)
    U.border(bb, r.x + 1, r.y + 1, lw, math.floor(r.h * 0.16), 1, U.BLACK)
    U.text(bb, self.face_small, label, r.x + 1, r.y + 1, lw, math.floor(r.h * 0.16), "center")
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid = g
    for cy = 1, self.n do
        for cx = 1, self.n do
            local idx = (cy - 1) * self.n + cx
            local r = U.cell(g, cx, cy)
            self:drawTile(bb, r, self.order[idx], self.selected == idx)
        end
    end
    local thick = math.max(2, U.scale(2))
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick, U.BLACK)
end

return M
