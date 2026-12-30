--[[--
Chinese chess rules and computer player.

Pieces are plain tables `{ side = 1|2, kind = "K"|"A"|"E"|"H"|"R"|"C"|"P" }`
stored in a 10x9 board (`board[y][x]`). Side 1 is red (bottom), side 2 is black.

Search uses make/unmake on the caller's board and restores it afterwards, so
no board is copied during minimax. The root search is iterative deepening with
a wall-clock budget, and leaves are resolved with a capture-only quiescence
search.
]]

local AI = {}

local INF = 1e9
local MATE = 100000
-- Larger than any mate score so the engine never stalls by repeating a
-- position when a non-repeating legal move exists.
local REPEAT_PENALTY = 300000

local VALUE = {
    K = 100000,
    R = 900,
    C = 450,
    H = 400,
    A = 200,
    E = 200,
    P = 100,
}

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local DIAGS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

-- Horse moves: target offset and the leg ("horse eye") offset.
local HORSE_MOVES = {
    { 1, 2, 0, 1 }, { -1, 2, 0, 1 }, { 1, -2, 0, -1 }, { -1, -2, 0, -1 },
    { 2, 1, 1, 0 }, { 2, -1, 1, 0 }, { -2, 1, -1, 0 }, { -2, -1, -1, 0 },
}

local ELEPHANT_MOVES = { { 2, 2 }, { 2, -2 }, { -2, 2 }, { -2, -2 } }

local function inBoard(x, y)
    return x >= 1 and x <= 9 and y >= 1 and y <= 10
end

--- Compact key identifying a position including the side to move.
function AI.positionKey(b, side)
    local parts, n = {}, 0
    for y = 1, 10 do
        local row = b[y]
        for x = 1, 9 do
            n = n + 1
            local p = row[x]
            if p then
                parts[n] = p.side == 1 and p.kind or p.kind:lower()
            else
                parts[n] = "."
            end
        end
    end
    n = n + 1
    parts[n] = side == 1 and "r" or "b"
    return table.concat(parts)
end

local function palace(side, x, y)
    if x < 4 or x > 6 then return false end
    if side == 1 then return y >= 8 and y <= 10 end
    return y >= 1 and y <= 3
end

function AI.findKing(b, side)
    for y = 1, 10 do
        local row = b[y]
        for x = 1, 9 do
            local p = row[x]
            if p and p.side == side and p.kind == "K" then return x, y end
        end
    end
end

