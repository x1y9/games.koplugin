local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "flappy",
    title = _("像素鸟"),
    help_text = _([[
    点击让小鸟拍翅，穿过水管之间的缝隙。

• 点击棋盘、空格键或“拍翅”按钮上升
• 松手后小鸟会自然下落
• 碰到水管或地面游戏结束
• 每穿过一根水管得一分

菜单 → 设置可切换速度。]]),
    options = {
        { id = "speed", label = _("速度"), values = { _("慢"), _("中"), _("快") }, default = 2 },
    },
}

local W, H, GROUND = 100, 80, 70
local BX, BR = 26, 4
local PIPE_W, GAP = 13, 26
local GRAVITY, FLAP_VELOCITY, MAX_FALL_SPEED = 0.22, -2.2, 2.6

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.speed = ({ 0.55, 0.75, 0.95 })[self:opt("speed")] or 0.75
    self.bird_y = 38
    self.vy = 0
    self.pipes = {}
    self.score = 0
    self.best = self:getBest("best") or 0
    self.running = false
    self.over = false
    self.message = nil
    self.geom = nil
    self:stopTimer()
end

function M:interval()
    return 0.07
end

function M:startGame()
    if self.over or self.running then return end
    self.running = true
    self.message = nil
    self:startTimer(self:interval())
end

function M:flap()
    if self.over then self:newGame() end
    if not self.running then self:startGame() end
    self.vy = FLAP_VELOCITY
end

function M:onSelect()
    self:flap()
end

function M:onDirection(dir)
    if dir == "up" then self:flap() end
end

function M:onContentTap(x, y)
    self:flap()
end

function M:step()
    if not self.running or self.over then return end
    self.vy = math.min(self.vy + GRAVITY, MAX_FALL_SPEED)
    self.bird_y = self.bird_y + self.vy
    if self.bird_y + BR >= GROUND then
        self.bird_y = GROUND - BR
        self:gameOver()
        return
    end
    local last = self.pipes[#self.pipes]
    if not last or last.x < W - 42 then
        self.pipes[#self.pipes + 1] = {
            x = W, cy = U.randInt(18, GROUND - 18), scored = false,
        }
    end
    for i = #self.pipes, 1, -1 do
        local p = self.pipes[i]
        p.x = p.x - self.speed
        if not p.scored and p.x + PIPE_W < BX - BR then
            p.scored = true
            self.score = self.score + 1
            if self.score > self.best then
                self.best = self.score
                self:setBest(self.score, "best")
            end
        end
        if BX + BR > p.x and BX - BR < p.x + PIPE_W then
            if self.bird_y - BR < p.cy - GAP / 2 or self.bird_y + BR > p.cy + GAP / 2 then
                self:gameOver()
                return
            end
        end
        if p.x + PIPE_W < -2 then table.remove(self.pipes, i) end
    end
end

function M:gameOver()
    self.over = true
    self.running = false
    self:stopTimer()
    if self.score > self.best then
        self.best = self.score
        self:setBest(self.score, "best")
    end
    self.message = _("撞到障碍物了！点击重新开始")
    self:refresh("full")
end

function M:onControl(id)
    if id == "flap" then self:flap()
    elseif id == "restart" then self:newGame() end
end

function M:getControls()
    return {
        { { label = self.over and _("重新开始") or _("拍翅"), id = "flap" },
          { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    local state = self.over and _("游戏结束") or (self.running and _("飞行中") or _("点击开始"))
    return string.format(_("得分 %d · 最佳 %d · %s"), self.score, self.best, state)
end

function M:drawContent(bb, area)
    local scale = math.min(area.w / W, area.h / H)
    local w, h = W * scale, H * scale
    local gx = area.x + (area.w - w) / 2
    local gy = area.y + (area.h - h) / 2
    self.geom = { x = gx, y = gy, w = w, h = h, scale = scale }
    local thin = math.max(1, U.scale(1))
    for _, p in ipairs(self.pipes or {}) do
        local px = gx + p.x * scale
        local top_end = (p.cy - GAP / 2) * scale
        local bot_start = (p.cy + GAP / 2) * scale
        U.fill(bb, px, gy, PIPE_W * scale, top_end, U.BLACK)
        U.fill(bb, px, gy + bot_start, PIPE_W * scale, GROUND * scale - bot_start, U.BLACK)
        U.fill(bb, px - 2 * scale, gy + top_end - 3 * scale,
            (PIPE_W + 4) * scale, 3 * scale, U.BLACK)
        U.fill(bb, px - 2 * scale, gy + bot_start,
            (PIPE_W + 4) * scale, 3 * scale, U.BLACK)
    end
    U.hline(bb, gx, gy + GROUND * scale, w, math.max(2, thin), U.BLACK)
    local bx = gx + BX * scale
    local by = gy + self.bird_y * scale
    U.disc(bb, bx, by, BR * scale, U.BLACK)
    U.disc(bb, bx - BR * scale * 0.35, by - BR * scale * 0.35,
        math.max(1, BR * scale * 0.25), U.WHITE)
    U.line(bb, bx + BR * scale * 0.6, by, bx + (BR + 3) * scale, by, thin, U.BLACK)
    U.text(bb, self.face_huge, self.score, gx + w / 2 - U.scale(30), gy + U.scale(8),
        U.scale(60), U.scale(30), "center", true)
    if not self.running and not self.over then
        U.text(bb, self.face_text, _("点击开始"), gx, gy + h * 0.45, w, U.scale(32), "center")
    end
    U.border(bb, gx - thin, gy - thin, w + thin * 2, h + thin * 2, thin, U.BLACK)
end

return M
