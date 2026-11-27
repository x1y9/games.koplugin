local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "bubble",
    title = _("泡泡龙"),
    help_text = _([[
    发射泡泡，把三个以上同色泡泡连在一起消除。

• 点击棋盘朝点击方向发射；也可以用左右键调整角度，确认键发射
• 泡泡碰到墙壁会反弹
• 三个或更多同色相连就会爆掉，失去支撑的泡泡也会掉落
• 泡泡压到底部就输了，全部消除则获胜

四种图案用实心、圆环、叉号和横纹区分。]]),
}

local COLS, ROWS = 12, 14
local FIELD_W, FIELD_H = 25, 29
local SHOOT_X, SHOOT_Y = 12.5, 26.5
local STEP_SQRT = 1.73205
local SHOT_INTERVAL, SHOT_SPEED = 0.05, 1.35
local KIND_NAME = { "", _("实心"), _("圆环"), _("叉号"), _("横纹") }

local function atan2(y, x)
    if math.atan2 then return math.atan2(y, x) end
    return math.atan(y, x)
end

function M:resetGame()
    self.board = {}
    for r = 1, ROWS do
        self.board[r] = {}
        for c = 1, COLS do self.board[r][c] = 0 end
    end
    for r = 1, 5 do
        for c = 1, COLS do
            self.board[r][c] = U.randInt(1, 4)
        end
    end
    self.current = U.randInt(1, 4)
    self.next = U.randInt(1, 4)
    self.angle = -math.pi / 2
    self.score = 0
    self.best = self:getBest("best") or 0
    self.over = false
    self.won = false
    self.message = nil
    self.geom = nil
    self.shot = nil
end

