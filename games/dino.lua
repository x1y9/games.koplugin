local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "dino",
    title = _("小恐龙"),
    help_text = _([[
    跳过迎面而来的仙人掌，跑得越远越好。

• 点击棋盘、空格键或“跳跃”按钮起跳
• 首次操作开始奔跑
• 撞到仙人掌游戏结束
• 距离越远，分数越高

菜单 → 设置可切换速度。]]),
    options = {
        { id = "speed", label = _("速度"), values = { _("慢"), _("中"), _("快") }, default = 2 },
    },
}

local W, H, GROUND = 100, 70, 58
local DW, DH, DX = 9, 12, 14

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.dino_y = GROUND - DH
    self.vy = 0
    self.jumping = false
    self.obstacles = {}
    self.speed = ({ 0.7, 0.95, 1.25 })[self:opt("speed")] or 0.95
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

function M:jump()
    if self.over then self:newGame() end
    if not self.running then self:startGame() end
    if not self.jumping then
        self.vy = -4.4
        self.jumping = true
    end
end

function M:onSelect()
    self:jump()
end

function M:onDirection(dir)
    if dir == "up" then self:jump() end
end

function M:onContentTap(x, y)
    self:jump()
end

function M:step()
    if not self.running or self.over then return end
    self.vy = self.vy + 0.42
    self.dino_y = self.dino_y + self.vy
    if self.dino_y >= GROUND - DH then
        self.dino_y = GROUND - DH
        self.vy = 0
        self.jumping = false
    end
    local last = self.obstacles[#self.obstacles]
    if not last or last.x < W - 40 then
        self.obstacles[#self.obstacles + 1] = {
            x = W, w = U.randInt(3, 5), h = U.randInt(6, 11),
        }
    end
    for i = #self.obstacles, 1, -1 do
        local o = self.obstacles[i]
        o.x = o.x - self.speed
        if o.x + o.w < 0 then table.remove(self.obstacles, i) end
    end
    self.score = self.score + self.speed * 0.35
    self.speed = self.speed + 0.0008
    local x1, x2 = DX + 1, DX + DW - 1
    local y1, y2 = self.dino_y + 1, self.dino_y + DH - 1
    for _, o in ipairs(self.obstacles) do
        if x2 > o.x and x1 < o.x + o.w and y2 > GROUND - o.h and y1 < GROUND then
            self:gameOver()
            return
        end
    end
end

function M:gameOver()
    self.over = true
    self.running = false
    self:stopTimer()
    local s = math.floor(self.score)
    if s > self.best then
        self.best = s
        self:setBest(s, "best")
    end
    self.message = _("撞到仙人掌了！点击重新开始")
    self:refresh("full")
end

function M:onControl(id)
    if id == "jump" then self:jump()
    elseif id == "restart" then self:newGame() end
end

function M:getControls()
    return {
        { { label = self.over and _("重新开始") or _("跳跃"), id = "jump" },
          { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    local state = self.over and _("游戏结束") or (self.running and _("奔跑中") or _("点击开始"))
    return string.format(_("距离 %d · 最佳 %d · %s"), math.floor(self.score), self.best, state)
end

function M:drawContent(bb, area)
    local scale = math.min(area.w / W, area.h / H)
    local w, h = W * scale, H * scale
    local gx = area.x + (area.w - w) / 2
    local gy = area.y + (area.h - h) / 2
    self.geom = { x = gx, y = gy, w = w, h = h, scale = scale }
    local thin = math.max(1, U.scale(1))
    U.hline(bb, gx, gy + GROUND * scale, w, math.max(2, thin), U.BLACK)
    for _, o in ipairs(self.obstacles or {}) do
        local ox = gx + o.x * scale
        local oy = gy + (GROUND - o.h) * scale
        U.fill(bb, ox, oy, o.w * scale, o.h * scale, U.BLACK)
        U.fill(bb, ox - 2 * scale, oy + 2 * scale, 2 * scale, 2 * scale, U.BLACK)
        U.fill(bb, ox + o.w * scale, oy + 3 * scale, 2 * scale, 2 * scale, U.BLACK)
    end
    local dx = gx + DX * scale
    local dy = gy + self.dino_y * scale
    U.fill(bb, dx, dy + 3 * scale, DW * scale, (DH - 5) * scale, U.BLACK)
    U.fill(bb, dx + 4 * scale, dy, 5 * scale, 5 * scale, U.BLACK)
    U.fill(bb, dx + 8 * scale, dy + 1 * scale, 2 * scale, 2 * scale, U.WHITE)
    local leg_off = (math.floor(self.score / 2) % 2) * 2
    U.fill(bb, dx + 1 * scale, dy + (DH - 3) * scale, 2 * scale,
        (2 + leg_off) * scale, U.BLACK)
    U.fill(bb, dx + 6 * scale, dy + (DH - 3) * scale, 2 * scale,
        (4 - leg_off) * scale, U.BLACK)
    if not self.running and not self.over then
        U.text(bb, self.face_text, _("点击开始"), gx, gy + h * 0.4, w, U.scale(32), "center")
    end
    U.border(bb, gx - thin, gy - thin, w + thin * 2, h + thin * 2, thin, U.BLACK)
end

return M
