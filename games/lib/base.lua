--[[--
Common game window: title bar, status line, optional button pad and a
content area that each game paints itself.

Everything is deliberately monochrome and event driven (no continuous
animation unless a game explicitly starts a timer) so that e-ink screens
stay readable and the battery keeps its charge.
]]

local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local _ = require("gettext")

local U = require("games/lib/util")

local Screen = Device.screen

local Base = InputContainer:extend{
    name = "game",
    title = "",
    help_text = "",
    best_lower = false,
    full_every = 30,
}

local DIRECTION_KEYS = { up = true, down = true, left = true, right = true }

function Base:init()
    self.dimen = Geom:new{
        x = 0, y = 0,
        w = Screen:getWidth(),
        h = Screen:getHeight(),
    }
    self.pad = math.max(2, U.scale(5))
    self.gap = math.max(2, U.scale(4))
    self.btn_h = math.max(20, U.scale(33))
    self.title_h = math.max(20, U.scale(30))
    self.status_h = math.max(14, U.scale(20))

    self.face_title = Font:getFace("cfont", 21)
    self.face_text = Font:getFace("cfont", 17)
    self.face_small = Font:getFace("cfont", 14)
    self.face_big = Font:getFace("cfont", 26)
    self.face_huge = Font:getFace("cfont", 32)

    self.refresh_count = 0
    self._shown = false
    self._closed = false
    self._delayed = {}
    self.paused = false
    self.timer_on = false
    self.message = nil

    self.timer_cb = function() self:_onTimer() end

    self:loadOptions()
    self:_setupInput()
    self:updateLayout()
    if self.onInit then self:onInit() end
    self:newGame()
end

--------------------------------------------------------------------------
-- options
--------------------------------------------------------------------------

function Base:loadOptions()
    self.option_defs = self.options or {}
    self.opts = {}
    for _, def in ipairs(self.option_defs) do
        local v = tonumber(G_reader_settings:readSetting(self:_optionKey(def.id)))
        if not v or v < 1 or v > #def.values then
            v = def.default or 1
        end
        self.opts[def.id] = v
    end
end

function Base:_optionKey(id)
    return "games_" .. self.name .. "_opt_" .. id
end

function Base:opt(id)
    return self.opts[id] or 1
end

--- Currently selected value (string) of a named option.
function Base:optValue(id)
    for _, def in ipairs(self.option_defs) do
        if def.id == id then
            return def.values[self:opt(id)] or def.values[1]
        end
    end
end

function Base:_optionLabel(def)
    return def.label .. "：" .. (def.values[self:opt(def.id)] or "?")
end

function Base:cycleOption(id)
    for _, def in ipairs(self.option_defs) do
        if def.id == id then
            local v = (self:opt(id) % #def.values) + 1
            self.opts[id] = v
            G_reader_settings:saveSetting(self:_optionKey(id), v)
            if self.onOptionChanged then self:onOptionChanged(id) end
            self:updateLayout()
            self:refresh("ui")
            return
        end
    end
end

--------------------------------------------------------------------------
-- input
--------------------------------------------------------------------------

function Base:_setupInput()
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }

    local function bind(keys, action)
        return { keys, event = "GameKey", args = action }
    end
    self.key_events = {
        GKUp = bind({ { "Up" } }, "up"),
        GKDown = bind({ { "Down" } }, "down"),
        GKLeft = bind({ { "Left" } }, "left"),
        GKRight = bind({ { "Right" } }, "right"),
        GKSelect = bind({
            { "Press" }, { "Return" }, { " " }, { "Space" },
            { "A" }, { "X" },
        }, "select"),
        GKSecondary = bind({ { "B" }, { "Y" } }, "secondary"),
        GKBack = bind({ { "Back" }, { "Backspace" } }, "back"),
        GKMenu = bind({ { "Menu" }, { "Sym" } }, "menu"),
        GKPgFwd = bind({ { "LPgFwd" }, { "RPgFwd" } }, "select"),
        GKPgBack = bind({ { "LPgBack" }, { "RPgBack" } }, "secondary"),
    }
    for i = 0, 9 do
        self.key_events["GKDigit" .. i] = bind({ { tostring(i) } }, "digit" .. i)
    end
end

