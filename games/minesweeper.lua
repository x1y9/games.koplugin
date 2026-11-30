local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "minesweeper",
    title = _("扫雷"),
    best_lower = true,
    help_text = _([[
    点开所有没有地雷的格子，不要踩雷。

• 点击未翻开的格子将其翻开
• 长按格子插旗标记；也可以在下方开启“标记模式”后点击插旗
• 数字表示周围 8 格中的地雷数量
• 翻开全部安全格即获胜

第一次点击永远安全。菜单 → 设置可切换难度。]]),
    options = {
        { id = "level", label = _("难度"), values = { _("初级 9×9·10雷"), _("中级 12×12·22雷"), _("高级 16×16·45雷") }, default = 1 },
    },
}

local LEVELS = {
    { n = 9, mines = 10 },
    { n = 12, mines = 22 },
    { n = 16, mines = 45 },
}

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local cfg = LEVELS[self:opt("level")] or LEVELS[1]
    self.n = cfg.n
    self.mine_count = cfg.mines
    self.board = {}
    self.open = {}
    self.flag = {}
    for y = 1, self.n do
        self.board[y] = {}
        self.open[y] = {}
        self.flag[y] = {}
        for x = 1, self.n do
            self.board[y][x] = 0
            self.open[y][x] = false
            self.flag[y][x] = false
        end
    end
    self.started = false
    self.over = false
    self.won = false
    self.revealed = 0
    self.flags = 0
    self.start_time = nil
    self.elapsed = 0
    self.flag_mode = false
    self.grid = U.grid(self.content, self.n, self.n)
end

