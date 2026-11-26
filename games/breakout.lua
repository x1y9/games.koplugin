local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "breakout",
    title = _("打砖块"),
    help_text = _([[
    移动挡板把小球弹回去，打掉所有砖块。

• 点击棋盘把挡板移到点击位置并发球
• 左右方向键/滑动也可以移动挡板
• 小球落到底部会损失一条命，共三条命
• 砖块全部打完即可过关

首次点击后开始，可随时暂停。]]),
}

local W, H = 100, 170
local PADDLE_Y, PADDLE_H, PADDLE_W = 160, 4, 24
local BALL_R = 2
local BRICK_TOP, BRICK_H, ROWS, COLS = 14, 7, 5, 10

function M:resetGame()
    self.bricks = {}
    for y = 1, ROWS do
        self.bricks[y] = {}
        for x = 1, COLS do self.bricks[y][x] = true end
    end
    self.remaining = ROWS * COLS
    self.paddle_x = W / 2
    self.ball = { x = W / 2, y = PADDLE_Y - BALL_R - 1, vx = 0.65, vy = -1.0 }
    self.score = 0
    self.lives = 3
    self.started = false
    self.waiting = true
    self.over = false
    self.cleared = false
    self.best = self:getBest("best") or 0
    self.message = nil
    self.geom = nil
    self:stopTimer()
end

function M:interval()
    return 0.09
end

function M:launch()
    if self.over or self.cleared or not self.waiting then return end
    self.waiting = false
    self.started = true
    self.paused = false
    self.message = nil
    self:startTimer(self:interval())
end

function M:togglePause()
    if self.over or self.waiting then return end
    self.paused = not self.paused
    if self.paused then self:stopTimer() else self:startTimer(self:interval()) end
    self:refreshControls()
end

function M:onDirection(dir)
    if dir == "left" then
        self.paddle_x = math.max(PADDLE_W / 2, self.paddle_x - 6)
    elseif dir == "right" then
        self.paddle_x = math.min(W - PADDLE_W / 2, self.paddle_x + 6)
    elseif dir == "up" then
        self:launch()
    end
    if self.waiting then
        self.ball.x = self.paddle_x
    end
end

function M:onSelect()
    self:launch()
end

function M:onContentTap(x, y)
    if self.over or self.cleared then
        self:newGame()
        return
    end
    if not self.geom then return end
    local g = self.geom
    local fx = (x - g.x) / g.scale
    self.paddle_x = U.clamp(fx, PADDLE_W / 2, W - PADDLE_W / 2)
    if self.waiting then
        self.ball.x = self.paddle_x
        self:launch()
    end
end

function M:step()
    if self.over or self.cleared or not self.started or self.paused then return end
    local b = self.ball
    for sub = 1, 4 do
        local nx, ny = b.x + b.vx / 4, b.y + b.vy / 4
        if nx < BALL_R then nx = BALL_R b.vx = math.abs(b.vx) end
        if nx > W - BALL_R then nx = W - BALL_R b.vx = -math.abs(b.vx) end
        if ny < BALL_R then ny = BALL_R b.vy = math.abs(b.vy) end
        if b.vy > 0 and b.y + BALL_R <= PADDLE_Y and ny + BALL_R >= PADDLE_Y
            and nx >= self.paddle_x - PADDLE_W / 2 - BALL_R
            and nx <= self.paddle_x + PADDLE_W / 2 + BALL_R then
            ny = PADDLE_Y - BALL_R
            b.vy = -math.abs(b.vy)
            b.vx = U.clamp((nx - self.paddle_x) / (PADDLE_W / 2) * 0.9, -1.0, 1.0)
            if math.abs(b.vx) < 0.25 then b.vx = b.vx >= 0 and 0.25 or -0.25 end
        end
        local col = math.floor(nx / (W / COLS)) + 1
        local row = math.floor((ny - BRICK_TOP) / BRICK_H) + 1
        if row >= 1 and row <= ROWS and col >= 1 and col <= COLS and self.bricks[row][col] then
            self.bricks[row][col] = false
            self.remaining = self.remaining - 1
            self.score = self.score + 10
            b.vy = -b.vy
            ny = b.y
            if self.remaining % 10 == 0 then
                b.vx = b.vx * 1.06
                b.vy = b.vy * 1.06
            end
            if self.remaining == 0 then
                self.cleared = true
                self.started = false
                self:stopTimer()
                self.message = _("过关！点击棋盘再来一局")
                if self.score > self.best then
                    self.best = self.score
                    self:setBest(self.score, "best")
                end
                self:refresh("full")
                return
            end
        end
        b.x, b.y = nx, ny
        if b.y > H + BALL_R then
            self.lives = self.lives - 1
            self.started = false
            self.waiting = true
            self:stopTimer()
            if self.lives <= 0 then
                self.over = true
                self.message = _("游戏结束")
                if self.score > self.best then
                    self.best = self.score
                    self:setBest(self.score, "best")
                end
                self:refresh("full")
            else
                self.ball = { x = self.paddle_x, y = PADDLE_Y - BALL_R - 1, vx = 0.65, vy = -1.0 }
                self.message = string.format(_("还剩 %d 条命，点击发球"), self.lives)
            end
            return
        end
    end
end

function M:onControl(id)
    if id == "pause" then self:togglePause()
    elseif id == "restart" then self:newGame() end
end

function M:getControls()
    return {
        { { label = self.paused and _("继续") or _("暂停"), id = "pause" },
          { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local state = self.over and _("游戏结束") or (self.cleared and _("过关！")
        or (self.waiting and _("点击发球") or (self.paused and _("已暂停") or _("进行中"))))
    return string.format(_("分数 %d · 最佳 %d · 生命 %d · 砖块 %d · %s"),
        self.score, self.best, self.lives, self.remaining, state)
end

function M:drawContent(bb, area)
    local scale = math.min(area.w / W, area.h / H)
    local w, h = W * scale, H * scale
    local gx = area.x + (area.w - w) / 2
    local gy = area.y + (area.h - h) / 2
    self.geom = { x = gx, y = gy, w = w, h = h, scale = scale }
    local thin = math.max(1, U.scale(1))
    local bw = (W / COLS) * scale
    for y = 1, ROWS do
        for x = 1, COLS do
            if self.bricks[y][x] then
                local r = U.rect(gx + (x - 1) * bw + 1, gy + (BRICK_TOP + (y - 1) * BRICK_H) * scale + 1,
                    bw - 2, BRICK_H * scale - 2)
                if y % 2 == 1 then
                    U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
                else
                    U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
                    U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
                end
            end
        end
    end
    U.hline(bb, gx, gy + H * scale - 1, w, math.max(2, thin), U.BLACK)
    local pr = U.rect(gx + (self.paddle_x - PADDLE_W / 2) * scale,
        gy + PADDLE_Y * scale, PADDLE_W * scale, PADDLE_H * scale)
    U.fill(bb, pr.x, pr.y, pr.w, pr.h, U.BLACK)
    local b = self.ball
    U.disc(bb, gx + b.x * scale, gy + b.y * scale, math.max(2, BALL_R * scale), U.BLACK)
    if self.waiting and not self.over then
        U.text(bb, self.face_text, _("点击发球"), gx, gy + h * 0.55, w, U.scale(32), "center")
    end
    U.border(bb, gx - thin, gy - thin, w + thin * 2, h + thin * 2, thin, U.BLACK)
end

return M