function Base:onGameKey(action)
    if action == "menu" then
        self:showMenu()
        return true
    elseif action == "back" then
        self:closeGame()
        return true
    elseif DIRECTION_KEYS[action] then
        if self.onDirection then self:onDirection(action) end
    elseif action == "select" then
        if self.onSelect then self:onSelect() end
    elseif action == "secondary" then
        if self.onSecondary then self:onSecondary() end
    elseif action:match("^digit%d$") then
        local n = tonumber(action:sub(6))
        if self.onDigit then self:onDigit(n) end
    end
    self:refresh()
    return true
end

function Base:onTap(arg, ges)
    local x, y = ges.pos.x, ges.pos.y
    if U.inRect(x, y, self.menu_btn) then
        self:showMenu()
        return true
    end
    for _, row in ipairs(self.ctrl_rows or {}) do
        for _, btn in ipairs(row) do
            if btn.rect and U.inRect(x, y, btn.rect) then
                if self.onControl then self:onControl(btn.id) end
                self:refresh()
                return true
            end
        end
    end
    if U.inRect(x, y, self.content) then
        if self.onContentTap then
            self:onContentTap(x, y)
            self:refresh()
        end
        return true
    end
    return true
end

function Base:onHold(arg, ges)
    local x, y = ges.pos.x, ges.pos.y
    if U.inRect(x, y, self.content) and self.onContentHold then
        self:onContentHold(x, y)
        self:refresh()
        return true
    end
    return false
end

function Base:onSwipe(arg, ges)
    local dir = ges.direction
    local map = {
        north = "up", south = "down", east = "right", west = "left",
        up = "up", down = "down", left = "left", right = "right",
    }
    dir = map[dir]
    local start = ges.pos
    if dir and start and U.inRect(start.x, start.y, self.content) then
        if self.onContentSwipe then
            self:onContentSwipe(dir)
            self:refresh()
            return true
        end
    end
    -- A swipe anywhere can also drive directional games (nice on Kindles).
    if dir and self.onDirection then
        self:onDirection(dir)
        self:refresh()
        return true
    end
    return false
end

--------------------------------------------------------------------------
-- layout
--------------------------------------------------------------------------

function Base:updateLayout()
    local w, h = self.dimen.w, self.dimen.h
    self.header_h = self.title_h + self.status_h
    self.menu_w = math.max(U.scale(48), U.textWidth(self.face_small, _("菜单")) + self.pad * 3)
    self.menu_btn = U.rect(w - self.pad - self.menu_w, self.pad, self.menu_w, self.title_h - self.pad)

    self.ctrl_rows = (self.getControls and self:getControls()) or {}
    local ctrl_h = 0
    if #self.ctrl_rows > 0 then
        ctrl_h = #self.ctrl_rows * (self.btn_h + self.gap) + self.gap
    end
    self.ctrl_area = U.rect(0, h - ctrl_h, w, ctrl_h)
    local content_h = h - self.header_h - ctrl_h - self.gap
    if content_h < U.scale(60) then
        content_h = math.max(U.scale(60), h - self.header_h - self.gap)
        self.ctrl_area.y = self.header_h + content_h
        self.ctrl_area.h = math.max(0, h - self.ctrl_area.y)
    end
    self.content = U.rect(self.pad, self.header_h, w - self.pad * 2, content_h)

    self:_layoutControls()
end

