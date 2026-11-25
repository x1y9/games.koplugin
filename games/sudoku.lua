local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "sudoku",
    title = _("数独"),
    help_text = _([[
在每行、每列、每个 3×3 宫内填入 1–9，且不能重复。

• 先点一个空格，再点下方的数字
• “擦除”清空当前格，“提示”自动填一格
• 重复的数字会用粗框标出
• 菜单 → 设置可切换难度

题目保证有唯一解。]]),
    options = {
        { id = "level", label = _("难度"), values = { _("简单"), _("普通"), _("困难") }, default = 2 },
    },
}

local REMOVE = { 38, 45, 52 }

local function boxOf(r, c)
    return math.floor((r - 1) / 3) * 3 + math.floor((c - 1) / 3) + 1
end

--- Count solutions of a 81 cell grid (0 = empty), stopping at `limit`.
local function countSolutions(grid, limit)
    local g = {}
    for i = 1, 81 do g[i] = grid[i] end
    local rows, cols, boxes = {}, {}, {}
    for i = 1, 9 do
        rows[i] = {}
        cols[i] = {}
        boxes[i] = {}
    end
    for i = 1, 81 do
        local v = g[i]
        if v ~= 0 then
            local r = math.floor((i - 1) / 9) + 1
            local c = (i - 1) % 9 + 1
            rows[r][v] = true
            cols[c][v] = true
            boxes[boxOf(r, c)][v] = true
        end
    end
    local solutions = 0

    local function rec()
        if solutions >= limit then return end
        local best_i, best_r, best_c, best_b, best_opts
        local best_count = 10
        for i = 1, 81 do
            if g[i] == 0 then
                local r = math.floor((i - 1) / 9) + 1
                local c = (i - 1) % 9 + 1
                local b = boxOf(r, c)
                local opts = {}
                for v = 1, 9 do
                    if not rows[r][v] and not cols[c][v] and not boxes[b][v] then
                        opts[#opts + 1] = v
                    end
                end
                if #opts == 0 then return end
                if #opts < best_count then
                    best_count = #opts
                    best_i, best_r, best_c, best_b, best_opts = i, r, c, b, opts
                    if best_count == 1 then break end
                end
            end
        end
        if not best_i then
            solutions = solutions + 1
            return
        end
        for _, v in ipairs(best_opts) do
            g[best_i] = v
            rows[best_r][v] = true
            cols[best_c][v] = true
            boxes[best_b][v] = true
            rec()
            g[best_i] = 0
            rows[best_r][v] = nil
            cols[best_c][v] = nil
            boxes[best_b][v] = nil
            if solutions >= limit then return end
        end
    end
    rec()
    return solutions
end

function M:onOptionChanged()
    self:newGame()
end

function M:generate()
    -- Fast valid full grid: base pattern with shuffled bands/stacks and digits.
    local function shuffled(t)
        t = { 1, 2, 3 }
        U.shuffle(t)
        return t
    end
    local bands = shuffled()
    local stacks = shuffled()
    local row_order, col_order = {}, {}
    for _, b in ipairs(bands) do
        local inner = { 1, 2, 3 }
        U.shuffle(inner)
        for _, i in ipairs(inner) do
            row_order[#row_order + 1] = (b - 1) * 3 + i
        end
    end
    for _, s in ipairs(stacks) do
        local inner = { 1, 2, 3 }
        U.shuffle(inner)
        for _, i in ipairs(inner) do
            col_order[#col_order + 1] = (s - 1) * 3 + i
        end
    end
    local digits = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }
    U.shuffle(digits)
    local solution = {}
    for r = 1, 9 do
        for c = 1, 9 do
            local rr = row_order[r] - 1
            local cc = col_order[c] - 1
            local p = (rr * 3 + math.floor(rr / 3) + cc) % 9 + 1
            solution[(r - 1) * 9 + c] = digits[p]
        end
    end
    return solution
end

function M:resetGame()
    local solution = self:generate()
    local puzzle = {}
    for i = 1, 81 do puzzle[i] = solution[i] end
    local remove = 0
    local target = REMOVE[self:opt("level")] or 45
    local order = {}
    for i = 1, 81 do order[i] = i end
    U.shuffle(order)
    for _, idx in ipairs(order) do
        if remove >= target then break end
        local old = puzzle[idx]
        puzzle[idx] = 0
        if countSolutions(puzzle, 2) == 1 then
            remove = remove + 1
        else
            puzzle[idx] = old
        end
    end
    self.solution = solution
    self.given = {}
    self.board = {}
    for i = 1, 81 do
        self.board[i] = puzzle[i]
        self.given[i] = puzzle[i] ~= 0
    end
    self.selected = nil
    self.history = {}
    self.hints = 0
    self.finished = false
    self.message = nil
end

function M:onContentTap(x, y)
    local g = self.grid_rect
    if not g then return end
    local cx, cy = U.cellAt(g, x, y)
    if not cx then return end
    self.selected = (cy - 1) * 9 + cx
    self.message = nil
end

function M:place(v)
    if self.finished or not self.selected then
        self.message = _("请先点一个空格")
        return
    end
    local idx = self.selected
    if self.given[idx] then
        self.message = _("题目给出的数字不能修改")
        return
    end
    local old = self.board[idx]
    if old == v then return end
    self.history[#self.history + 1] = { idx = idx, old = old }
    self.board[idx] = v
    self.message = nil
    if v ~= 0 and v ~= self.solution[idx] then
        self.message = _("这个数字不对")
    end
    self:checkWin()
end

function M:checkWin()
    for i = 1, 81 do
        if self.board[i] ~= self.solution[i] then return end
    end
    self.finished = true
    self.selected = nil
    self.message = _("全部正确！")
    self:refresh("full")
end

function M:onDigit(n)
    self:place(n)
end

function M:onControl(id)
    if id == "erase" then
        self:place(0)
    elseif id == "hint" then
        self:giveHint()
    elseif id == "undo" then
        local h = table.remove(self.history)
        if h then
            self.board[h.idx] = h.old
            self.selected = h.idx
            self.finished = false
            self.message = nil
        end
    elseif id == "restart" then
        self:newGame()
    elseif id:match("^n%d$") then
        self:place(tonumber(id:sub(2)))
    end
end

function M:giveHint()
    if self.finished then return end
    local idx = self.selected
    if not idx or self.given[idx] or self.board[idx] == self.solution[idx] then
        idx = nil
        for i = 1, 81 do
            if not self.given[i] and self.board[i] ~= self.solution[i] then
                idx = i
                break
            end
        end
    end
    if not idx then return end
    self.selected = idx
    self.board[idx] = self.solution[idx]
    self.hints = self.hints + 1
    self.message = _("已填入一个正确数字")
    self:checkWin()
end

function M:getControls()
    return {
        {
            { label = "1", id = "n1" }, { label = "2", id = "n2" },
            { label = "3", id = "n3" }, { label = "4", id = "n4" },
            { label = "5", id = "n5" },
        },
        {
            { label = "6", id = "n6" }, { label = "7", id = "n7" },
            { label = "8", id = "n8" }, { label = "9", id = "n9" },
            { label = _("擦除"), id = "erase" },
        },
        {
            { label = _("提示"), id = "hint" },
            { label = _("撤销"), id = "undo" },
            { label = _("重新开始"), id = "restart" },
        },
    }
end

function M:conflicts()
    local bad = {}
    local function markUnit(cells)
        local seen = {}
        for _, idx in ipairs(cells) do
            local v = self.board[idx]
            if v ~= 0 then
                if seen[v] then
                    bad[idx] = true
                    bad[seen[v]] = true
                else
                    seen[v] = idx
                end
            end
        end
    end
    for r = 1, 9 do
        local row, col = {}, {}
        for c = 1, 9 do
            row[#row + 1] = (r - 1) * 9 + c
            col[#col + 1] = (c - 1) * 9 + r
        end
        markUnit(row)
        markUnit(col)
    end
    for br = 0, 2 do
        for bc = 0, 2 do
            local cells = {}
            for dr = 1, 3 do
                for dc = 1, 3 do
                    cells[#cells + 1] = (br * 3 + dr - 1) * 9 + (bc * 3 + dc)
                end
            end
            markUnit(cells)
        end
    end
    return bad
end

function M:getStatus()
    if self.finished then return string.format(_("完成！提示 %d 次"), self.hints) end
    local filled = 0
    for i = 1, 81 do
        if self.board[i] ~= 0 then filled = filled + 1 end
    end
    local suffix = self.message and (" · " .. self.message) or ""
    return string.format(_("%s · 已填 %d/81 · 提示 %d%s"),
        self:optValue("level"), filled, self.hints, suffix)
end

function M:drawContent(bb, area)
    local g = U.grid(area, 9, 9)
    self.grid_rect = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(3, U.scale(2))
    U.border(bb, g.x, g.y, g.w, g.h, thick)
    for i = 1, 8 do
        local t = (i % 3 == 0) and thick or thin
        U.vline(bb, g.x + i * g.cw, g.y, g.h, t)
        U.hline(bb, g.x, g.y + i * g.ch, g.w, t)
    end
    local bad = self:conflicts()
    local face = g.cw >= U.scale(46) and self.face_big or self.face_text
    for y = 1, 9 do
        for x = 1, 9 do
            local idx = (y - 1) * 9 + x
            local r = U.cell(g, x, y)
            local v = self.board[idx]
            if self.selected == idx then
                U.fill(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK)
                if v ~= 0 then
                    U.text(bb, face, v, r.x, r.y, r.w, r.h, "center", true, U.WHITE)
                end
            elseif v ~= 0 then
                U.text(bb, face, v, r.x, r.y, r.w, r.h, "center", self.given[idx])
                if bad[idx] then
                    U.border(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4,
                        math.max(2, U.scale(1)))
                end
            end
        end
    end
end

return M
