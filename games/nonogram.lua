local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "nonogram",
    title = _("数织"),
    help_text = _([[
根据行、列边缘的数字提示涂黑格子，最后会显出一幅图案。

• 数字表示该行/列中连续黑格的长度，按顺序排列
• 点击格子循环切换：空白 → 涂黑 → 打叉
• 长按格子也可以直接打叉
• “检查”会告诉你还差多少格、涂错了多少格

菜单 → 设置可切换 5×5 / 10×10，以及固定图案或随机题目。]]),
    options = {
        { id = "size", label = _("棋盘"), values = { "5×5", "10×10" }, default = 2 },
        { id = "kind", label = _("题目"), values = { _("图案"), _("随机") }, default = 1 },
    },
}

local SIZES = { 5, 10 }

local PATTERNS = {
    [5] = {
        {
            ".##.#",
            "#####",
            "#####",
            ".###.",
            "..#..",
        },
        {
            "..#..",
            ".###.",
            "#####",
            ".###.",
            ".#.#.",
        },
    },
    [10] = {
        {
            "..##...##.",
            ".####.####",
            "##########",
            "##########",
            "##########",
            ".#########",
            "..########",
            "...######.",
            "....####..",
            ".....##...",
        },
        {
            "##......##",
            "##......##",
            "##########",
            "#.##..##.#",
            "##########",
            "##.####.##",
            "##########",
            ".##....##.",
            "..######..",
            "..........",
        },
        {
            "....##....",
            "...####...",
            ".########.",
            "##########",
            ".########.",
            "..######..",
            ".##.##.##.",
            "##..##..##",
            "....##....",
            "....##....",
        },
    },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local n = SIZES[self:opt("size")] or 10
    self.n = n
    self.board = {}
    self.target = {}
    for y = 1, n do
        self.board[y] = {}
        self.target[y] = {}
        for x = 1, n do
            self.board[y][x] = 0
            self.target[y][x] = 0
        end
    end
    if self:opt("kind") == 1 then
        local set = PATTERNS[n]
        local pat = set[U.randInt(#set)]
        for y = 1, n do
            local line = pat[y] or ""
            for x = 1, n do
                if line:sub(x, x) == "#" then self.target[y][x] = 1 end
            end
        end
    else
        local tries = 0
        repeat
            tries = tries + 1
            for y = 1, n do
                for x = 1, n do
                    self.target[y][x] = math.random() < 0.55 and 1 or 0
                end
            end
            local ok = true
            for y = 1, n do
                local any = false
                for x = 1, n do if self.target[y][x] == 1 then any = true end end
                if not any then ok = false end
            end
            for x = 1, n do
                local any = false
                for y = 1, n do if self.target[y][x] == 1 then any = true end end
                if not any then ok = false end
            end
        until ok or tries > 50
    end
    self.finished = false
    self.message = nil
    self.checked = nil
end

function M:runs(values)
    local out = {}
    local count = 0
    for i = 1, #values do
        if values[i] == 1 then
            count = count + 1
        elseif count > 0 then
            out[#out + 1] = count
            count = 0
        end
    end
    if count > 0 then out[#out + 1] = count end
    if #out == 0 then out[1] = 0 end
    return out
end

function M:rowClues(y)
    local vals = {}
    for x = 1, self.n do vals[x] = self.target[y][x] end
    return self:runs(vals)
end

function M:colClues(x)
    local vals = {}
    for y = 1, self.n do vals[y] = self.target[y][x] end
    return self:runs(vals)
end

function M:cycleCell(x, y)
    local v = self.board[y][x]
    if v == 0 then
        self.board[y][x] = 1
    elseif v == 1 then
        self.board[y][x] = 2
    else
        self.board[y][x] = 0
    end
    self.checked = nil
    self:checkWin()
end

function M:isSolved()
    for y = 1, self.n do
        for x = 1, self.n do
            if (self.board[y][x] == 1) ~= (self.target[y][x] == 1) then
                return false
            end
        end
    end
    return true
end

function M:checkWin()
    if self:isSolved() then
        self.finished = true
        self.message = _("图案完成！")
        self:refresh("full")
    end
end

function M:onContentTap(x, y)
    if self.finished then return end
    if not self.cell_box then return end
    local gx = math.floor((x - self.cell_box.x) / self.cell_box.cw) + 1
    local gy = math.floor((y - self.cell_box.y) / self.cell_box.ch) + 1
    if gx < 1 or gy < 1 or gx > self.n or gy > self.n then return end
    self:cycleCell(gx, gy)
end

function M:onContentHold(x, y)
    if self.finished or not self.cell_box then return end
    local gx = math.floor((x - self.cell_box.x) / self.cell_box.cw) + 1
    local gy = math.floor((y - self.cell_box.y) / self.cell_box.ch) + 1
    if gx < 1 or gy < 1 or gx > self.n or gy > self.n then return end
    self.board[gy][gx] = self.board[gy][gx] == 2 and 0 or 2
    self.checked = nil
end

function M:onControl(id)
    if id == "check" then
        local wrong, missing = 0, 0
        for y = 1, self.n do
            for x = 1, self.n do
                if self.board[y][x] == 1 and self.target[y][x] ~= 1 then
                    wrong = wrong + 1
                elseif self.board[y][x] ~= 1 and self.target[y][x] == 1 then
                    missing = missing + 1
                end
            end
        end
        if wrong == 0 and missing == 0 then
            self:checkWin()
        else
            self.message = string.format(_("还差 %d 格，多涂了 %d 格"), missing, wrong)
        end
    elseif id == "hint" then
        local candidates = {}
        for y = 1, self.n do
            for x = 1, self.n do
                if self.target[y][x] == 1 and self.board[y][x] ~= 1 then
                    candidates[#candidates + 1] = { x, y }
                end
            end
        end
        if #candidates > 0 then
            local c = candidates[U.randInt(#candidates)]
            self.board[c[2]][c[1]] = 1
            self.message = _("已提示一格")
            self:checkWin()
        end
    elseif id == "clear" then
        for y = 1, self.n do
            for x = 1, self.n do self.board[y][x] = 0 end
        end
        self.message = nil
        self.checked = nil
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("检查"), id = "check" }, { label = _("提示"), id = "hint" }, { label = _("清空"), id = "clear" } },
        { { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local filled = 0
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] == 1 then filled = filled + 1 end
        end
    end
    if self.finished then return string.format(_("完成！共涂黑 %d 格"), filled) end
    return string.format(_("%d×%d · 已涂 %d 格%s"), self.n, self.n, filled,
        self.message and (" · " .. self.message) or "")
end

function M:drawContent(bb, area)
    local n = self.n
    local line_h = math.max(10, U.scale(12))
    local face = self.face_small
    local digit_w = math.max(8, U.scale(9))
    local max_row_runs, max_col_runs = 1, 1
    for y = 1, n do
        local c = #self:rowClues(y)
        if c > max_row_runs then max_row_runs = c end
    end
    for x = 1, n do
        local c = #self:colClues(x)
        if c > max_col_runs then max_col_runs = c end
    end
    local left_w = max_row_runs * digit_w + U.scale(6)
    local top_h = max_col_runs * line_h + U.scale(4)
    local cell = math.floor(math.min((area.w - left_w - 4) / n, (area.h - top_h - 4) / n))
    if cell < 4 then cell = 4 end
    local gw, gh = cell * n, cell * n
    local gx = area.x + left_w + math.floor((area.w - left_w - gw) / 2)
    local gy = area.y + top_h + math.floor((area.h - top_h - gh) / 2)
    self.cell_box = { x = gx, y = gy, cw = cell, ch = cell }

    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(2))

    -- row clues
    for y = 1, n do
        local clues = self:rowClues(y)
        local total = #clues * digit_w
        local sx = gx - U.scale(6) - total
        local cy = gy + (y - 1) * cell
        for _, v in ipairs(clues) do
            U.text(bb, face, v, sx, cy, digit_w, cell, "center")
            sx = sx + digit_w
        end
    end
    -- column clues (stacked from the bottom)
    for x = 1, n do
        local clues = self:colClues(x)
        local cx = gx + (x - 1) * cell
        local bottom = gy - U.scale(3)
        for i = #clues, 1, -1 do
            U.text(bb, face, clues[i], cx, bottom - line_h, cell, line_h, "center")
            bottom = bottom - line_h
        end
    end

    -- grid
    U.fill(bb, gx, gy, gw, gh, U.WHITE)
    U.border(bb, gx - thick, gy - thick, gw + thick * 2, gh + thick * 2, thick)
    for i = 1, n - 1 do
        U.vline(bb, gx + i * cell, gy, gh, thin)
        U.hline(bb, gx, gy + i * cell, gw, thin)
    end
    for y = 1, n do
        for x = 1, n do
            local r = U.rect(gx + (x - 1) * cell, gy + (y - 1) * cell, cell, cell)
            local v = self.board[y][x]
            if v == 1 then
                U.fill(bb, r.x + 1, r.y + 1, r.w - 1, r.h - 1, U.BLACK)
            elseif v == 2 then
                U.cross(bb, r, math.max(2, U.scale(1)), U.BLACK, math.max(3, cell / 4))
            end
        end
    end
    -- every fifth line a bit thicker
    if n >= 10 then
        for i = 5, n - 1, 5 do
            U.vline(bb, gx + i * cell, gy, gh, thin)
            U.hline(bb, gx, gy + i * cell, gw, thin)
        end
    end
end

return M
