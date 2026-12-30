local Base = require("games/lib/base")
local U = require("games/lib/util")
local Cards = require("games/lib/cards")
local _ = require("gettext")

local M = Base:extend{
    name = "klondike",
    title = _("纸牌接龙"),
    best_lower = true,
    help_text = _([[
    经典的七列纸牌接龙。

• 点击牌堆翻牌；空堆时把弃牌堆翻回继续使用
• 点击一张牌选中，再点击目标牌堆移动
• 牌列按红黑交替、点数递减排列；空列只能放 K
• 四个基础牌堆按同花色 A 到 K 排列
• “自动收牌”会把能进基础堆的牌自动移走

菜单 → 设置可切换每次翻 1 张或 3 张。]]),
    options = {
        { id = "draw", label = _("翻牌"), values = { _("每次 1 张"), _("每次 3 张") }, default = 1 },
    },
}

local function copyPile(pile)
    local out = {}
    for i, c in ipairs(pile) do out[i] = { rank = c.rank, suit = c.suit, up = c.up } end
    return out
end

local function snapshot(self)
    local s = { stock = {}, waste = {}, found = {}, tableau = {}, moves = self.moves }
    for _, c in ipairs(self.stock) do s.stock[#s.stock + 1] = { rank = c.rank, suit = c.suit, up = c.up } end
    for _, c in ipairs(self.waste) do s.waste[#s.waste + 1] = { rank = c.rank, suit = c.suit, up = c.up } end
    for f = 1, 4 do s.found[f] = copyPile(self.found[f]) end
    for i = 1, 7 do s.tableau[i] = copyPile(self.tableau[i]) end
    return s
end

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local deck = Cards.newDeck()
    Cards.shuffle(deck)
    local k = 0
    self.tableau = {}
    for col = 1, 7 do
        self.tableau[col] = {}
        for j = 1, col do
            k = k + 1
            local c = deck[k]
            self.tableau[col][j] = { rank = c.rank, suit = c.suit, up = (j == col) }
        end
    end
    self.stock = {}
    while k < #deck do
        k = k + 1
        self.stock[#self.stock + 1] = { rank = deck[k].rank, suit = deck[k].suit, up = false }
    end
    self.waste = {}
    self.found = { {}, {}, {}, {} }
    self.selected = nil
    self.history = {}
    self.moves = 0
    self.wins = self:getBest("wins") or 0
    self.finished = false
    self.message = nil
    self.hits = nil
end

function M:pushHistory()
    self.history[#self.history + 1] = snapshot(self)
end

function M:drawFromStock()
    if #self.stock == 0 then
        if #self.waste == 0 then return end
        self:pushHistory()
        while #self.waste > 0 do
            local c = table.remove(self.waste)
            c.up = false
            self.stock[#self.stock + 1] = c
        end
        self.message = _("弃牌堆已翻回")
        self.moves = self.moves + 1
        return
    end
    self:pushHistory()
    local n = self:opt("draw") == 1 and 1 or 3
    for _ = 1, n do
        if #self.stock == 0 then break end
        local c = table.remove(self.stock)
        c.up = true
        self.waste[#self.waste + 1] = c
    end
    self.moves = self.moves + 1
end

function M:canOnTableau(card, pile)
    if #pile == 0 then return card.rank == 13 end
    local top = pile[#pile]
    if not top.up then return false end
    return top.rank == card.rank + 1 and Cards.isRed(top.suit) ~= Cards.isRed(card.suit)
end

function M:canOnFoundation(card, suit)
    if card.suit ~= suit then return false end
    local pile = self.found[suit]
    if #pile == 0 then return card.rank == 1 end
    return pile[#pile].rank + 1 == card.rank
end

function M:validSequence(pile, start)
    if not pile[start] or not pile[start].up then return false end
    for i = start, #pile - 1 do
        local a, b = pile[i], pile[i + 1]
        if not a.up or a.rank ~= b.rank + 1
            or Cards.isRed(a.suit) == Cards.isRed(b.suit) then
            return false
        end
    end
    return true
end

function M:selectCard(kind, pile, index)
    local pileRef
    if kind == "waste" then pileRef = self.waste
    elseif kind == "foundation" then pileRef = self.found[pile]
    else pileRef = self.tableau[pile] end
    if not pileRef or #pileRef == 0 then return false end
    index = index or #pileRef
    local card = pileRef[index]
    if not card or not card.up then return false end
    if kind == "tableau" and not self:validSequence(pileRef, index) then
        index = #pileRef
        card = pileRef[index]
        if not card or not card.up then return false end
    end
    if kind == "foundation" and index ~= #pileRef then return false end
    if kind == "waste" and index ~= #pileRef then return false end
    self.selected = { kind = kind, pile = pile, index = index }
    self.message = nil
    return true
end

function M:sourcePile()
    local s = self.selected
    if not s then return nil end
    if s.kind == "waste" then return self.waste end
    if s.kind == "foundation" then return self.found[s.pile] end
    return self.tableau[s.pile]
end

function M:moveTo(kind, dest)
    local s = self.selected
    if not s then return false end
    local src = self:sourcePile()
    if not src then return false end
    -- The selection can become stale when something else changes the piles
    -- (notably "自动收牌"). Never index a missing card here: doing so used to
    -- raise an error and take the whole reader down.
    local first = src[s.index]
    if not first or not first.up then
        self.selected = nil
        return false
    end
    local moving = {}
    for i = s.index, #src do moving[#moving + 1] = src[i] end
    if #moving == 0 then
        self.selected = nil
        return false
    end
    local ok = false
    if kind == "foundation" and #moving == 1 then
        ok = self:canOnFoundation(moving[1], dest)
        if ok then
            self:pushHistory()
            table.remove(src, s.index)
            self.found[dest][#self.found[dest] + 1] = moving[1]
            -- A card leaving a tableau column exposes the one below it.
            if s.kind == "tableau" and #src > 0 then
                src[#src].up = true
            end
        end
    elseif kind == "tableau" and (dest ~= s.pile or s.kind ~= "tableau") then
        local target = self.tableau[dest]
        ok = self:canOnTableau(moving[1], target)
        if ok then
            self:pushHistory()
            for _ = 1, #moving do table.remove(src, s.index) end
            for _, c in ipairs(moving) do
                target[#target + 1] = c
            end
            if s.kind == "tableau" and #src > 0 then
                src[#src].up = true
            end
        end
    end
    if ok then
        self.moves = self.moves + 1
        self.selected = nil
        self.message = nil
        self:checkWin()
        return true
    end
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
    end
end

function M:autoCollect()
    -- Auto-collect rearranges the piles behind the player's back, so any
    -- pending selection may point at a card that has just been moved away.
    self.selected = nil
    local moved = false
    while true do
        local found = false
        local candidates = {}
        if #self.waste > 0 then
            candidates[#candidates + 1] = { self.waste, #self.waste, "waste" }
        end
        for i = 1, 7 do
            local p = self.tableau[i]
            if #p > 0 and p[#p].up then candidates[#candidates + 1] = { p, #p, "tableau" } end
        end
        for _, item in ipairs(candidates) do
            local c = item[1][item[2]]
            if self:canOnFoundation(c, c.suit) then
                self:pushHistory()
                table.remove(item[1], item[2])
                if item[3] == "tableau" and #item[1] > 0 then
                    item[1][#item[1]].up = true
                end
                self.found[c.suit][#self.found[c.suit] + 1] = c
                self.moves = self.moves + 1
                moved, found = true, true
                break
            end
        end
        if not found then break end
    end
    self.message = moved and _("已自动收牌") or _("暂时没有可收的牌")
    if moved then self:checkWin() end
end

function M:onContentTap(x, y)
    if self.finished or not self.hits then return end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if U.inRect(x, y, h.rect) then
            if h.kind == "stock" then
                self.selected = nil
                self:drawFromStock()
                return
            end
            if self.selected and self:moveTo(h.kind, h.pile) then return end
            self:selectCard(h.kind, h.pile, h.index)
            return
        end
    end
    self.selected = nil
end

function M:onControl(id)
    if id == "undo" then
        local st = table.remove(self.history)
        if st then
            self.stock, self.waste, self.found, self.tableau = st.stock, st.waste, st.found, st.tableau
            self.moves = st.moves
            self.selected = nil
            self.finished = false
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
    local gap = math.max(3, U.scale(5))
    local cw = math.min(math.floor((area.w - gap * 8) / 7), U.scale(78))
    local ch = math.floor(cw * 1.42)
    local colx = {}
    for c = 0, 6 do colx[c] = area.x + c * (cw + gap) end
    local top_y = area.y
    self.hits = {}
    local opts = { face = self.face_text, small_face = self.face_small }

    local stock_rect = U.rect(colx[0], top_y, cw, ch)
    Cards.drawBack(bb, stock_rect, { empty = #self.stock == 0 })
    self.hits[#self.hits + 1] = { kind = "stock", rect = stock_rect }
    local waste_rect = U.rect(colx[1], top_y, cw, ch)
    if #self.waste > 0 then
        Cards.drawCard(bb, waste_rect, self.waste[#self.waste], {
            face = self.face_text, small_face = self.face_small,
            selected = self.selected and self.selected.kind == "waste",
        })
    else
        Cards.drawBack(bb, waste_rect, { empty = true })
    end
    self.hits[#self.hits + 1] = { kind = "waste", index = #self.waste, rect = waste_rect }
    for s = 1, 4 do
        local r = U.rect(colx[s + 2], top_y, cw, ch)
        local pile = self.found[s]
        if #pile > 0 then
            Cards.drawCard(bb, r, pile[#pile], {
                face = self.face_text, small_face = self.face_small,
                selected = self.selected and self.selected.kind == "foundation"
                    and self.selected.pile == s,
            })
        else
            Cards.drawBack(bb, r, { empty = true })
            Cards.drawSuit(bb, r.x + r.w / 2, r.y + r.h / 2,
                math.min(r.w, r.h) * 0.45, s)
        end
        self.hits[#self.hits + 1] = { kind = "foundation", pile = s, index = #pile, rect = r }
    end
    local down_off = math.max(4, math.floor(ch * 0.2))
    local up_off = math.max(6, math.floor(ch * 0.31))
    local max_len = 0
    for col = 1, 7 do max_len = math.max(max_len, #self.tableau[col]) end
    local avail = area.y + area.h - (top_y + ch + gap) - 4
    local needed = ch + (max_len - 1) * up_off
    if needed > avail and max_len > 1 then
        local off = math.max(3, math.floor((avail - ch) / (max_len - 1)))
        down_off = math.min(down_off, off)
        up_off = math.min(up_off, off)
    end
    for col = 1, 7 do
        local pile = self.tableau[col]
        local y = top_y + ch + gap
        for i, c in ipairs(pile) do
            local r = U.rect(colx[col - 1], y, cw, ch)
            if c.up then
                local selected = self.selected and self.selected.kind == "tableau"
                    and self.selected.pile == col and self.selected.index == i
                Cards.drawCard(bb, r, c, {
                    face = self.face_text, small_face = self.face_small, selected = selected,
                })
            else
                Cards.drawBack(bb, r)
            end
            self.hits[#self.hits + 1] = { kind = "tableau", pile = col, index = i, rect = r }
            y = y + (c.up and up_off or down_off)
        end
        if #pile == 0 then
            local r = U.rect(colx[col - 1], y, cw, ch)
            Cards.drawBack(bb, r, { empty = true })
            self.hits[#self.hits + 1] = { kind = "tableau", pile = col, index = 0, rect = r }
        end
    end
end

return M
