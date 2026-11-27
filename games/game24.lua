local Base = require("games/lib/base")
local U = require("games/lib/util")
local _ = require("gettext")

local M = Base:extend{
    name = "game24",
    title = _("24 点"),
    help_text = _([[
    用四个数字和 + − × ÷ 算出 24。

• 点击两个数字，再点击下方运算符，得到一个新数字
• 先点的数字在左，后点的在右，所以减法和除法要注意顺序
• 计算后结果会自动选中，直接再点一个数字和运算符即可继续
• 重复操作，直到只剩一个数字
• 结果正好是 24 即获胜；不是 24 可以撤销
• “提示”会给出当前数字的一种解法

菜单 → 设置可切换数字范围。]]),
    options = {
        { id = "range", label = _("数字范围"), values = { "1–10", "1–13" }, default = 1 },
    },
}

local function gcd(a, b)
    a, b = math.abs(a), math.abs(b)
    while b ~= 0 do a, b = b, a % b end
    return a == 0 and 1 or a
end

local function frac(n, d)
    d = d or 1
    if d < 0 then n, d = -n, -d end
    local g = gcd(n, d)
    return { n = n / g, d = d / g }
end

local function fval(f)
    return f.n / f.d
end

local function fadd(a, b) return frac(a.n * b.d + b.n * a.d, a.d * b.d) end
local function fsub(a, b) return frac(a.n * b.d - b.n * a.d, a.d * b.d) end
local function fmul(a, b) return frac(a.n * b.n, a.d * b.d) end
local function fdiv(a, b)
    if b.n == 0 then return nil end
    return frac(a.n * b.d, a.d * b.n)
end

local OPS = {
    { id = "add", sym = "+", fn = fadd, commutative = true },
    { id = "sub", sym = "−", fn = fsub },
    { id = "mul", sym = "×", fn = fmul, commutative = true },
    { id = "div", sym = "÷", fn = fdiv },
}