function Base:_layoutControls()
    local y = self.ctrl_area.y + self.gap
    for _, row in ipairs(self.ctrl_rows) do
        local weight_total = 0
        for _, b in ipairs(row) do
            weight_total = weight_total + (b.weight or 1)
        end
        local avail = self.dimen.w - self.pad * 2 - self.gap * (#row - 1)
        local x = self.pad
        for _, b in ipairs(row) do
            local bw = math.floor(avail * (b.weight or 1) / weight_total)
            b.rect = U.rect(x, y, bw, self.btn_h)
            x = x + bw + self.gap
        end
        y = y + self.btn_h + self.gap
    end
end

--- Games call this when the set/labels of their buttons changed.
function Base:refreshControls()
    self:updateLayout()
    self:refresh()
end

--------------------------------------------------------------------------
-- painting
--------------------------------------------------------------------------

function Base:paintTo(bb, x, y)
    x, y = x or 0, y or 0
    U.fill(bb, x, y, self.dimen.w, self.dimen.h, U.WHITE)

    -- title
    U.text(bb, self.face_title, U.fit(self.face_title, self.title,
        self.dimen.w - self.menu_w - self.pad * 3),
        x + self.pad, y, self.dimen.w - self.menu_w - self.pad * 3,
        self.title_h, "left", true)
    U.button(bb, {
        x = x + self.menu_btn.x, y = y + self.menu_btn.y,
        w = self.menu_btn.w, h = self.menu_btn.h,
    }, self.face_small, _("菜单"), { bordersize = math.max(2, U.scale(1)) })

    -- status line
    local status = self:getStatus() or ""
    U.text(bb, self.face_text, U.fit(self.face_text, status,
        self.dimen.w - self.pad * 2),
        x + self.pad, y + self.title_h,
        self.dimen.w - self.pad * 2, self.status_h, "left")
    U.hline(bb, x, y + self.header_h - 1, self.dimen.w,
        math.max(2, U.scale(1)), U.BLACK)

    -- game area
    local saved = self.content
    self.content = U.rect(x + saved.x, y + saved.y, saved.w, saved.h)
    if self.drawContent then
        self:drawContent(bb, self.content)
    end
    self.content = saved

    -- buttons
    self:_paintControls(bb, x, y)
end

function Base:_paintControls(bb, ox, oy)
    for _, row in ipairs(self.ctrl_rows) do
        for _, btn in ipairs(row) do
            local r = btn.rect
            if r then
                local active = btn.active
                if type(active) == "function" then active = active() end
                U.button(bb, U.rect(ox + r.x, oy + r.y, r.w, r.h),
                    self.face_text, btn.label, {
                        filled = active and true or false,
                        disabled = btn.disabled,
                        small_face = self.face_small,
                        bold = active and true or false,
                    })
            end
        end
    end
end

--------------------------------------------------------------------------
-- refresh / timers / deferred callbacks
--------------------------------------------------------------------------

function Base:onShow()
    self._shown = true
    UIManager:setDirty(self, "full")
end

function Base:refresh(mode)
    if not self._shown or self._closed then return end
    self.refresh_count = self.refresh_count + 1
    if not mode then
        -- A periodic full refresh clears e-ink ghosting, but it flashes and
        -- blocks the screen for a moment.  Arcade games call refresh() many
        -- times per second, so doing it on a refresh counter would flash every
        -- few seconds and make them unplayable.  Only refresh fully while no
        -- animation timer is running; the explicit "full" at game over/pause
        -- still cleans up the ghosting afterwards.
        local every = self.full_every or 30
        local due = every > 0 and self.refresh_count % every == 0
        mode = (due and not self.timer_on) and "full" or "ui"
    end
    UIManager:setDirty(self, mode)
end

function Base:startTimer(interval)
    self:stopTimer()
    self.timer_interval = interval
    self.timer_on = true
    UIManager:scheduleIn(interval, self.timer_cb)
end

function Base:stopTimer()
    self.timer_on = false
    if self.timer_cb then UIManager:unschedule(self.timer_cb) end
end

function Base:_onTimer()
    if self._closed or not self.timer_on then return end
    if self.paused then return end
    if self.step then self:step() end
    self:refresh()
    if self.timer_on and not self.paused then
        UIManager:scheduleIn(self.timer_interval, self.timer_cb)
    end
end

--- Run fn after `seconds`, cancelled automatically when the game closes.
function Base:after(seconds, fn)
    local token = { fn = fn }
    token.cb = function()
        for i, t in ipairs(self._delayed) do
            if t == token then
                table.remove(self._delayed, i)
                break
            end
        end
        if not self._closed then fn() end
    end
    self._delayed[#self._delayed + 1] = token
    UIManager:scheduleIn(seconds, token.cb)
    return token
end

function Base:cancelAfter(token)
    if not token then return end
    UIManager:unschedule(token.cb)
    for i, t in ipairs(self._delayed) do
        if t == token then
            table.remove(self._delayed, i)
            break
        end
    end
end

function Base:onSuspend()
    if self.timer_on then
        self._timer_was_on = true
        self:stopTimer()
    end
end

function Base:onResume()
    if self._timer_was_on then
        self._timer_was_on = false
        self:startTimer(self.timer_interval)
    end
end

function Base:onCloseWidget()
    self._closed = true
    self:stopTimer()
    for _, token in ipairs(self._delayed) do
        UIManager:unschedule(token.cb)
    end
    self._delayed = {}
end

--------------------------------------------------------------------------
-- dialogs / records
--------------------------------------------------------------------------

function Base:closeDialog()
    if self.dialog then
        if not UIManager.isWidgetShown or UIManager:isWidgetShown(self.dialog) then
            pcall(function() UIManager:close(self.dialog) end)
        end
        self.dialog = nil
    end
    if self.info then
        if not UIManager.isWidgetShown or UIManager:isWidgetShown(self.info) then
            pcall(function() UIManager:close(self.info) end)
        end
        self.info = nil
    end
end

function Base:info(text)
    self:closeDialog()
    self.info = InfoMessage:new{ text = text }
    UIManager:show(self.info)
end

function Base:getMenuButtons()
    return {}
end

function Base:showSettings()
    self:closeDialog()
    local buttons = {}
    for _, def in ipairs(self.option_defs) do
        local btn_id = "games_opt_" .. def.id
        buttons[#buttons + 1] = {{
            id = btn_id,
            text = self:_optionLabel(def),
            callback = function()
                self:cycleOption(def.id)
                -- Update the tapped button in place. Without this, the new
                -- value would only show after closing and reopening settings.
                local btn = self.dialog and self.dialog.getButtonById
                    and self.dialog:getButtonById(btn_id)
                if btn and btn.setText then
                    btn:setText(self:_optionLabel(def), btn.width)
                    UIManager:setDirty(self.dialog, "ui")
                else -- old KOReader without button ids: rebuild the dialog
                    self:closeDialog()
                    self:showSettings()
                end
            end,
        }}
    end
    buttons[#buttons + 1] = {{
        text = _("完成"),
        callback = function() self:closeDialog() end,
    }}
    self.dialog = ButtonDialog:new{
        title = _("设置（点击切换）"),
        buttons = buttons,
    }
    UIManager:show(self.dialog)
