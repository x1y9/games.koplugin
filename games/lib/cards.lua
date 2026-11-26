--[[--
Shared playing-card helpers: deck creation, ranking and monochrome drawing.

Suits are 1 spade, 2 heart, 3 diamond, 4 club; jokers use suit 0 and
ranks 14 (small joker) / 15 (big joker). Every drawing routine uses only
black and white so the cards stay crisp on e-ink displays.
]]

local U = require("games/lib/util")
local _ = require("gettext")

local C = {}

C.SPADE, C.HEART, C.DIAMOND, C.CLUB = 1, 2, 3, 4

function C.rankText(rank)
    if rank == 14 then return _("小王") end
    if rank == 15 then return _("大王") end
    local names = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    return names[rank] or tostring(rank)
end

function C.suitText(suit)
    local names = { "", "♠", "♥", "♦", "♣" }
    return names[suit] or ""
end

function C.isRed(suit)
    return suit == C.HEART or suit == C.DIAMOND
end

function C.newDeck(with_jokers)
    local deck = {}
    for suit = 1, 4 do
        for rank = 1, 13 do
            deck[#deck + 1] = { rank = rank, suit = suit }
        end
    end
    if with_jokers then
        deck[#deck + 1] = { rank = 14, suit = 0 }
        deck[#deck + 1] = { rank = 15, suit = 0 }
    end
    return deck
end

function C.shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

function C.sortHand(cards)
    table.sort(cards, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.suit < b.suit
    end)
    return cards
end

--- Suit drawn with simple geometry, so no special glyphs are required.
function C.drawSuit(bb, cx, cy, size, suit, color)
    color = color or U.BLACK
    local s = size / 2
    if suit == C.DIAMOND then
        local t = math.max(1, s * 0.4)
        U.line(bb, cx, cy - s, cx + s, cy, t, color)
        U.line(bb, cx + s, cy, cx, cy + s, t, color)
        U.line(bb, cx, cy + s, cx - s, cy, t, color)
        U.line(bb, cx - s, cy, cx, cy - s, t, color)
    elseif suit == C.HEART then
        local r = s * 0.52
        local t = math.max(1, s * 0.4)
        U.disc(bb, cx - r * 0.7, cy - r * 0.35, r, color)
        U.disc(bb, cx + r * 0.7, cy - r * 0.35, r, color)
        U.line(bb, cx - r * 1.55, cy - r * 0.2, cx, cy + s, t, color)
        U.line(bb, cx + r * 1.55, cy - r * 0.2, cx, cy + s, t, color)
    elseif suit == C.SPADE then
        local t = math.max(1, s * 0.4)
        U.line(bb, cx, cy - s, cx - s, cy + s * 0.4, t, color)
        U.line(bb, cx, cy - s, cx + s, cy + s * 0.4, t, color)
        U.line(bb, cx - s, cy + s * 0.4, cx + s, cy + s * 0.4, t, color)
        U.fill(bb, cx - s * 0.18, cy + s * 0.4, s * 0.36, s * 0.75, color)
    elseif suit == C.CLUB then
        local r = s * 0.45
        U.disc(bb, cx, cy - s * 0.5, r, color)
        U.disc(bb, cx - s * 0.55, cy + s * 0.15, r, color)
        U.disc(bb, cx + s * 0.55, cy + s * 0.15, r, color)
        U.fill(bb, cx - s * 0.15, cy + s * 0.1, s * 0.3, s * 0.8, color)
    end
end

--- Draw a face-up card. opts: face, small_face, selected, dim, thick.
function C.drawCard(bb, r, card, opts)
    opts = opts or {}
    local face = opts.face
    local small = opts.small_face or face
    local thick = math.max(2, U.scale(opts.thick and 2 or 1))
    U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
    if opts.dim then
        U.dither(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK, 4)
    end
    U.border(bb, r.x, r.y, r.w, r.h, opts.selected and thick + 1 or thick, U.BLACK)
    if opts.selected then
        U.border(bb, r.x + thick + 1, r.y + thick + 1, r.w - (thick + 1) * 2,
            r.h - (thick + 1) * 2, 1, U.BLACK)
    end
    if not card then return end
    if card.rank == 14 or card.rank == 15 then
        local label = C.rankText(card.rank)
        U.text(bb, small, label, r.x + 2, r.y + 2, r.w - 4, r.h * 0.55, "center", true)
        C.drawSuit(bb, r.x + r.w / 2, r.y + r.h * 0.78, math.min(r.w, r.h) * 0.3, 0)
        return
    end
    local label = C.rankText(card.rank)
    local lw = math.min(r.w - 6, U.textWidth(face, label, true) + 4)
    U.text(bb, face, label, r.x + 3, r.y + 2, lw, r.h * 0.32, "left", true)
    U.text(bb, small, label, r.x + r.w - lw - 3, r.y + r.h - r.h * 0.32 - 2,
        lw, r.h * 0.32, "right")
    local sym = math.min(r.w * 0.42, r.h * 0.34)
    C.drawSuit(bb, r.x + r.w * 0.55, r.y + r.h * 0.62, sym, card.suit)
end

function C.drawBack(bb, r, opts)
    opts = opts or {}
    local thick = math.max(2, U.scale(1))
    U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
    U.border(bb, r.x, r.y, r.w, r.h, thick, U.BLACK)
    if opts.empty then
        U.dither(bb, r.x + 2, r.y + 2, r.w - 4, r.h - 4, U.BLACK, 5)
        return
    end
    U.border(bb, r.x + 3, r.y + 3, r.w - 6, r.h - 6, 1, U.BLACK)
    U.dither(bb, r.x + 5, r.y + 5, r.w - 10, r.h - 10, U.BLACK, 4)
    C.drawSuit(bb, r.x + r.w / 2, r.y + r.h / 2,
        math.min(r.w, r.h) * 0.36, C.SPADE)
end

return C
