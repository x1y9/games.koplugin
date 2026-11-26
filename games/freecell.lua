local Base = require("games/lib/base")
local U = require("games/lib/util")
local Cards = require("games/lib/cards")
local _ = require("gettext")

local M = Base:extend{
    name = "freecell",
    title = _("空当接龙"),
    best_lower = true,
    help_text = _([[
    利用左上角的四个空位，把 52 张牌整理到右上角的四个基础堆。

• 牌列按红黑交替、点数递减排列；空列可以放任意牌
• 空位只能放一张牌，可以随时取出
• 点击牌选中，再点击目标牌列、空位或基础堆
• 基础堆按同花色从 A 排到 K
• “自动收牌”会把能进基础堆的牌自动移走

步数越少越好。]]),
}

local function newCard(c)
    return { rank = c.rank, suit = c.suit }
end

local function copyList(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = newCard(c) end
    return out
end

function M:resetGame()
    local deck = Cards.newDeck()
    Cards.shuffle(deck)
    self.tableau = {}
    for col = 1, 8 do self.tableau[col] = {} end
    for i = 1, 52 do
        local col = ((i - 1) % 8) + 1
        self.tableau[col][#self.tableau[col] + 1] = newCard(deck[i])
    end
    self.cells = {}
    for i = 1, 4 do self.cells[i] = nil end
    self.found = { {}, {}, {}, {} }
    self.selected = nil
    self.history = {}
    self.moves = 0
    self.wins = self:getBest("wins") or 0
    self.finished = false
    self.message = nil
    self.hits = nil
end

function M:snapshot()
    local s = { tableau = {}, cells = {}, found = {}, moves = self.moves }
    for col = 1, 8 do s.tableau[col] = copyList(self.tableau[col]) end
    for i = 1, 4 do
        if self.cells[i] then s.cells[i] = newCard(self.cells[i]) end
    end
    for f = 1, 4 do s.found[f] = copyList(self.found[f]) end
    return s
end

function M:pushHistory()
    self.history[#self.history + 1] = self:snapshot()
end

function M:restore(s)
    self.tableau, self.cells, self.found = s.tableau, s.cells, s.found
    self.moves = s.moves
    self.selected = nil
    self.finished = false
end

function M:canOnFoundation(card, suit)
    if card.suit ~= suit then return false end
    local pile = self.found[suit]
    if #pile == 0 then return card.rank == 1 end
    return pile[#pile].rank + 1 == card.rank
end

function M:canOnTableau(card, pile)
    if #pile == 0 then return true end
    local top = pile[#pile]
    return top.rank == card.rank + 1 and Cards.isRed(top.suit) ~= Cards.isRed(card.suit)
end

function M:validSequence(pile, start)
    if not pile[start] then return false end
    for i = start, #pile - 1 do
        local a, b = pile[i], pile[i + 1]
        if a.rank ~= b.rank + 1 or Cards.isRed(a.suit) == Cards.isRed(b.suit) then
            return false
        end
    end
    return true
end

function M:sourcePile()
    local s = self.selected
    if not s then return nil end
    if s.kind == "cell" then return self.cells end
    if s.kind == "tableau" then return self.tableau[s.pile] end
    return nil
end

function M:selectedCards()
    local s = self.selected
    if not s then return {} end
    if s.kind == "cell" then
        local c = self.cells[s.index]
        return c and { c } or {}
    end
    local pile = self.tableau[s.pile]
    local out = {}
    for i = s.index, #pile do out[#out + 1] = pile[i] end
    return out
end

function M:selectHit(h)
    if h.kind == "cell" then
        if self.cells[h.index] then
            self.selected = { kind = "cell", index = h.index }
            self.message = nil
            return true
        end
        return false
    elseif h.kind == "tableau" then
        local pile = self.tableau[h.pile]
        if not h.index or not pile[h.index] then return false end
        local index = h.index
        if not self:validSequence(pile, index) then index = #pile end
        self.selected = { kind = "tableau", pile = h.pile, index = index }
        self.message = nil
        return true
    end
    return false
end

function M:capacity(dest_empty)
    local free = 0
    for i = 1, 4 do
        if not self.cells[i] then free = free + 1 end
    end
    local empty = 0
    for col = 1, 8 do
        if #self.tableau[col] == 0 then empty = empty + 1 end
    end
    if dest_empty and empty > 0 then empty = empty - 1 end
    return (free + 1) * (empty + 1)
end

function M:moveTo(kind, pile_or_index)
    local s = self.selected
    if not s then return false end
    local cards = self:selectedCards()
    if #cards == 0 then return false end
    local src = self:sourcePile()
    if not src then return false end
    local moved = false
    if kind == "cell" then
        if #cards == 1 and not self.cells[pile_or_index] then
            self:pushHistory()
            self.cells[pile_or_index] = table.remove(src)
            moved = true
        end
    elseif kind == "foundation" then
        if #cards == 1 and self:canOnFoundation(cards[1], pile_or_index) then
            self:pushHistory()
            if s.kind == "cell" then
                self.cells[s.index] = nil
            else
                table.remove(src)
            end
            self.found[pile_or_index][#self.found[pile_or_index] + 1] = cards[1]
            moved = true
        end
    elseif kind == "tableau" then
        if s.kind == "tableau" and s.pile == pile_or_index then return false end
        local dest = self.tableau[pile_or_index]
        if #cards <= self:capacity(#dest == 0) and self:canOnTableau(cards[1], dest) then
            self:pushHistory()
            if s.kind == "cell" then
                self.cells[s.index] = nil
            else
                for i = #src, s.index, -1 do table.remove(src, i) end
            end
            for _, c in ipairs(cards) do dest[#dest + 1] = c end
            moved = true
        end
    end
    if moved then
        self.moves = self.moves + 1
        self.selected = nil
        self.message = nil
        self:checkWin()
        return true
    end
    self.message = _("这里放不下")
    return false
end

function M:checkWin()
    local total = 0
    for i = 1, 4 do total = total + #self.found[i] end
    if total == 52 then
        self.finished = true
        self.wins = self.wins + 1
        G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        self.new_record = self:setBest(self.moves, "best")
        self.message = _("恭喜通关！")
        self:refresh("full")
        return true
    end
    return false
end

function M:autoCollect()
    local moved = false
    local again = true
    while again do
        again = false
        local candidates = {}
        for i = 1, 4 do
            if self.cells[i] then candidates[#candidates + 1] = { "cell", i } end
        end
        for col = 1, 8 do
            local pile = self.tableau[col]
            if #pile > 0 then candidates[#candidates + 1] = { "tableau", col } end
        end
        for _, item in ipairs(candidates) do
            local card
            if item[1] == "cell" then card = self.cells[item[2]]
            else card = self.tableau[item[2]][#self.tableau[item[2]]] end
            if card and self:canOnFoundation(card, card.suit) then
                self:pushHistory()
                if item[1] == "cell" then
                    self.cells[item[2]] = nil
                else
                    table.remove(self.tableau[item[2]])
                end
                self.found[card.suit][#self.found[card.suit] + 1] = card
                self.moves = self.moves + 1
                moved, again = true, true
                break
            end
        end
    end
    self.message = moved and _("已自动收牌") or _("暂时没有可收的牌")
    if moved then self:checkWin() end
end

function M:onContentTap(x, y)
    if self.finished or not self.hits then return end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if U.inRect(x, y, h.rect) then
            if self.selected and self:moveTo(h.kind, h.pile or h.index) then return end
            self:selectHit(h)
            return
        end
    end
    self.selected = nil
end

function M:onControl(id)
    if id == "undo" then
        local s = table.remove(self.history)
        if s then
            self:restore(s)
            self.message = _("已撤销")
        end
    elseif id == "auto" then
        self:autoCollect()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("撤销"), id = "undo" }, { label = _("自动收牌"), id = "auto" },
          { label = _("重新开始"), id = "restart" } },
    }
end

function M:getStatus()
    local total = 0
    for i = 1, 4 do total = total + #self.found[i] end
    local s = string.format(_("步数 %d · 基础堆 %d/52 · 最佳 %s · 胜局 %d"),
        self.moves, total, self:formatRecord("best"), self.wins)
    if self.message then s = s .. " · " .. self.message end
    return s
end

function M:drawContent(bb, area)
    local gap = math.max(3, U.scale(4))
    local cw = math.floor((area.w - gap * 7) / 8)
    if cw < 12 then cw = 12 end
    local ch = math.floor(cw * 1.42)
    local top_y = area.y
    local thin = math.max(1, U.scale(1))
    self.hits = {}
    local colx = {}
    for c = 0, 7 do colx[c] = area.x + c * (cw + gap) end
    local opts = { face = self.face_text, small_face = self.face_small }

    for i = 1, 4 do
        local r = U.rect(colx[i - 1], top_y, cw, ch)
        local card = self.cells[i]
        if card then
            local sel = self.selected and self.selected.kind == "cell"
                and self.selected.index == i
            Cards.drawCard(bb, r, card, {
                face = self.face_text, small_face = self.face_small, selected = sel,
            })
        else
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            U.text(bb, self.face_small, _("空"), r.x, r.y, r.w, r.h, "center")
        end
        self.hits[#self.hits + 1] = { kind = "cell", index = i, rect = r }
    end

    for s = 1, 4 do
        local r = U.rect(colx[s + 3], top_y, cw, ch)
        local pile = self.found[s]
        if #pile > 0 then
            Cards.drawCard(bb, r, pile[#pile], opts)
        else
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            Cards.drawSuit(bb, r.x + r.w / 2, r.y + r.h / 2,
                math.min(r.w, r.h) * 0.4, s)
        end
        self.hits[#self.hits + 1] = { kind = "foundation", pile = s, rect = r }
    end

    local table_y = top_y + ch + gap * 2
    local down = math.max(5, math.floor(ch * 0.3))
    local max_len = 0
    for col = 1, 8 do max_len = math.max(max_len, #self.tableau[col]) end
    local avail = area.y + area.h - table_y - 2
    if max_len > 1 and ch + (max_len - 1) * down > avail then
        down = math.max(3, math.floor((avail - ch) / (max_len - 1)))
    end
    for col = 1, 8 do
        local pile = self.tableau[col]
        local y = table_y
        if #pile == 0 then
            local r = U.rect(colx[col - 1], y, cw, ch)
            U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
            U.border(bb, r.x, r.y, r.w, r.h, thin, U.BLACK)
            U.text(bb, self.face_small, _("空列"), r.x, r.y, r.w, r.h, "center")
            self.hits[#self.hits + 1] = { kind = "tableau", pile = col, rect = r }
        else
            for i, c in ipairs(pile) do
                local r = U.rect(colx[col - 1], y, cw, ch)
                local sel = self.selected and self.selected.kind == "tableau"
                    and self.selected.pile == col and self.selected.index == i
                Cards.drawCard(bb, r, c, {
                    face = self.face_text, small_face = self.face_small, selected = sel,
                })
                self.hits[#self.hits + 1] = {
                    kind = "tableau", pile = col, index = i, rect = r,
                }
                y = y + down
            end
        end
    end
end

return M