--- Generate moves, optionally only captures.
function AI.pseudoMoves(b, side, captures_only)
    local out = {}
    local function add(x, y, tx, ty)
        if not inBoard(tx, ty) then return end
        local t = b[ty][tx]
        if captures_only and not t then return end
        if not t or t.side ~= side then
            out[#out + 1] = { x = x, y = y, tx = tx, ty = ty }
        end
    end
    for y = 1, 10 do
        local row = b[y]
        for x = 1, 9 do
            local p = row[x]
            if p and p.side == side then
                local k = p.kind
                if k == "K" then
                    for i = 1, 4 do
                        local d = DIRS[i]
                        local nx, ny = x + d[1], y + d[2]
                        if palace(side, nx, ny) then add(x, y, nx, ny) end
                    end
                elseif k == "A" then
                    for i = 1, 4 do
                        local d = DIAGS[i]
                        local nx, ny = x + d[1], y + d[2]
                        if palace(side, nx, ny) then add(x, y, nx, ny) end
                    end
                elseif k == "E" then
                    for i = 1, 4 do
                        local d = ELEPHANT_MOVES[i]
                        local nx, ny = x + d[1], y + d[2]
                        local ex, ey = x + d[1] / 2, y + d[2] / 2
                        local own = (side == 1 and ny >= 6) or (side == 2 and ny <= 5)
                        if inBoard(nx, ny) and own and not b[ey][ex] then
                            add(x, y, nx, ny)
                        end
                    end
                elseif k == "H" then
                    for i = 1, 8 do
                        local j = HORSE_MOVES[i]
                        local nx, ny = x + j[1], y + j[2]
                        if inBoard(nx, ny) and not b[y + j[4]][x + j[3]] then
                            add(x, y, nx, ny)
                        end
                    end
                elseif k == "R" then
                    for i = 1, 4 do
                        local d = DIRS[i]
                        local nx, ny = x + d[1], y + d[2]
                        while inBoard(nx, ny) do
                            local t = b[ny][nx]
                            if not t then
                                if not captures_only then
                                    out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                end
                            else
                                if t.side ~= side then
                                    out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                end
                                break
                            end
                            nx, ny = nx + d[1], ny + d[2]
                        end
                    end
                elseif k == "C" then
                    for i = 1, 4 do
                        local d = DIRS[i]
                        local nx, ny = x + d[1], y + d[2]
                        local screen = false
                        while inBoard(nx, ny) do
                            local t = b[ny][nx]
                            if not screen then
                                if t then
                                    screen = true
                                elseif not captures_only then
                                    out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                end
                            elseif t then
                                if t.side ~= side then
                                    out[#out + 1] = { x = x, y = y, tx = nx, ty = ny }
                                end
                                break
                            end
                            nx, ny = nx + d[1], ny + d[2]
                        end
                    end
                elseif k == "P" then
                    local dy = side == 1 and -1 or 1
                    add(x, y, x, y + dy)
                    local crossed = (side == 1 and y <= 5) or (side == 2 and y >= 6)
                    if crossed then
                        add(x, y, x - 1, y)
                        add(x, y, x + 1, y)
                    end
                end
            end
        end
    end
    return out
end

--- Is square (x, y) attacked by `bySide`?
function AI.attacked(b, x, y, bySide)
    local function enemy(px, py, kind)
        local p = inBoard(px, py) and b[py][px]
        return p and p.side == bySide and p.kind == kind
    end

    -- Pawns / soldiers: forward attack, plus sideways after crossing the river.
    local pawn_from_y = bySide == 1 and y + 1 or y - 1
    if enemy(x, pawn_from_y, "P") then return true end
    local crossed = (bySide == 1 and y <= 5) or (bySide == 2 and y >= 6)
    if crossed and (enemy(x - 1, y, "P") or enemy(x + 1, y, "P")) then return true end

    -- Horses, respecting the leg of the attacking horse.
    for i = 1, 8 do
        local j = HORSE_MOVES[i]
        local ax, ay = x - j[1], y - j[2]
        local lx, ly = ax + j[3], ay + j[4]
        if enemy(ax, ay, "H") and inBoard(lx, ly) and not b[ly][lx] then return true end
    end

    -- Elephants (only on their own side of the river, eye must be empty).
    for i = 1, 4 do
        local d = ELEPHANT_MOVES[i]
        local ax, ay = x + d[1], y + d[2]
        local ex, ey = x + d[1] / 2, y + d[2] / 2
        local own = (bySide == 1 and ay >= 6) or (bySide == 2 and ay <= 5)
        if own and enemy(ax, ay, "E") and not b[ey][ex] then return true end
    end

    -- Advisors (only inside their palace).
    for i = 1, 4 do
        local d = DIAGS[i]
        local ax, ay = x + d[1], y + d[2]
        if palace(bySide, ax, ay) and enemy(ax, ay, "A") then return true end
    end

    -- King / general next to the square.
    for i = 1, 4 do
        local d = DIRS[i]
        if enemy(x + d[1], y + d[2], "K") then return true end
    end

    -- Rook / cannon along the four rays.
    for i = 1, 4 do
        local d = DIRS[i]
        local nx, ny = x + d[1], y + d[2]
        local seen = false
        while inBoard(nx, ny) do
            local p = b[ny][nx]
            if p then
                if not seen then
                    if p.side == bySide and p.kind == "R" then return true end
                    seen = true
                else
                    if p.side == bySide and p.kind == "C" then return true end
                    break
                end
            end
            nx, ny = nx + d[1], ny + d[2]
        end
    end
    return false
end

--- True when `side` is not in check and the two kings do not face each other.
local function kingSafeAt(b, side, kx, ky, okx, oky)
    if not kx then return false end
    if okx and okx == kx then
        local clear = true
        for yy = math.min(ky, oky) + 1, math.max(ky, oky) - 1 do
            if b[yy][kx] then
                clear = false
                break
            end
        end
        if clear then return false end
    end
    return not AI.attacked(b, kx, ky, 3 - side)
end

local function makeMove(b, m)
    local p = b[m.y][m.x]
    local captured = b[m.ty][m.tx]
    b[m.ty][m.tx] = p
    b[m.y][m.x] = nil
    return captured
end

local function unmakeMove(b, m, captured)
    b[m.y][m.x] = b[m.ty][m.tx]
    b[m.ty][m.tx] = captured
end

--- Legal moves. The board is modified in place and restored before returning.
function AI.legalMoves(b, side, captures_only)
    local out = {}
    local kx, ky = AI.findKing(b, side)
    if not kx then return out end
    local okx, oky = AI.findKing(b, 3 - side)
    for _, m in ipairs(AI.pseudoMoves(b, side, captures_only)) do
        local cap = makeMove(b, m)
        local nkx, nky = kx, ky
        if m.x == kx and m.y == ky then nkx, nky = m.tx, m.ty end
        local nokx, noky = okx, oky
        if okx and m.tx == okx and m.ty == oky then nokx, noky = nil, nil end
        if kingSafeAt(b, side, nkx, nky, nokx, noky) then
            out[#out + 1] = m
        end
        unmakeMove(b, m, cap)
    end
    return out
end

function AI.safe(b, side)
    local kx, ky = AI.findKing(b, side)
    local okx, oky = AI.findKing(b, 3 - side)
    return kingSafeAt(b, side, kx, ky, okx, oky)
end

-----------------------------------------------------------------------------
-- evaluation
-----------------------------------------------------------------------------

--- Positional bonus (red's point of view) for a piece on (x, y).
local function positional(p, x, y)
    local red = p.side == 1
    local adv = red and (10 - y) or (y - 1) -- 0 at home, 9 on the enemy baseline
    local cx = 4 - math.abs(x - 5)          -- 4 for the centre file, 0 for an edge
    local k = p.kind
    if k == "P" then
        local v = adv * 10
        if adv >= 5 then v = v + 25 + cx * 6 end -- crossed the river
        if adv >= 8 then v = v + 20 end
        return v
    elseif k == "H" then
        local v = cx * 10 + adv * 5
        if cx == 0 then v = v - 25 end -- horses on the edge are clumsy
        return v
    elseif k == "C" then
        local v = cx * 8 + adv * 2
        if cx == 0 then v = v - 15 end
        return v
    elseif k == "R" then
        return cx * 5 + adv * 6
    elseif k == "E" then
        return cx * 3
    elseif k == "A" then
        return cx * 2
    elseif k == "K" then
        -- staying on the back rank is safer
        return red and (y - 8) * 8 or (3 - y) * 8
    end
    return 0
end

--- Rough mobility count (cheap; ignores pins and check).
local function mobility(b, x, y, p)
    local k = p.kind
    local m = 0
    if k == "R" then
        for i = 1, 4 do
            local d = DIRS[i]
            local nx, ny = x + d[1], y + d[2]
            while inBoard(nx, ny) do
                local t = b[ny][nx]
                if t then
                    if t.side ~= p.side then m = m + 1 end
                    break
                end
                m = m + 1
                nx, ny = nx + d[1], ny + d[2]
            end
        end
    elseif k == "C" then
        for i = 1, 4 do
            local d = DIRS[i]
            local nx, ny = x + d[1], y + d[2]
            local screen = false
            while inBoard(nx, ny) do
                local t = b[ny][nx]
                if not screen then
                    if t then
                        screen = true
                    else
                        m = m + 1
                    end
                elseif t then
                    if t.side ~= p.side then m = m + 1 end
                    break
                end
                nx, ny = nx + d[1], ny + d[2]
            end
        end
    elseif k == "H" then
        for i = 1, 8 do
            local j = HORSE_MOVES[i]
            local nx, ny = x + j[1], y + j[2]
            if inBoard(nx, ny) and not b[y + j[4]][x + j[3]] then
                local t = b[ny][nx]
                if not t or t.side ~= p.side then m = m + 1 end
            end
        end
    end
    return m
end

local function evaluate(b, side)
    local score = 0
    for y = 1, 10 do
        local row = b[y]
        for x = 1, 9 do
            local p = row[x]
            if p then
                local v = VALUE[p.kind] + positional(p, x, y)
                local k = p.kind
                if k == "R" or k == "C" or k == "H" then
                    v = v + mobility(b, x, y, p) * 2
                end
                if p.side == side then
                    score = score + v
                else
                    score = score - v
                end
            end
        end
    end
    return score
end

-----------------------------------------------------------------------------
-- search
-----------------------------------------------------------------------------

local QDEPTH = 6

local function tick(ctx)
    ctx.nodes = ctx.nodes + 1
    if ctx.deadline and (ctx.nodes % 256) == 0 and os.clock() > ctx.deadline then
        ctx.aborted = true
    end
end

local function moveScore(b, m)
    local victim = b[m.ty][m.tx]
    local mover = b[m.y][m.x]
    local gain = positional(mover, m.tx, m.ty) - positional(mover, m.x, m.y)
    if victim then
        return 100000 + VALUE[victim.kind] * 10 - VALUE[mover.kind] + gain
    end
    return gain
end

local function orderMoves(b, moves)
    for _, m in ipairs(moves) do m._score = moveScore(b, m) end
    table.sort(moves, function(a, c) return a._score > c._score end)
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
end

local function quiesce(b, side, alpha, beta, ply, qdepth, ctx)
    tick(ctx)
    if ctx.aborted then return 0 end

    local kx, ky = AI.findKing(b, side)
    if not kx then return -MATE + ply end
    local okx, oky = AI.findKing(b, 3 - side)
    local in_check = not kingSafeAt(b, side, kx, ky, okx, oky)

    local stand = evaluate(b, side)
    if qdepth <= 0 then return stand end

    if not in_check then
        if stand >= beta then return beta end
        if stand > alpha then alpha = stand end
    end

    local moves
    if in_check then
        moves = AI.legalMoves(b, side)
    else
        moves = AI.legalMoves(b, side, true)
    end
    if #moves == 0 then
        if in_check then return -MATE + ply end
        return stand
    end
    orderMoves(b, moves)

    local best = in_check and -INF or stand
    for _, m in ipairs(moves) do
        local skip = false
        if not in_check then
            -- Delta pruning: even winning this piece cannot raise alpha.
            local victim = b[m.ty][m.tx]
            if victim and stand + VALUE[victim.kind] + 200 < alpha then
                skip = true
            end
        end
        if not skip then
            local cap = makeMove(b, m)
            local score = -quiesce(b, 3 - side, -beta, -alpha, ply + 1, qdepth - 1, ctx)
            unmakeMove(b, m, cap)
            if ctx.aborted then return 0 end
            if score > best then best = score end
            if best > alpha then alpha = best end
            if alpha >= beta then break end
        end
    end
    return best
end

local function negamax(b, side, depth, alpha, beta, ply, ctx)
    tick(ctx)
    if ctx.aborted then return 0 end

    local kx, ky = AI.findKing(b, side)
    if not kx then return -MATE + ply end
    if depth <= 0 then
        return quiesce(b, side, alpha, beta, ply, QDEPTH, ctx)
    end

    local moves = AI.legalMoves(b, side)
    if #moves == 0 then return -MATE + ply end
    orderMoves(b, moves)

    local best = -INF
    for _, m in ipairs(moves) do
        local cap = makeMove(b, m)
        local score = -negamax(b, 3 - side, depth - 1, -beta, -alpha, ply + 1, ctx)
        unmakeMove(b, m, cap)
        if ctx.aborted then return 0 end
        if score > best then best = score end
        if best > alpha then alpha = best end
        if alpha >= beta then break end
    end
    return best
end

local function searchRoot(b, side, depth, ctx, previous)
    local moves = AI.legalMoves(b, side)
    if #moves == 0 then return nil, -MATE end
    shuffle(moves)
    orderMoves(b, moves)
    if previous then
        for i, m in ipairs(moves) do
            if m.x == previous.x and m.y == previous.y
                    and m.tx == previous.tx and m.ty == previous.ty then
                table.remove(moves, i)
                table.insert(moves, 1, m)
                break
            end
        end
    end

    local alpha, beta = -INF, INF
    local bestMove, bestScore = moves[1], -INF
    for _, m in ipairs(moves) do
        local cap = makeMove(b, m)
        local key = ctx.seen and AI.positionKey(b, 3 - side) or nil
        local score = -negamax(b, 3 - side, depth - 1, -beta, -alpha, 1, ctx)
        unmakeMove(b, m, cap)
        if ctx.aborted then return nil, nil end
        if key and ctx.seen[key] and ctx.seen[key] > 0 then
            score = score - REPEAT_PENALTY * math.min(ctx.seen[key], 3)
        end
        local last = ctx.last_move
        if last and not cap
                and m.x == last.tx and m.y == last.ty
                and m.tx == last.x and m.ty == last.y then
            -- Undoing our own previous move just shuffles a piece back and forth.
            score = score - REPEAT_PENALTY
        end
        if score > bestScore then bestScore, bestMove = score, m end
        if bestScore > alpha then alpha = bestScore end
    end
    return bestMove, bestScore
end

--- Pick a move for `side`.
--- `depth` is the maximum iterative-deepening depth (a time limit usually
--- stops earlier).  `opts` may contain:
---   seen: map of position keys already played to their occurrence count
---   last_move: this side's previous move, to avoid shuffling back and forth
--- The board is restored before returning.
function AI.bestMove(b, side, depth, time_limit, opts)
    depth = math.max(1, depth or 2)
    local root = AI.legalMoves(b, side)
    if #root == 0 then return nil end
    if #root == 1 then return root[1] end
    orderMoves(b, root)

    local start = os.clock()
    local deadline = time_limit and (start + time_limit) or nil
    local best = root[1]
    for d = 1, depth do
        local ctx = {
            nodes = 0,
            deadline = deadline,
            seen = opts and opts.seen,
            last_move = opts and opts.last_move,
        }
        local m = searchRoot(b, side, d, ctx, best)
        if ctx.aborted then break end
        if m then best = m end
    end
    return best
end

return AI