local function solve(list)
    if #list == 1 then
        if math.abs(fval(list[1].v) - 24) < 0.0001 then
            return list[1].e
        end
        return nil
    end
    for i = 1, #list do
        for j = i + 1, #list do
            for _, op in ipairs(OPS) do
                -- Subtraction and division depend on operand order, so try
                -- both arrangements; addition and multiplication do not.
                local combos = { { list[i], list[j] } }
                if not op.commutative then
                    combos[2] = { list[j], list[i] }
                end
                for _, pair in ipairs(combos) do
                    local r = op.fn(pair[1].v, pair[2].v)
                    if r then
                        local rest = {}
                        for k = 1, #list do
                            if k ~= i and k ~= j then rest[#rest + 1] = list[k] end
                        end
                        rest[#rest + 1] = {
                            v = r,
                            e = "(" .. pair[1].e .. op.sym .. pair[2].e .. ")",
                        }
                        local solved = solve(rest)
                        if solved then return solved end
                    end
                end
            end
        end
    end
    return nil
end

local function expressionFor(f)
    if f.n < 0 then
        return "(" .. tostring(f.n) .. "/" .. tostring(f.d) .. ")"
    elseif f.d == 1 then
        return tostring(f.n)
    end
    return "(" .. tostring(f.n) .. "/" .. tostring(f.d) .. ")"
end

function M:onOptionChanged()
    self:newGame()
end

function M:resetGame()
    local maxn = self:opt("range") == 1 and 10 or 13
    self.wins = self:getBest("wins") or 0
    local nums
    for _ = 1, 300 do
        nums = { math.random(1, maxn), math.random(1, maxn), math.random(1, maxn), math.random(1, maxn) }
        local list = {}
        for i = 1, 4 do
            list[i] = { v = frac(nums[i]), e = tostring(nums[i]) }
        end
        if solve(list) then break end
        nums = nil
    end
    if not nums then nums = { 6, 6, 6, 6 } end
    self.tiles = {}
    for i = 1, 4 do
        self.tiles[i] = frac(nums[i])
    end
    self.selected = {}
    self.history = {}
    self.moves = 0
    self.finished = false
    self.solved = false
    self.message = nil
    self.tile_rects = nil
end

function M:tileText(f)
    if f.d == 1 then return tostring(f.n) end
    return tostring(f.n) .. "/" .. tostring(f.d)
end

function M:onContentTap(x, y)
    if self.finished or not self.tile_rects then return end
    for i, r in ipairs(self.tile_rects) do
        if U.inRect(x, y, r) then
            local found
            for k, idx in ipairs(self.selected) do
                if idx == i then found = k end
            end
            if found then
                table.remove(self.selected, found)
            elseif #self.selected < 2 then
                self.selected[#self.selected + 1] = i
            else
                self.selected = { i }
            end
            self.message = nil
            return
        end
    end
end

function M:applyOp(opId)
    if self.finished or #self.selected ~= 2 then
        self.message = _("请先选中两个数字")
        return
    end
    -- Keep the tap order: the first selected number is the left operand and
    -- the second is the right operand. This matters for subtraction and
    -- division (which may yield negative or fractional results).
    local a, b = self.selected[1], self.selected[2]
    local op
    for _, o in ipairs(OPS) do
        if o.id == opId then op = o end
    end
    if not op then return end
    local result = op.fn(self.tiles[a], self.tiles[b])
    if not result then
        self.message = _("不能除以 0")
        return
    end
    self.history[#self.history + 1] = {
        tiles = U.copy(self.tiles),
        moves = self.moves,
        solved = self.solved,
    }
    local lo, hi = math.min(a, b), math.max(a, b)
    table.remove(self.tiles, hi)
    table.remove(self.tiles, lo)
    table.insert(self.tiles, lo, result)
    self.selected = {}
    self.moves = self.moves + 1
    self.message = nil
    if #self.tiles == 1 then
        if result.n == 24 and result.d == 1 then
            self.finished = true
            self.solved = true
            self.wins = self.wins + 1
            G_reader_settings:saveSetting("games_" .. self.name .. "_wins", self.wins)
            self.new_record = self:setBest(self.wins, "wins")
            self.message = _("正好是 24，答对了！")
            self:refresh("full")
        else
            self.message = string.format(_("结果是 %s，不是 24"), self:tileText(result))
        end
    else
        -- 结果已经落在 lo 位置；自动选中它，方便马上参与下一步计算。
        self.selected = { lo }
    end
end

function M:onControl(id)
    for _, o in ipairs(OPS) do
        if o.id == id then
            self:applyOp(id)
            return
        end
    end
    if id == "undo" then
        local st = table.remove(self.history)
        if st then
            self.tiles = st.tiles
            self.moves = st.moves
            self.solved = st.solved
            self.finished = false
            self.selected = {}
            self.message = _("已撤销")
        end
    elseif id == "hint" then
        local list = {}
        for i, f in ipairs(self.tiles) do
            list[i] = { v = f, e = expressionFor(f) }
        end
        local sol = solve(list)
        if sol then
            self:info(_("一种解法：") .. "\n" .. sol .. " = 24")
            self.message = _("已显示解法")
        else
            self.message = _("当前数字已无解，请撤销或换一题")
        end
    elseif id == "new" then
        self:newGame()
    elseif id == "restart" then
        self:newGame()
    end
end

function M:getControls()
    return {
        {
            { label = "+", id = "add" },
            { label = "−", id = "sub" },
            { label = "×", id = "mul" },
            { label = "÷", id = "div" },
        },
        {
            { label = _("撤销"), id = "undo", disabled = self.history and #self.history == 0 },
            { label = _("提示"), id = "hint" },
            { label = _("换一题"), id = "new" },
        },
    }
end

function M:getStatus()
    local parts = { string.format(_("已解出 %d 题"), self.wins) }
    if self.solved then
        parts[#parts + 1] = _("完成！")
    elseif self.message then
        parts[#parts + 1] = self.message
    else
        parts[#parts + 1] = _("选中两个数字后选择运算")
    end
    return table.concat(parts, " · ")
end

function M:drawContent(bb, area)
    local n = #self.tiles
    local gap = math.max(6, U.scale(8))
    local tile_w = math.min(math.floor((area.w - gap * 3) / 4), U.scale(120))
    local tile_h = math.min(math.floor(area.h * 0.42), math.floor(tile_w * 1.25))
    local total_w = tile_w * 4 + gap * 3
    local start_x = area.x + math.floor((area.w - total_w) / 2)
    local top = area.y + math.floor(area.h * 0.18)
    self.tile_rects = {}
    for index = 1, 4 do
        local r = U.rect(start_x + (index - 1) * (tile_w + gap), top, tile_w, tile_h)
        if index <= n then
            self.tile_rects[#self.tile_rects + 1] = r
            local selected = false
            for _, si in ipairs(self.selected) do
                if si == index then selected = true end
            end
            if selected then
                U.fill(bb, r.x, r.y, r.w, r.h, U.BLACK)
                U.border(bb, r.x, r.y, r.w, r.h, math.max(3, U.scale(2)), U.BLACK)
                U.text(bb, self.face_huge, self:tileText(self.tiles[index]),
                    r.x + 4, r.y, r.w - 8, r.h, "center", true, U.WHITE)
            else
                U.fill(bb, r.x, r.y, r.w, r.h, U.WHITE)
                U.border(bb, r.x, r.y, r.w, r.h, math.max(2, U.scale(2)), U.BLACK)
                U.text(bb, self.face_huge, self:tileText(self.tiles[index]),
                    r.x + 4, r.y, r.w - 8, r.h, "center", true)
            end
        else
            U.border(bb, r.x, r.y, r.w, r.h, math.max(1, U.scale(1)), U.BLACK)
            U.dither(bb, r.x + 1, r.y + 1, r.w - 2, r.h - 2, U.BLACK, 5)
        end
    end
    local target_y = top + tile_h + gap * 2
    U.text(bb, self.face_big, "= 24", area.x, target_y, area.w, U.scale(30), "center", true)
    local hint_y = target_y + U.scale(42)
    U.paragraph(bb, self.face_small,
        _("加法 + · 减法 − · 乘法 × · 除法 ÷\n点击数字选中，再点运算符。\n结果会自动选中。"),
        area.x + U.scale(10), hint_y, area.w - U.scale(20), area.h - (hint_y - area.y),
        U.scale(4))
end

return M
