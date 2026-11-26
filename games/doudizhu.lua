local Base = require("games/lib/base")
local U = require("games/lib/util")
local Cards = require("games/lib/cards")
local _ = require("gettext")

local M = Base:extend{
    name = "doudizhu",
    title = _("斗地主"),
    help_text = _([[
    你当地主，手牌 20 张；左右两家农民各 17 张。

• 点击手牌选中/取消，选好后点“出牌”
• 出牌要压过上家；压不过就点“不要”
• 两家都不要后，由最后出牌的人重新自由出牌
• 先出完手牌的一方获胜，地主与农民各自为战

支持单张、对子、三张、三带一、三带二、炸弹、王炸、
顺子（5 张以上连续单牌）、连对（3 对以上）、
飞机（2 组以上连续三张）。]]),
}

local COMBO_NAME = {
    single = _("单张"), pair = _("对子"), triple = _("三张"),
    triple_single = _("三带一"), triple_pair = _("三带二"),
    bomb = _("炸弹"), rocket = _("王炸"), straight = _("顺子"),
    pair_straight = _("连对"), triple_straight = _("飞机"),
}

--- Bigger is stronger: 3..10, J, Q, K, A, 2, small joker, big joker.
local function power(card)
    if card.rank == 14 then return 16 end
    if card.rank == 15 then return 17 end
    if card.rank == 1 then return 14 end
    if card.rank == 2 then return 15 end
    return card.rank
end

local function sortHand(hand)
    table.sort(hand, function(a, b)
        local pa, pb = power(a), power(b)
        if pa ~= pb then return pa > pb end
        return a.suit < b.suit
    end)
    return hand
end

local function copyCards(cards)
    local out = {}
    for i, c in ipairs(cards) do
        out[i] = { rank = c.rank, suit = c.suit }
    end
    return out
end

