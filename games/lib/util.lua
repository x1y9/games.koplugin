--[[--
Small drawing / math helpers shared by every game.

The plugin only ever uses pure black and white so that it looks good on
e-ink screens, and every routine here works directly on a Blitbuffer.
]]

local Blitbuffer = require("ffi/blitbuffer")
local RenderText = require("ui/rendertext")
local Screen = require("device").screen

local U = {}
math.randomseed(os.time())

U.BLACK = Blitbuffer.COLOR_BLACK
U.WHITE = Blitbuffer.COLOR_WHITE

--- DPI aware size helper (returns an integer).
function U.scale(px)
    return math.floor(Screen:scaleBySize(px) + 0.5)
end

function U.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function U.sign(v)
    if v > 0 then return 1 elseif v < 0 then return -1 end
    return 0
end

function U.randInt(a, b)
    if b == nil then
        a, b = 1, a
    end
    if b < a then a, b = b, a end
    return math.random(a, b)
end

function U.shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

function U.copy(t)
    if type(t) ~= "table" then return t end
    local r = {}
    for k, v in pairs(t) do
        r[k] = U.copy(v)
    end
    return r
end

function U.inRect(x, y, r)
    return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

function U.rect(x, y, w, h)
    return { x = x, y = y, w = w, h = h }
end

function U.fill(bb, x, y, w, h, color)
    w, h = math.floor(w), math.floor(h)
    if w <= 0 or h <= 0 then return end
    bb:paintRect(math.floor(x), math.floor(y), w, h, color or U.BLACK)
end

function U.border(bb, x, y, w, h, thickness, color)
    thickness = math.max(1, math.floor(thickness or 2))
    color = color or U.BLACK
    w, h = math.floor(w), math.floor(h)
    if w <= 0 or h <= 0 then return end
    U.fill(bb, x, y, w, thickness, color)
    U.fill(bb, x, y + h - thickness, w, thickness, color)
    U.fill(bb, x, y, thickness, h, color)
    U.fill(bb, x + w - thickness, y, thickness, h, color)
end

function U.hline(bb, x, y, w, thickness, color)
    U.fill(bb, x, y, w, math.max(1, math.floor(thickness or 2)), color)
end

function U.vline(bb, x, y, h, thickness, color)
    U.fill(bb, x, y, math.max(1, math.floor(thickness or 2)), h, color)
end

--- 50% (step = 2) or 25% (step = 4) dither used to fake gray.
function U.dither(bb, x, y, w, h, color, step)
    step = step or 2
    local y0, y1 = math.floor(y), math.floor(y + h - 1)
    local x0, x1 = math.floor(x), math.floor(x + w - 1)
    for yy = y0, y1, step do
        local off = (yy - y0) % step
        for xx = x0 + off, x1, step do
            bb:paintRect(xx, yy, 1, 1, color or U.BLACK)
        end
    end
end

function U.disc(bb, cx, cy, r, color)
    r = math.max(1, math.floor(r))
    cx, cy = math.floor(cx), math.floor(cy)
    for dy = -r, r do
        local dx = math.floor(math.sqrt(math.max(0, r * r - dy * dy)) + 0.5)
        U.fill(bb, cx - dx, cy + dy, dx * 2 + 1, 1, color or U.BLACK)
    end
end

function U.ring(bb, cx, cy, r, thickness, color)
    U.disc(bb, cx, cy, r, color)
    local inner = math.max(0, math.floor(r) - math.max(1, math.floor(thickness or 2)))
    if inner > 0 then
        U.disc(bb, cx, cy, inner, U.WHITE)
    end
end

--- Bressenham line (integer, no anti-aliasing -> perfect for e-ink).
function U.line(bb, x0, y0, x1, y1, thickness, color)
    thickness = math.max(1, math.floor(thickness or 2))
    x0, y0, x1, y1 = math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1)
    local dx, dy = math.abs(x1 - x0), -math.abs(y1 - y0)
    local sx = x0 < x1 and 1 or -1
    local sy = y0 < y1 and 1 or -1
    local err = dx + dy
    local half = math.floor(thickness / 2)
    while true do
        U.fill(bb, x0 - half, y0 - half, thickness, thickness, color)
        if x0 == x1 and y0 == y1 then break end
        local e2 = 2 * err
        if e2 >= dy then
            err = err + dy
            x0 = x0 + sx
            if thickness <= 2 then
                -- fill the gap between successive pixels
                U.fill(bb, x0 - half, y0 - half, thickness, thickness, color)
            end
        end
        if e2 <= dx then
            err = err + dx
            y0 = y0 + sy
        end
    end
end

function U.textWidth(face, text, bold)
    if not text or text == "" then return 0 end
    local s = RenderText:sizeUtf8Text(0, nil, face, tostring(text), true, bold)
    return s.x