function M:neighbors(x, y)
    local out = {}
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local nx, ny = x + dx, y + dy
                if nx >= 1 and ny >= 1 and nx <= self.n and ny <= self.n then
                    out[#out + 1] = { nx, ny }
                end
            end
        end
    end
    return out
end

function M:placeMines(sx, sy)
    local forbidden = { [sy * 100 + sx] = true }
    for _, c in ipairs(self:neighbors(sx, sy)) do
        forbidden[c[2] * 100 + c[1]] = true
    end
    local cells = {}
    for y = 1, self.n do
        for x = 1, self.n do
            if not forbidden[y * 100 + x] then cells[#cells + 1] = { x, y } end
        end
    end
    U.shuffle(cells)
    for i = 1, math.min(self.mine_count, #cells) do
        local c = cells[i]
        self.board[c[2]][c[1]] = -1
    end
    for y = 1, self.n do
        for x = 1, self.n do
            if self.board[y][x] ~= -1 then
                self.board[y][x] = self:countAt(x, y)
            end
        end
    end
    self.started = true
    self.start_time = os.time()
end

function M:countAt(x, y)
    local n = 0
    for _, c in ipairs(self:neighbors(x, y)) do
        if self.board[c[2]][c[1]] == -1 then n = n + 1 end
    end
    return n
end

function M:reveal(x, y)
    if self.open[y][x] or self.flag[y][x] then return end
    local queue = { { x, y } }
    local qi = 1
    while qi <= #queue do
        local c = queue[qi]
        qi = qi + 1
        local cx, cy = c[1], c[2]
        if not self.open[cy][cx] and not self.flag[cy][cx]
                and self.board[cy][cx] ~= -1 then
            self.open[cy][cx] = true
            self.revealed = self.revealed + 1
            if self.board[cy][cx] == 0 then
                for _, nb in ipairs(self:neighbors(cx, cy)) do
                    if not self.open[nb[2]][nb[1]] and not self.flag[nb[2]][nb[1]] then
                        queue[#queue + 1] = nb
                    end
                end
            end
        end
    end
end

function M:lose()
    self.over = true
    self.elapsed = self.start_time and (os.time() - self.start_time) or 0
    self:stopTimer()
    self:refresh("full")
end

function M:checkWin()
    if self.revealed >= self.n * self.n - self.mine_count then
        self.won = true
        self.over = true
        self.elapsed = self.start_time and (os.time() - self.start_time) or 0
        for y = 1, self.n do
            for x = 1, self.n do
                if self.board[y][x] == -1 then self.flag[y][x] = true end
            end
        end
        self.flags = self.mine_count
        local key = "best" .. self:opt("level")
        self.new_record = self:setBest(self.elapsed, key)
        self:stopTimer()
        self:refresh("full")
    end
end

function M:toggleFlag(x, y)
    if self.open[y][x] then return end
    if self.flag[y][x] then
        self.flag[y][x] = false
        self.flags = self.flags - 1
    elseif self.flags < self.mine_count then
        self.flag[y][x] = true
        self.flags = self.flags + 1
    end
end

function M:onContentTap(x, y)
    if self.over or self.finished then return end
    if not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    if self.flag_mode then
        self:toggleFlag(cx, cy)
        return
    end
    if self.flag[cy][cx] or self.open[cy][cx] then return end
    if not self.started then self:placeMines(cx, cy) end
    if self.board[cy][cx] == -1 then
        self.open[cy][cx] = true
        self:lose()
        return
    end
    self:reveal(cx, cy)
    self:checkWin()
end

function M:onContentHold(x, y)
    if self.over or self.finished or not self.grid then return end
    local cx, cy = U.cellAt(self.grid, x, y)
    if not cx then return end
    self:toggleFlag(cx, cy)
end

function M:onControl(id)
    if id == "flag" then
        self.flag_mode = not self.flag_mode
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        {
            { label = self.flag_mode and _("标记：开") or _("标记：关"), id = "flag", active = self.flag_mode },
            { label = _("重新开始"), id = "restart" },
        },
    }
end

function M:getStatus()
    if self.won then
        local best = self:getBest("best" .. self:opt("level"))
        return string.format(_("胜利！用时 %s · 最佳 %s"),
            U.formatTime(self.elapsed), best and U.formatTime(best) or _("暂无"))
    end
    if self.over then return _("踩到雷了，点击“重新开始”再试一次") end
    if self.started then
        self.elapsed = os.time() - self.start_time
    end
    return string.format(_("雷 %d · 旗 %d · 已开 %d · %s"),
        self.mine_count, self.flags, self.revealed, U.formatTime(self.elapsed))
end

function M:drawContent(bb, area)
    local g = U.grid(area, self.n, self.n)
    self.grid = g
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, U.scale(1))
    U.fill(bb, g.x, g.y, g.w, g.h, U.WHITE)
    local face = self.n <= 12 and self.face_text or self.face_small
    local mine_face = self.n <= 12 and self.face_big or self.face_text
    for y = 1, self.n do
        for x = 1, self.n do
            local r = U.cell(g, x, y)
            if self.open[y][x] then
                if self.board[y][x] == -1 then
                    U.text(bb, mine_face, "💣", r.x, r.y, r.w, r.h, "center", true)
                elseif self.board[y][x] > 0 then
                    U.text(bb, face, self.board[y][x], r.x, r.y, r.w, r.h, "center", true)
                end
            else
                local inset = math.max(1, thin)
                -- Grey dither distinguishes covered cells from opened, white 0s.
                U.dither(bb, r.x + inset, r.y + inset, r.w - inset * 2, r.h - inset * 2,
                    U.BLACK, 3)
                if self.flag[y][x] then
                    local cross_inset = math.max(3, r.w * 0.26)
                    U.cross(bb, r, thick + 2, U.WHITE, cross_inset)
                    U.cross(bb, r, thick, U.BLACK, cross_inset)
                end
            end
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
        end
    end
    U.border(bb, g.x - thick, g.y - thick, g.w + thick * 2, g.h + thick * 2, thick)
    if self.over and not self.won then
        -- show remaining mines so the loss is understandable
        for y = 1, self.n do
            for x = 1, self.n do
                if self.board[y][x] == -1 and not self.flag[y][x] and not self.open[y][x] then
                    local r = U.cell(g, x, y)
                    U.text(bb, mine_face, "💣", r.x, r.y, r.w, r.h, "center", true)
                end
            end
        end
    end
end

return M