local function groupsOf(cards)
    local groups = {}
    for _, c in ipairs(cards) do
        local p = power(c)
        groups[p] = groups[p] or {}
        groups[p][#groups[p] + 1] = c
    end
    return groups
end

local function sortedPowers(groups, minimum)
    local out = {}
    for p, list in pairs(groups) do
        if #list >= (minimum or 1) then out[#out + 1] = p end
    end
    table.sort(out)
    return out
end

local function consecutive(powers)
    for i = 2, #powers do
        if powers[i] ~= powers[i - 1] + 1 then return false end
    end
    return true
end

--- Classify a set of cards. Returns nil for an illegal combination.
function M:classify(cards)
    local n = #cards
    if n == 0 then return nil end
    -- Keep our own copy: candidate generators reuse their scratch tables.
    local list = {}
    for i = 1, n do list[i] = cards[i] end
    cards = list
    local groups = groupsOf(cards)
    local distinct, sizes, powers = 0, {}, {}
    for p, list in pairs(groups) do
        distinct = distinct + 1
        sizes[#sizes + 1] = #list
        powers[#powers + 1] = p
    end
    table.sort(sizes)
    table.sort(powers)
    if n == 2 and groups[16] and groups[17] then
        return { type = "rocket", value = 17, size = 2, cards = cards }
    end
    if distinct == 1 then
        local p = powers[1]
        if n == 1 then return { type = "single", value = p, size = 1, cards = cards } end
        if n == 2 then return { type = "pair", value = p, size = 2, cards = cards } end
        if n == 3 then return { type = "triple", value = p, size = 3, cards = cards } end
        if n == 4 then return { type = "bomb", value = p, size = 4, cards = cards } end
        return nil
    end
    if distinct == 2 then
        if n == 4 and sizes[1] == 1 and sizes[2] == 3 then
            local triple
            for p, list in pairs(groups) do
                if #list == 3 then triple = p end
            end
            return { type = "triple_single", value = triple, size = 4, cards = cards }
        end
        if n == 5 and sizes[1] == 2 and sizes[2] == 3 then
            local triple
            for p, list in pairs(groups) do
                if #list == 3 then triple = p end
            end
            return { type = "triple_pair", value = triple, size = 5, cards = cards }
        end
        return nil
    end
    local all_one, all_two, all_three = true, true, true
    for _, count in ipairs(sizes) do
        if count ~= 1 then all_one = false end
        if count ~= 2 then all_two = false end
        if count ~= 3 then all_three = false end
    end
    if all_one and n >= 5 and powers[#powers] <= 14 and consecutive(powers) then
        return { type = "straight", value = powers[#powers], size = n, cards = cards }
    end
    if all_two and distinct >= 3 and powers[#powers] <= 14 and consecutive(powers) then
        return { type = "pair_straight", value = powers[#powers], size = n, cards = cards }
    end
    if all_three and distinct >= 2 and powers[#powers] <= 14 and consecutive(powers) then
        return { type = "triple_straight", value = powers[#powers], size = n, cards = cards }
    end
    return nil
end

function M:beats(candidate, previous)
    if not candidate then return false end
    if not previous then return true end
    if candidate.type == "rocket" then return true end
    if previous.type == "rocket" then return false end
    if candidate.type == "bomb" and previous.type ~= "bomb" then return true end
    if previous.type == "bomb" and candidate.type ~= "bomb" then return false end
    if candidate.type ~= previous.type or candidate.size ~= previous.size then return false end
    return candidate.value > previous.value
end

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    self.ai_token = (self.ai_token or 0) + 1
    self.busy = false
    local deck = Cards.newDeck(true)
    Cards.shuffle(deck)
    self.players = { { cards = {} }, { cards = {} }, { cards = {} } }
    local pos = 1
    for p = 1, 3 do
        for i = 1, 17 do
            self.players[p].cards[#self.players[p].cards + 1] = deck[pos]
            pos = pos + 1
        end
    end
    self.bottom = {}
    while pos <= #deck do
        self.bottom[#self.bottom + 1] = deck[pos]
        pos = pos + 1
    end
    for _, c in ipairs(self.bottom) do
        self.players[1].cards[#self.players[1].cards + 1] = c
    end
    for p = 1, 3 do sortHand(self.players[p].cards) end
    self.turn = 1
    self.last = nil
    self.pass_count = 0
    self.sel = {}
    self.finished = false
    self.winner = nil
    self.message = nil
    self.wins = self:getBest("wins") or 0
    self.hits = nil
    self.move_count = 0
end

function M:playerName(p)
    local role = p == 1 and _("地主") or _("农民")
    if p == 1 then return string.format(_("你（%s）"), role) end
    if p == 2 then return string.format(_("右家（%s）"), role) end
    return string.format(_("左家（%s）"), role)
end

function M:selectedCards()
    local out = {}
    for _, c in ipairs(self.players[1].cards) do
        if self.sel[c] then out[#out + 1] = c end
    end
    return out
end

function M:toggleCard(card)
    if self.finished or self.turn ~= 1 or self.busy then return end
    self.sel[card] = not self.sel[card] or nil
    self.message = nil
end

function M:removeCards(player, cards)
    local set = {}
    for _, c in ipairs(cards) do set[c] = true end
    local hand = self.players[player].cards
    for i = #hand, 1, -1 do
        if set[hand[i]] then table.remove(hand, i) end
    end
end

function M:playCards(player, cards)
    if self.finished or #cards == 0 then return false end
    local combo = self:classify(cards)
    if not combo then
        self.message = _("这些牌不能这样出")
        return false
    end
    local previous = self.last and self.last.combo or nil
    if not self:beats(combo, previous) then
        self.message = _("管不上上家的牌")
        return false
    end
    self:removeCards(player, cards)
    self.last = {
        player = player,
        cards = copyCards(cards),
        combo = combo,
    }
    self.pass_count = 0
    self.sel = {}
    self.move_count = self.move_count + 1
    self.message = string.format(_("%s出牌：%s"), self:playerName(player),
        COMBO_NAME[combo.type] or "")
    if #self.players[player].cards == 0 then
        self:endGame(player)
        return true
    end
    self:advanceTurn()
    return true
end

function M:playSelected()
    if self.finished or self.turn ~= 1 or self.busy then return end
    local cards = self:selectedCards()
    if #cards == 0 then
        self.message = _("先点击手牌选中要出的牌")
        return
    end
    self:playCards(1, cards)
end

function M:passTurn(player)
    if self.finished then return false end
    player = player or self.turn
    if not self.last then
        if player == 1 then self.message = _("你是先手，必须出牌") end
        return false
    end
    self.pass_count = self.pass_count + 1
    self.sel = {}
    self.message = string.format(_("%s不要"), self:playerName(player))
    self:advanceTurn()
    return true
end

function M:advanceTurn()
    if self.finished then return end
    self.turn = (self.turn % 3) + 1
    if self.pass_count >= 2 then
        self.last = nil
        self.pass_count = 0
        self.message = (self.message or "") .. _(" · 两家不要，重新出牌")
    end
    self:scheduleAI()
end

function M:endGame(player)
    self.finished = true
    self.winner = player
    self.busy = false
    self.sel = {}
    if player == 1 then
        self.wins = self.wins + 1
        G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
        self.message = _("你出完了所有牌，胜利！")
    else
        self.message = string.format(_("%s先出完，你输了"), self:playerName(player))
    end
    self:refresh("full")
end

function M:scheduleAI()
    if self.finished or self.turn == 1 then return end
    self.ai_token = (self.ai_token or 0) + 1
    local token = self.ai_token
    self.busy = true
    self:after(0.7, function() self:aiTurn(token) end)
end

--- Build every legal combination we know how to play from `hand`.
function M:candidates(hand)
    local groups = groupsOf(hand)
    local out = {}
    local function add(cards)
        local combo = self:classify(cards)
        if combo then out[#out + 1] = combo end
    end
    local powers = sortedPowers(groups, 1)
    for _, p in ipairs(powers) do
        local list = groups[p]
        add({ list[1] })
        if #list >= 2 then add({ list[1], list[2] }) end
        if #list >= 3 then add({ list[1], list[2], list[3] }) end
        if #list == 4 then add({ list[1], list[2], list[3], list[4] }) end
    end
    if groups[16] and groups[17] then add({ groups[16][1], groups[17][1] }) end
    for _, p in ipairs(powers) do
        local triple = groups[p]
        if #triple >= 3 then
            for _, q in ipairs(powers) do
                if q ~= p then
                    local wing = groups[q]
                    add({ triple[1], triple[2], triple[3], wing[1] })
                    if #wing >= 2 then
                        add({ triple[1], triple[2], triple[3], wing[1], wing[2] })
                    end
                    break
                end
            end
        end
    end
    local singles = sortedPowers(groups, 1)
    for i = 1, #singles do
        local cards = { groups[singles[i]][1] }
        for j = i + 1, #singles do
            if singles[j] ~= singles[j - 1] + 1 then break end
            cards[#cards + 1] = groups[singles[j]][1]
            if #cards >= 5 then add(cards) end
        end
    end
    local pairs_list = sortedPowers(groups, 2)
    for i = 1, #pairs_list do
        local cards = { groups[pairs_list[i]][1], groups[pairs_list[i]][2] }
        for j = i + 1, #pairs_list do
            if pairs_list[j] ~= pairs_list[j - 1] + 1 then break end
            cards[#cards + 1] = groups[pairs_list[j]][1]
            cards[#cards + 1] = groups[pairs_list[j]][2]
            if #cards >= 6 then add(cards) end
        end
    end
    local triples_list = sortedPowers(groups, 3)
    for i = 1, #triples_list do
        local cards = { groups[triples_list[i]][1], groups[triples_list[i]][2],
            groups[triples_list[i]][3] }
        for j = i + 1, #triples_list do
            if triples_list[j] ~= triples_list[j - 1] + 1 then break end
            cards[#cards + 1] = groups[triples_list[j]][1]
            cards[#cards + 1] = groups[triples_list[j]][2]
            cards[#cards + 1] = groups[triples_list[j]][3]
            if #cards >= 6 then add(cards) end
        end
    end
    return out
end

--- Pick a play. When following, chooses the smallest card that beats the last play.
function M:choosePlay(hand, previous)
    local options = self:candidates(hand)
    local normal, bombs, rocket = {}, {}, nil
    for _, combo in ipairs(options) do
        if self:beats(combo, previous) then
            if combo.type == "rocket" then
                rocket = combo
            elseif combo.type == "bomb" then
                bombs[#bombs + 1] = combo
            else
                normal[#normal + 1] = combo
            end
        end
    end
    local function smallest(list, prefer_long)
        local best
        for _, combo in ipairs(list) do
            if not best then
                best = combo
            elseif prefer_long then
                if combo.size > best.size
                    or (combo.size == best.size and combo.value < best.value) then
                    best = combo
                end
            elseif combo.value < best.value then
                best = combo
            end
        end
        return best
    end
    if previous then
        local best = smallest(normal, false) or smallest(bombs, false) or rocket
        return best
    end
    if #normal > 0 then
        for _, combo in ipairs(normal) do
            if combo.size == #hand then return combo end
        end
        return smallest(normal, true)
    end
    return smallest(bombs, true) or rocket
end

function M:aiTurn(token)
    if self._closed or self.finished then return end
    if token ~= self.ai_token then return end
    self.busy = false
    if self.turn == 1 then return end
    local player = self.turn
    local hand = self.players[player].cards
    local previous = self.last and self.last.combo or nil
    local combo = self:choosePlay(hand, previous)
    if combo then
        self:playCards(player, combo.cards)
    else
        self:passTurn(player)
    end
    self:refresh()
end

function M:hint()
    if self.finished or self.turn ~= 1 or self.busy then return end
    self.sel = {}
    local previous = self.last and self.last.combo or nil
    local combo = self:choosePlay(self.players[1].cards, previous)
    if not combo then
        if previous then
            self.message = _("没有能大过的牌，点“不要”")
        else
            self.message = _("没有可以出的牌")
        end
        return
    end
    for _, c in ipairs(combo.cards) do self.sel[c] = true end
    self.message = string.format(_("建议出：%s（%d 张）"),
        COMBO_NAME[combo.type] or "", #combo.cards)
end

function M:onSelect()
    if self.finished or self.turn ~= 1 or self.busy then return end
    if next(self.sel) then self:playSelected() else self:hint() end
end

function M:onSecondary()
    if self.finished or self.turn ~= 1 or self.busy then return end
    self:passTurn(1)
end

function M:onControl(id)
    if id == "play" then
        self:playSelected()
    elseif id == "pass" then
        if self.turn == 1 then self:passTurn(1) end
    elseif id == "hint" then
        self:hint()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        { { label = _("出牌"), id = "play" }, { label = _("不要"), id = "pass" },
          { label = _("提示"), id = "hint" }, { label = _("重开"), id = "restart" } },
    }
end

function M:getStatus()
    if self.finished then
        return string.format(_("%s · 胜局 %d"), self.message or _("本局结束"), self.wins)
    end
    local need
    if self.last then
        need = string.format(_("需要大过 %s（%s）"), self:playerName(self.last.player),
            COMBO_NAME[self.last.combo.type] or "")
    else
        need = _("自由出牌")
    end
    return string.format(_("你 %d 张 · 右家 %d 张 · 左家 %d 张 · %s%s"),
        #self.players[1].cards, #self.players[2].cards, #self.players[3].cards,
        need, self.message and (" · " .. self.message) or "")
end

function M:drawMiniHand(bb, x, y, w, h, count, label)
    local bw = math.min(math.floor(w * 0.22), h * 0.7)
    local bh = math.floor(bw * 1.42)
    if bh > h then bh = h; bw = math.floor(h / 1.42) end
    Cards.drawBack(bb, U.rect(x, y, bw, bh))
    U.text(bb, self.face_text, string.format(_("%s %d 张"), label, count),
        x + bw + U.scale(6), y, w - bw - U.scale(6), h, "left", true)
end

function M:drawContent(bb, area)
    local thin = math.max(1, U.scale(1))
    local top_h = U.scale(50)
    local side_w = math.floor(area.w * 0.27)
    self:drawMiniHand(bb, area.x, area.y, side_w, top_h,
        #self.players[3].cards, _("左家"))
    self:drawMiniHand(bb, area.x + area.w - side_w, area.y, side_w, top_h,
        #self.players[2].cards, _("右家"))

    local bottom_w = math.min(U.scale(34), math.floor(area.w * 0.06))
    local bottom_h = math.floor(bottom_w * 1.42)
    local bx = area.x + math.floor((area.w - bottom_w * 3 - U.scale(5) * 2) / 2)
    for i, c in ipairs(self.bottom or {}) do
        local r = U.rect(bx + (i - 1) * (bottom_w + U.scale(5)),
            area.y + math.floor((top_h - bottom_h) / 2), bottom_w, bottom_h)
        Cards.drawCard(bb, r, c, { face = self.face_small, small_face = self.face_small })
    end

    local play_y = area.y + top_h + U.scale(8)
    local play_h = math.min(U.scale(150), math.floor(area.h * 0.28))
    if self.last then
        local label = string.format(_("%s · %s"),
            self:playerName(self.last.player),
            COMBO_NAME[self.last.combo.type] or "")
        U.text(bb, self.face_small, label, area.x, play_y, area.w, U.scale(20), "center")
        local n = math.max(1, #self.last.cards)
        local gap = math.max(1, U.scale(3))
        local cw = math.min(U.scale(54), math.floor((area.w - gap * (n - 1)) / n))
        if cw < 10 then cw = 10 end
        local ch = math.floor(cw * 1.42)
        local total = cw + (n - 1) * (cw + gap)
        local x = area.x + math.floor((area.w - total) / 2)
        local y = play_y + U.scale(24)
        for _, c in ipairs(self.last.cards) do
            Cards.drawCard(bb, U.rect(x, y, cw, ch), c, {
                face = self.face_text, small_face = self.face_small,
            })
            x = x + cw + gap
        end
    else
        local text = self.turn == 1 and _("轮到你，先自由出牌") or _("等待电脑出牌")
        U.text(bb, self.face_text, text, area.x, play_y, area.w, play_h, "center", true)
    end

    local hand = self.players[1].cards
    local hand_ch = math.min(U.scale(78), math.floor(area.h * 0.22))
    local hand_cw = math.floor(hand_ch / 1.42)
    if hand_cw < 12 then hand_cw = 12; hand_ch = math.floor(hand_cw * 1.42) end
    local hand_y = area.y + area.h - hand_ch - U.scale(2)
    local lift = U.scale(8)
    local n = math.max(1, #hand)
    local avail = area.w - U.scale(4)
    local step = hand_cw + U.scale(2)
    if hand_cw + (n - 1) * step > avail then
        step = math.floor((avail - hand_cw) / math.max(1, n - 1))
    end
    step = math.max(math.floor(hand_cw * 0.36), step)
    local total = hand_cw + (n - 1) * step
    local hx = area.x + math.floor((area.w - total) / 2)
    self.hits = {}
    for i, c in ipairs(hand) do
        local y = hand_y - (self.sel[c] and lift or 0)
        local r = U.rect(hx + (i - 1) * step, y, hand_cw, hand_ch)
        Cards.drawCard(bb, r, c, {
            face = self.face_text, small_face = self.face_small,
            selected = self.sel[c] and true or false,
        })
        self.hits[#self.hits + 1] = { card = c, rect = r }
    end
    U.text(bb, self.face_small,
        string.format(_("你的手牌 %d 张 · 已选 %d 张%s"), #hand,
            #self:selectedCards(), self.turn == 1 and _(" · 点击选牌") or _(" · 等待中")),
        area.x, hand_y - U.scale(28), area.w, U.scale(18), "center")
    U.hline(bb, area.x, play_y + play_h, area.w, thin, U.BLACK)
end

function M:onContentTap(x, y)
    if not self.hits then return end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if U.inRect(x, y, h.rect) then
            self:toggleCard(h.card)
            return
        end
    end
end

return M