end

function Base:showMenu()
    self:closeDialog()
    local buttons = {}
    for _, b in ipairs(self:getMenuButtons() or {}) do
        buttons[#buttons + 1] = {{
            text = b.text,
            callback = function()
                self:closeDialog()
                b.callback()
                self:refresh()
            end,
        }}
    end
    if #self.option_defs > 0 then
        buttons[#buttons + 1] = {{
            text = _("设置"),
            callback = function() self:showSettings() end,
        }}
    end
    buttons[#buttons + 1] = {{
        text = _("重新开始"),
        callback = function()
            self:closeDialog()
            self:newGame()
            self:refresh("full")
        end,
    }}
    buttons[#buttons + 1] = {{
        text = _("玩法说明"),
        callback = function()
            self:closeDialog()
            self:info(self.help_text)
        end,
    }}
    buttons[#buttons + 1] = {{
        text = _("全屏刷新"),
        callback = function()
            self:closeDialog()
            UIManager:setDirty(self, "full")
        end,
    }}
    buttons[#buttons + 1] = {{
        text = _("退出游戏"),
        callback = function()
            self:closeDialog()
            UIManager:close(self)
        end,
    }}
    self.dialog = ButtonDialog:new{
        title = self.title,
        buttons = buttons,
    }
    UIManager:show(self.dialog)
end

function Base:closeGame()
    UIManager:close(self)
end

function Base:onClose()
    UIManager:close(self)
    return true
end

--------------------------------------------------------------------------
-- records
--------------------------------------------------------------------------

function Base:_bestKey(key)
    return "games_" .. self.name .. "_" .. (key or "best")
end

function Base:getBest(key)
    return tonumber(G_reader_settings:readSetting(self:_bestKey(key)))
end

--- Store a new record if it beats the previous one. Returns true on a record.
function Base:setBest(value, key)
    if type(value) ~= "number" then return false end
    local old = self:getBest(key)
    local better
    if old == nil then
        better = true
    elseif self.best_lower then
        better = value < old
    else
        better = value > old
    end
    if better then
        G_reader_settings:saveSetting(self:_bestKey(key), value)
        return true
    end
    return false
end

function Base:formatRecord(key, fmt)
    local v = self:getBest(key)
    if v == nil then return _("暂无") end
    if fmt == "time" then return U.formatTime(v) end
    return tostring(v)
end

--------------------------------------------------------------------------
-- hooks with safe defaults
--------------------------------------------------------------------------

function Base:getStatus()
    return ""
end

function Base:newGame()
    self:stopTimer()
    self.paused = false
    self.finished = false
    self.message = nil
    self:resetGame()
    self:refresh("full")
end

function Base:resetGame()
end

return Base