end

--- Clip a string so it fits into max_width, appending an ellipsis when needed.
function U.fit(face, text, max_width, bold)
    text = tostring(text or "")
    if max_width <= 0 then return "" end
    if U.textWidth(face, text, bold) <= max_width then
        return text
    end
    local ok, res = pcall(function()
        return RenderText:truncateTextByWidth(text, face, max_width, true, bold)
    end)
    if ok and res then return res end
    -- Fallback: progressively cut characters (utf8 aware enough for our use).
    while #text > 1 do
        text = text:sub(1, #text - 1)
        if U.textWidth(face, text .. "…", bold) <= max_width then
            return text .. "…"
        end
    end
    return ""
end

--- Draw a single line of text, vertically centred inside (x, y, w, h).
function U.text(bb, face, text, x, y, w, h, align, bold, color)
    if text == nil then return 0 end
    text = tostring(text)
    if text == "" then return 0 end
    local s = RenderText:sizeUtf8Text(0, w, face, text, true, bold)
    local th = s.y_top + s.y_bottom
    local baseline = math.floor(y + (h - th) / 2 + s.y_top)
    local tx = math.floor(x)
    if align == "center" then
        tx = math.floor(x + (w - s.x) / 2)
    elseif align == "right" then
        tx = math.floor(x + w - s.x)
    end
    if tx < x then tx = math.floor(x) end
    RenderText:renderUtf8Text(bb, tx, baseline, face, text, true, bold,
        color or U.BLACK, w)
    return s.x
end

--- Multi-line text inside a box. Returns the height used.
function U.paragraph(bb, face, text, x, y, w, h, line_gap)
    line_gap = line_gap or U.scale(3)
    local sample = RenderText:sizeUtf8Text(0, nil, face, "国Ag", true, false)
    local line_h = sample.y_top + sample.y_bottom + line_gap
    local cy = y
    for line in tostring(text):gmatch("[^\n]+") do
        if cy + line_h > y + h then break end
        U.text(bb, face, line, x, cy, w, line_h, "left")
        cy = cy + line_h
    end
    return cy - y
end

--- Standard push button: outline (or filled) rectangle with centred label.
function U.button(bb, r, face, label, opts)
    opts = opts or {}
    local bs = opts.bordersize or math.max(2, U.scale(1))
    if opts.filled then
        U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
    else
        U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
    end
    if opts.disabled then
        U.dither(bb, r.x, r.y, r.w, r.h, U.BLACK, 4)
    end
    U.border(bb, r.x, r.y, r.w, r.h, bs, U.BLACK)
    local color = opts.filled and U.WHITE or U.BLACK
    local f = opts.small_face or face
    if not opts.small_face and U.textWidth(face, label, true) > r.w - bs * 2 - 6 then
        f = opts.tiny_face or face
    end
    U.text(bb, f, label, r.x + bs + 3, r.y + bs, r.w - bs * 2 - 6, r.h - bs * 2,
        "center", opts.bold, color)
end

--- Square grid that is centred inside area (cells stay square).
function U.grid(area, cols, rows)
    local cw = math.floor(math.min(area.w / cols, area.h / rows))
    if cw < 2 then cw = 2 end
    local w, h = cw * cols, cw * rows
    return {
        x = math.floor(area.x + (area.w - w) / 2),
        y = math.floor(area.y + (area.h - h) / 2),
        w = w, h = h, cw = cw, ch = cw,
        cols = cols, rows = rows,
    }
end

function U.cell(g, cx, cy)
    return {
        x = g.x + (cx - 1) * g.cw,
        y = g.y + (cy - 1) * g.ch,
        w = g.cw, h = g.ch,
    }
end

function U.cellAt(g, px, py)
    if px < g.x or py < g.y or px >= g.x + g.w or py >= g.y + g.h then
        return nil
    end
    local cx = math.floor((px - g.x) / g.cw) + 1
    local cy = math.floor((py - g.y) / g.ch) + 1
    if cx < 1 or cy < 1 or cx > g.cols or cy > g.rows then return nil end
    return cx, cy
end

function U.formatTime(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    return string.format("%d:%02d", m, s)
end

--- Small X mark, used for "wrong / flagged" cells.
function U.cross(bb, r, thickness, color, inset)
    inset = inset or math.floor(math.min(r.w, r.h) * 0.25)
    U.line(bb, r.x + inset, r.y + inset, r.x + r.w - inset - 1, r.y + r.h - inset - 1, thickness, color)
    U.line(bb, r.x + r.w - inset - 1, r.y + inset, r.x + inset, r.y + r.h - inset - 1, thickness, color)
end

return U
