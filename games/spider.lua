local Base = require("games/lib/base")
local U = require("games/lib/util")
local Cards = require("games/lib/cards")
local _ = require("gettext")

local M = Base:extend{
    name = "spider",
    title = _("蜘蛛纸牌"),
    best_lower = true,
    help_text = _([[
    把牌按同花色 K 到 A 排好，凑齐 8 组即可获胜。

• 牌列按点数递减排列，不限花色；同花色连续的牌可以整组移动
• 空列可以放任意牌或牌组
• 点击“发牌”给每列再发一张牌，发牌前不能有空列
• 同花色 K 到 A 连成一列时会自动收走
• 发完牌仍无法移动则本局结束

菜单 → 设置可切换 1、2、4 种花色。]]),
    options = {
        { id = "suits", label = _("花色"), values = { _("1 种"), _("2 种"), _("4 种") }, default = 1 },
    },
}

local COLS = 10

local function newCard(rank, suit, up)
    return { rank = rank, suit = suit, up = up and true or false }
end

local function copyCard(c)
    return { rank = c.rank, suit = c.suit, up = c.up }
end

local function copyList(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = copyCard(c) end
    return out
end

function M:onOptionChanged()
    self:newGame()
end

function M:buildDeck()
    local suit_count = ({ 1, 2, 4 })[self:opt("suits")] or 1
    local copies_per_suit = 8 / suit_count
    local deck = {}
    for s = 1, suit_count do
        for _copy = 1, copies_per_suit do
            for rank = 1, 13 do
                deck[#deck + 1] = newCard(rank, s, false)
            end
        end
    end
    Cards.shuffle(deck)
    return deck
end

function M:resetGame()
    local deck = self:buildDeck()
    self.tableau = {}
    self.completed = 0
    self.selected = nil
    self.history = {}
    self.moves = 0
    self.wins = self:getBest("wins") or 0
    self.finished = false
    self.message = nil
    self.hits = nil
    local pos = 1
    for col = 1, COLS do
        self.tableau[col] = {}
        local count = col <= 4 and 6 or 5
        for j = 1, count do
            local c = deck[pos]
            pos = pos + 1
            c.up = (j == count)
            self.tableau[col][#self.tableau[col] + 1] = c
        end
    end
    self.stock = {}
    while pos <= #deck do
        self.stock[#self.stock + 1] = deck[pos]
        pos = pos + 1
    end
end

function M:snapshot()
    local s = { tableau = {}, stock = {}, completed = self.completed, moves = self.moves }
    for col = 1, COLS do s.tableau[col] = copyList(self.tableau[col]) end
    for i, c in ipairs(self.stock) do s.stock[i] = copyCard(c) end
    return s
end

function M:pushHistory()
    self.history[#self.history + 1] = self:snapshot()
end

function M:restore(s)
    self.tableau = s.tableau
    self.stock = s.stock
    self.completed = s.completed
    self.moves = s.moves
    self.selected = nil
    self.finished = false
end

function M:validRun(pile, start)
    if not pile[start] or not pile[start].up then return false end
    for i = start, #pile - 1 do
        local a, b = pile[i], pile[i + 1]
        if not b.up or a.rank ~= b.rank + 1 or a.suit ~= b.suit then
            return false
        end
    end
    return true
end

function M:canPlace(card, pile)
    if #pile == 0 then return true end
    return pile[#pile].rank == card.rank + 1
end

function M:selectedCards()
    local s = self.selected
    if not s then return {} end
    local pile = self.tableau[s.pile]
    local out = {}
    for i = s.index, #pile do out[#out + 1] = pile[i] end
    return out
end

function M:selectHit(h)
    local pile = self.tableau[h.pile]
    if not pile[h.index] or not pile[h.index].up then return false end
    local index = h.index
    if not self:validRun(pile, index) then index = #pile end
    if not pile[index].up then return false end
    self.selected = { pile = h.pile, index = index }
    self.message = nil
    return true
end

function M:moveTo(dest_col)
    local s = self.selected
    if not s or s.pile == dest_col then return false end
    local cards = self:selectedCards()
    if #cards == 0 then return false end
    local dest = self.tableau[dest_col]
    if not self:canPlace(cards[1], dest) then
        self.message = _("这里放不下")
        return false
    end
    self:pushHistory()
    local src = self.tableau[s.pile]
    for i = #src, s.index, -1 do table.remove(src, i) end
    for _, c in ipairs(cards) do dest[#dest + 1] = c end
    if #src > 0 then src[#src].up = true end
    self.selected = nil
    self.moves = self.moves + 1
    self.message = nil
    self:collectRuns()
    self:afterMove()
    return true
end

function M:collectRuns()
    local found = false
    for col = 1, COLS do
        local pile = self.tableau[col]
        while #pile >= 13 do
            local first = #pile - 12
            local ok = pile[first].rank == 13
            local suit = pile[first].suit
            for i = first, #pile do
                if not pile[i].up or pile[i].rank ~= 13 - (i - first) or pile[i].suit ~= suit then
                    ok = false
                    break
                end
            end
            if not ok then break end
            for i = 1, 13 do table.remove(pile) end
            self.completed = self.completed + 1
            self.message = _("收走一组！")
            if #pile > 0 then pile[#pile].up = true end
            found = true
        end
    end
    return found
end

function M:hasAnyMove()
    if #self.stock > 0 then return true end
    for from = 1, COLS do
        local pile = self.tableau[from]
        for start = 1, #pile do
            if self:validRun(pile, start) then
                for to = 1, COLS do
                    if to ~= from and self:canPlace(pile[start], self.tableau[to]) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function M:afterMove()
    if self.completed >= 8 then
        self.finished = true
        self.wins = self.wins + 1
        G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        self.new_record = self:setBest(self.moves, "best")
        self.message = _("恭喜通关！")
        self:refresh("full")
        return
    end
    if #self.stock == 0 and not self:hasAnyMove() then
        self.finished = true
        self.message = _("没有可以移动的牌了")
        self:refresh("full")
    end
end

function M:dealStock()
    if self.finished then return end
    if #self.stock == 0 then
        self.message = _("没有牌可发了")
        return
    end
    for col = 1, COLS do
        if #self.tableau[col] == 0 then
            self.message = _("有空列时不能发牌")
            return
        end
    end
    self:pushHistory()
    for col = 1, COLS do
        local c = table.remove(self.stock)
        c.up = true
        self.tableau[col][#self.tableau[col] + 1] = c
    end
    self.selected = nil
    self.moves = self.moves + 1
    self.message = string.format(_("还剩 %d 张牌"), #self.stock)
    self:collectRuns()
    self:afterMove()
end

function M:onContentTap(x, y)
    if self.finished or not self.hits then return end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if U.inRect(x, y, h.rect) then
            if h.kind == "stock" then
                self.selected = nil
                self:dealStock()
                return
            end
            if self.selected and self:moveTo(h.pile) then return end
            self:selectHit(h)
            return
        end
    end
    self.selected = nil
end

function M:onControl(id)
    if id == "deal" then
        self:dealStock()
    elseif id == "undo" then
        local s = table.remove(self.history)
        if s then
            self:restore(s)
            self.message = _("已撤销")
        end
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("发牌"), id = "deal" }, { label = _("撤销"), id = "undo" },
          { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local s = string.format(_("步数 %d · 完成 %d/8 · 剩余牌 %d · 最佳 %s"),
        self.moves, self.completed, #self.stock, self:formatRecord("best"))
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local gap = math.max(2, U.scale(3))
    local cw = math.floor((area.w - gap * (COLS - 1)) / COLS)
    if cw < 10 then cw = 10 end
    local ch = math.floor(cw * 1.42)
    local slot = cw + gap
    local table_y = area.y + ch + gap * 2
    local thin = math.max(1, U.scale(1))
    self.hits = {}

    local stock_rect = U.rect(area.x, area.y, cw, ch)
    if #self.stock > 0 then
        Cards.drawBack(bb, stock_rect)
    else
        U.fill(bb, stock_rect.x, stock_rect.y, stock_rect.w, stock_rect.h, U.WHITE)
        U.border(bb, stock_rect.x, stock_rect.y, stock_rect.w, stock_rect.h, thin, U.BLACK)
    end
    self.hits[#self.hits + 1] = { kind = "stock", rect = stock_rect }
    U.text(bb, self.face_small, string.format(_("剩余 %d"), #self.stock),
        area.x, area.y + ch + 1, cw * 2, U.scale(18), "left")
    U.text(bb, self.face_text, string.format(_("完成 %d / 8"), self.completed),
        area.x + slot, area.y, area.w - slot, ch, "left", true)

    local down = math.max(5, math.floor(ch * 0.3))
    local max_len = 0
    for col = 1, COLS do max_len = math.max(max_len, #self.tableau[col]) end
    local avail = area.y + area.h - table_y - 2
    if max_len > 1 and ch + (max_len - 1) * down > avail then
        down = math.max(3, math.floor((avail - ch) / (max_len - 1)))
    end
    for col = 1, COLS do
        local pile = self.tableau[col]
        local x = area.x + (col - 1) * slot
        if #pile == 0 then
            local r = U.rect(x, table_y, cw, ch)
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            U.text(bb, self.face_small, _("空"), r.x, r.y, r.w, r.h, "center")
            self.hits[#self.hits + 1] = { kind = "tableau", pile = col, rect = r }
        else
            local y = table_y
            for i, c in ipairs(pile) do
                local r = U.rect(x, y, cw, ch)
                if c.up then
                    local sel = self.selected and self.selected.pile == col
                        and i >= self.selected.index
                    Cards.drawCard(bb, r, c, {
                        face = self.face_text, small_face = self.face_small, selected = sel,
                    })
                else
                    Cards.drawBack(bb, r)
                end
                self.hits[#self.hits + 1] = {
                    kind = "tableau", pile = col, index = i, rect = r,
                }
                y = y + down
            end
        end
    end
end

return M