function M:neighbors(r, c)
    local out = {}
    local odd = r % 2 == 1
    local deltas
    if odd then
        deltas = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { -1, 1 }, { 1, 0 }, { 1, 1 } }
    else
        deltas = { { 0, -1 }, { 0, 1 }, { -1, -1 }, { -1, 0 }, { 1, -1 }, { 1, 0 } }
    end
    for _, d in ipairs(deltas) do
        local nr, nc = r + d[1], c + d[2]
        if nr >= 1 and nr <= ROWS and nc >= 1 and nc <= COLS then
            out[#out + 1] = { nr, nc }
        end
    end
    return out
end

function M:center(r, c)
    local g = self.geom
    local sx = g.scale
    local x = g.x + ((c - 1) * 2 + (r % 2 == 1 and 1 or 0) + 1) * sx
    local y = g.y + (r - 0.5) * STEP_SQRT * sx
    return x, y
end

function M:remaining()
    local n = 0
    for r = 1, ROWS do
        for c = 1, COLS do
            if self.board[r][c] ~= 0 then n = n + 1 end
        end
    end
    return n
end

function M:group(r, c, kind)
    local seen, queue = {}, { { r, c } }
    seen[r * 100 + c] = true
    local qi = 1
    while qi <= #queue do
        local cur = queue[qi]
        qi = qi + 1
        for _, nb in ipairs(self:neighbors(cur[1], cur[2])) do
            local key = nb[1] * 100 + nb[2]
            if not seen[key] and self.board[nb[1]][nb[2]] == kind then
                seen[key] = true
                queue[#queue + 1] = nb
            end
        end
    end
    return queue
end

function M:removeFloating()
    local seen, queue = {}, {}
    for c = 1, COLS do
        if self.board[1][c] ~= 0 then
            local key = 100 + c
            if not seen[key] then
                seen[key] = true
                queue[#queue + 1] = { 1, c }
            end
        end
    end
    local qi = 1
    while qi <= #queue do
        local cur = queue[qi]
        qi = qi + 1
        for _, nb in ipairs(self:neighbors(cur[1], cur[2])) do
            local key = nb[1] * 100 + nb[2]
            if not seen[key] and self.board[nb[1]][nb[2]] ~= 0 then
                seen[key] = true
                queue[#queue + 1] = nb
            end
        end
    end
    local dropped = 0
    for r = 1, ROWS do
        for c = 1, COLS do
            if self.board[r][c] ~= 0 and not seen[r * 100 + c] then
                self.board[r][c] = 0
                dropped = dropped + 1
            end
        end
    end
    if dropped > 0 then
        self.score = self.score + dropped * 15
        self.message = string.format(_("掉落 %d 个！"), dropped)
    end
end

function M:shoot()
    if self.over or self.won or not self.geom or self.shot then return end
    local vx, vy = math.cos(self.angle), math.sin(self.angle)
    if vy > -0.05 then vy = -0.05 end
    self.shot = { x = SHOOT_X, y = SHOOT_Y, vx = vx, vy = vy }
    self:startTimer(SHOT_INTERVAL)
end

function M:step()
    local shot = self.shot
    if not shot then
        self:stopTimer()
        return
    end
    -- Substeps keep the collision check accurate while the bubble visibly moves.
    for _ = 1, 3 do
        shot.x = shot.x + shot.vx * SHOT_SPEED / 3
        shot.y = shot.y + shot.vy * SHOT_SPEED / 3
        if shot.x < 1 then shot.x = 1 shot.vx = -shot.vx end
        if shot.x > FIELD_W - 1 then shot.x = FIELD_W - 1 shot.vx = -shot.vx end
        local hit = shot.y < 1
        if not hit then
            for r = 1, ROWS do
                for c = 1, COLS do
                    if self.board[r][c] ~= 0 then
                        local cx = (c - 1) * 2 + (r % 2 == 1 and 1 or 0) + 1
                        local cy = (r - 0.5) * STEP_SQRT
                        if (shot.x - cx) ^ 2 + (shot.y - cy) ^ 2 < 3.9 then
                            hit = true
                            break
                        end
                    end
                end
                if hit then break end
            end
        end
        if hit then
            if shot.y < 1 then shot.y = 1 end
            self.shot = nil
            self:stopTimer()
            self:placeShot(shot.x, shot.y)
            return
        end
    end
end

function M:placeShot(px, py)
    if py < 1 then py = 1 end
    local best, br, bc = 1e9, 1, 1
    for r = 1, ROWS do
        for c = 1, COLS do
            if self.board[r][c] == 0 then
                local cx = (c - 1) * 2 + (r % 2 == 1 and 1 or 0) + 1
                local cy = (r - 0.5) * STEP_SQRT
                local d = (px - cx) ^ 2 + (py - cy) ^ 2
                if d < best then best, br, bc = d, r, c end
            end
        end
    end
    self.board[br][bc] = self.current
    local group = self:group(br, bc, self.current)
    if #group >= 3 then
        for _, cell in ipairs(group) do
            self.board[cell[1]][cell[2]] = 0
        end
        self.score = self.score + #group * 10
        self.message = string.format(_("消除 %d 个！"), #group)
        self:removeFloating()
    else
        self.message = nil
    end
    self.current, self.next = self.next, U.randInt(1, 4)
    if self:remaining() == 0 then
        self.won = true
        self.over = true
        self.score = self.score + 100
        self.message = _("全清！")
        self:setBest(self.score, "best")
        self:refresh("full")
        return
    end
    for r = ROWS - 1, ROWS do
        for c = 1, COLS do
            if self.board[r][c] ~= 0 then
                self.over = true
                self.message = _("泡泡压到底部了")
                self:setBest(self.score, "best")
                self:refresh("full")
                return
            end
        end
    end
end

function M:onContentTap(x, y)
    if self.over then
        self:newGame()
        return
    end
    if not self.geom or self.shot then return end
    local fx = (x - self.geom.x) / self.geom.scale
    local fy = (y - self.geom.y) / self.geom.scale
    local dx, dy = fx - SHOOT_X, fy - SHOOT_Y
    if dy > -1 then dy = -1 end
    self.angle = math.max(-math.pi + 0.2, math.min(-0.2, atan2(dy, dx)))
    self:shoot()
end

function M:onDirection(dir)
    if self.over or self.shot then return end
    if dir == "left" then
        self.angle = math.max(-math.pi + 0.2, self.angle - 0.09)
    elseif dir == "right" then
        self.angle = math.min(-0.2, self.angle + 0.09)
    end
end

function M:onSelect()
    self:shoot()
end

function M:onControl(id)
    if id == "swap" and not self.over and not self.shot then
        self.current, self.next = self.next, self.current
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("换球"), id = "swap" }, { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local state = self.won and _("全清！") or (self.over and _("游戏结束") or _("进行中"))
    return string.format(_("分数 %d · 最佳 %d · 剩余 %d · 下一个 %s · %s"),
        self.score, self.best, self:remaining(), KIND_NAME[self.next] or "", state)
end

function M:drawBubble(bb, cx, cy, rad, kind)
    local thin = math.max(1, U.scale(1))
    local thick = math.max(2, math.floor(rad * 0.35))
    if kind == 1 then
        U.disc(bb, cx, cy, rad, U.BLACK)
    elseif kind == 2 then
        U.ring(bb, cx, cy, rad, thick, U.BLACK)
    elseif kind == 3 then
        U.ring(bb, cx, cy, rad, thin, U.BLACK)
        U.line(bb, cx - rad * 0.6, cy - rad * 0.6, cx + rad * 0.6, cy + rad * 0.6, thick)
        U.line(bb, cx + rad * 0.6, cy - rad * 0.6, cx - rad * 0.6, cy + rad * 0.6, thick)
    else
        U.ring(bb, cx, cy, rad, thin, U.BLACK)
        for i = -1, 1 do
            U.hline(bb, cx - rad * 0.6, cy + i * rad * 0.5 - 1,
                rad * 1.2, math.max(1, thick - 1), U.BLACK)
        end
    end
end

function M:drawContent(bb, area)
    local scale = math.min(area.w / FIELD_W, area.h / FIELD_H)
    local w, h = FIELD_W * scale, FIELD_H * scale
    local gx = area.x + (area.w - w) / 2
    local gy = area.y + (area.h - h) / 2
    self.geom = { x = gx, y = gy, w = w, h = h, scale = scale }
    local rad = math.max(3, math.floor(scale * 0.92))
    local thin = math.max(1, U.scale(1))
    for r = 1, ROWS do
        for c = 1, COLS do
            if self.board[r][c] ~= 0 then
                local cx, cy = self:center(r, c)
                self:drawBubble(bb, cx, cy, rad, self.board[r][c])
            end
        end
    end
    local vx, vy = math.cos(self.angle), math.sin(self.angle)
    if not self.shot then
        for t = 2, 8, 2 do
            local px = SHOOT_X + vx * t
            local py = SHOOT_Y + vy * t
            if px < 1 then px = 2 - px end
            if px > FIELD_W - 1 then px = 2 * (FIELD_W - 1) - px end
            if py < 1 then break end
            U.fill(bb, gx + px * scale - 1, gy + py * scale - 1, 2, 2, U.BLACK)
        end
    end
    local sx, sy = gx + SHOOT_X * scale, gy + SHOOT_Y * scale
    if self.shot then
        self:drawBubble(bb, gx + self.shot.x * scale, gy + self.shot.y * scale, rad, self.current)
    else
        self:drawBubble(bb, sx, sy, rad, self.current)
    end
    self:drawBubble(bb, sx + rad * 3, sy + rad, math.floor(rad * 0.7), self.next)
    U.hline(bb, gx, gy + (FIELD_H - 1) * scale, w, thin, U.BLACK)
    U.border(bb, gx - thin, gy - thin, w + thin * 2, h + thin * 2, thin, U.BLACK)
end

return M
