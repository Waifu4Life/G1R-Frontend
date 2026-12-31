-- Drawing helpers shared by every screen.
-- Everything is laid out on a 1920x1080 canvas that main.lua scales to the
-- window, so positions here are in those "design pixels".

local UI = {}
local utf8 = require("utf8")

-- Text from outside the frontend (mod manifests, save names, release notes)
-- isn't always valid UTF-8, and LOVE refuses to measure or draw text that
-- isn't. Bad bytes become "?".
function UI.safe(text)
  text = tostring(text or "")
  if utf8.len(text) then return text end
  local out, i, n = {}, 1, #text
  while i <= n do
    local c = text:byte(i)
    local len = c < 0x80 and 1 or (c >= 0xF0 and c < 0xF5) and 4 or (c >= 0xE0 and c < 0xF0) and 3
      or (c >= 0xC2 and c < 0xE0) and 2 or 0
    local piece = len > 0 and text:sub(i, i + len - 1) or nil
    if piece and #piece == len and utf8.len(piece) then
      out[#out + 1] = piece
      i = i + len
    else
      out[#out + 1] = "?"
      i = i + 1
    end
  end
  return table.concat(out)
end

-- Drop the last character (not the last byte, which could split a letter).
function UI.dropLast(text)
  local off = utf8.offset(text, -1)
  if not off then return "" end
  return text:sub(1, off - 1)
end

UI.W, UI.H = 1920, 1080

-- Phones and tablets: the canvas takes the shape of the screen, so it follows
-- the device as it rotates. The short side stays big enough for every pop-up
-- (the widest is 1200). Elsewhere the canvas stays 1920x1080 and this is unused.
do
  local os = love.system.getOS()
  UI.mobile = FE_FORCE_MOBILE == true or os == "Android" or os == "iOS"
end
UI.portrait = false

-- Returns true when the canvas changed shape.
function UI.fit(w, h)
  if not UI.mobile or w <= 0 or h <= 0 then return false end
  local W, H
  local portrait = h >= w
  if portrait then
    W, H = 1240, math.floor(1240 * h / w + 0.5)
  else
    W, H = math.floor(1080 * w / h + 0.5), 1080
    if W < 1240 then W, H = 1240, math.floor(1240 * h / w + 0.5) end
  end
  if W == UI.W and H == UI.H and portrait == UI.portrait then return false end
  UI.W, UI.H, UI.portrait = W, H, portrait
  return true
end

UI.colors = {
  bg        = { 0, 0, 0 },
  white     = { 1, 1, 1 },
  text      = { 0.05, 0.05, 0.05 },
  tab       = { 0.94, 0.89, 0.69 },   -- cream
  tabActive = { 0.62, 0.86, 0.93 },   -- light blue
  tabBorder = { 1.00, 0.93, 0.10 },   -- yellow
  red       = { 0.93, 0.12, 0.14 },
  art       = { 1.00, 0.70, 0.79 },   -- pink
  saves     = { 1.00, 0.79, 0.05 },   -- amber
  rename    = { 0.76, 0.76, 0.76 },   -- grey
  import    = { 0.79, 0.75, 0.90 },   -- lavender
  carts     = { 0.74, 0.49, 0.36 },   -- brown
  green     = { 0.72, 0.90, 0.13 },
  greenEdge = { 0.25, 0.75, 0.20 },
  focus     = { 0.20, 0.85, 1.00 },
  panel     = { 0.11, 0.13, 0.16 },
  panel2    = { 0.16, 0.18, 0.22 },
  panelEdge = { 0.30, 0.33, 0.38 },
  dim       = { 0.60, 0.63, 0.68 },
  ok        = { 0.35, 0.85, 0.45 },
  warn      = { 1.00, 0.85, 0.20 },
  blue      = { 0.20, 0.45, 0.85 },
}

local fontCache = {}
-- Plain Pixel's pixel grid is 1/15 em: sizes 15, 30, 45... draw every pixel
-- the same size. Other sizes still work but give uneven strokes.
local pixelSize = setmetatable({}, { __mode = "k" })
function UI.pixel(size)
  local key = "p" .. size
  if not fontCache[key] then
    local ok, f = pcall(love.graphics.newFont, "assets/fonts/PlainPixel-Regular.ttf", size)
    if not ok then f = love.graphics.newFont(size) else pixelSize[f] = size end
    f:setFilter("nearest", "nearest")
    fontCache[key] = f
  end
  return fontCache[key]
end

function UI.sans(size)
  local key = "s" .. size
  if not fontCache[key] then fontCache[key] = love.graphics.newFont(size) end
  return fontCache[key]
end

function UI.setColor(c, a)
  love.graphics.setColor(c[1], c[2], c[3], a or c[4] or 1)
end

-- Text centred in a box, squeezed sideways if it's too wide. A label with
-- "\n" in it ("Update\nFrontend") is drawn as stacked, centred lines; with
-- the pixel font the lines sit close together (Plain Pixel's own line height
-- is almost two letters tall).
function UI.textCentered(text, font, x, y, w, h, color)
  text = UI.safe(text)
  love.graphics.setFont(font)
  UI.setColor(color or UI.colors.text)
  if not text:find("\n", 1, true) then
    local tw, th = font:getWidth(text), font:getHeight()
    local sx = 1
    if tw > w - 16 and tw > 0 then sx = (w - 16) / tw end
    love.graphics.print(text, math.floor(x + (w - tw * sx) / 2), math.floor(y + (h - th) / 2), 0, sx, 1)
    return
  end
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  local size = pixelSize[font]
  local step, inkTop, inkH
  if size then
    step = math.floor(size * 0.92 + 0.5)            -- baseline to baseline
    local cap = math.floor(size * 0.733 + 0.5)       -- capital letter height
    inkTop = math.floor(font:getAscent() - cap + 0.5) -- empty space above capitals
    inkH = step * (#lines - 1) + cap
  else
    step, inkTop = font:getHeight(), 0
    inkH = step * #lines
  end
  local top = math.floor(y + (h - inkH) / 2) - inkTop
  local widest = 0
  for _, line in ipairs(lines) do widest = math.max(widest, font:getWidth(line)) end
  local sx = 1
  if widest > w - 16 and widest > 0 then sx = (w - 16) / widest end
  for i, line in ipairs(lines) do
    local lw = font:getWidth(line) * sx
    love.graphics.print(line, math.floor(x + (w - lw) / 2), top + (i - 1) * step, 0, sx, 1)
  end
end

-- Text left-aligned on one line, cut with "..." when too wide.
function UI.textClip(text, font, x, y, w, color)
  text = UI.safe(text)
  love.graphics.setFont(font)
  if font:getWidth(text) > w then
    while (utf8.len(text) or 0) > 1 and font:getWidth(text .. "...") > w do
      text = UI.dropLast(text)
    end
    text = text .. "..."
  end
  UI.setColor(color or UI.colors.white)
  love.graphics.print(text, math.floor(x), math.floor(y))
end

-- The rounded, outlined buttons from the mock-ups.
function UI.button(item, focused)
  local x, y, w, h = item.x, item.y, item.w, item.h
  local fill = item.fill or UI.colors.tab
  local edge = item.edge or UI.colors.red
  local alpha = item.disabled and 0.35 or 1
  love.graphics.setLineWidth(4)
  UI.setColor(fill, alpha)
  love.graphics.rectangle("fill", x, y, w, h, 10, 10)
  UI.setColor(edge, alpha)
  love.graphics.rectangle("line", x, y, w, h, 10, 10)
  local tc = item.textColor or UI.colors.text
  UI.textCentered(item.label, item.font or UI.pixel(33), x, y, w, h,
    { tc[1], tc[2], tc[3], alpha })
  if focused then UI.focusRing(item) end
end

function UI.focusRing(item, pad)
  pad = pad or 6
  local t = love.timer.getTime()
  local pulse = 0.65 + 0.35 * math.sin(t * 6)
  love.graphics.setLineWidth(5)
  UI.setColor(UI.colors.focus, pulse)
  love.graphics.rectangle("line", item.x - pad, item.y - pad, item.w + pad * 2,
    item.h + pad * 2, 14, 14)
  love.graphics.setLineWidth(1)
end

-- An image fitted inside a box without stretching.
function UI.imageContain(img, x, y, w, h)
  local iw, ih = img:getDimensions()
  local s = math.min(w / iw, h / ih)
  local dw, dh = iw * s, ih * s
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(img, x + (w - dw) / 2, y + (h - dh) / 2, 0, s, s)
end

-- A dark panel, used by menus and the Mods tab.
function UI.panel(x, y, w, h)
  UI.setColor(UI.colors.panel, 0.98)
  love.graphics.rectangle("fill", x, y, w, h, 12, 12)
  love.graphics.setLineWidth(2)
  UI.setColor(UI.colors.panelEdge)
  love.graphics.rectangle("line", x, y, w, h, 12, 12)
  love.graphics.setLineWidth(1)
end

-- Wrap text into lines that fit a width.
function UI.wrap(font, text, width)
  local _, lines = font:getWrap(UI.safe(text), width)
  return lines
end

---------------------------------------------------------------------------
-- Focus movement between the items on screen (arrow keys / D-pad).
-- Picks the nearest item in the pressed direction, favouring items that
-- line up with the current one.
---------------------------------------------------------------------------
function UI.findItem(items, id)
  for _, it in ipairs(items) do if it.id == id then return it end end
  return nil
end

-- navSkip: can be tapped (the scroll arrows) but D-pad focus never lands on it.
-- stripHidden: scrolled out of view; focus reaches it only along its own row.
function UI.firstFocusable(items)
  for _, it in ipairs(items) do
    if not it.noFocus and not it.navSkip and not it.stripHidden then return it end
  end
  return nil
end

function UI.moveFocus(items, curId, dx, dy)
  local cur = UI.findItem(items, curId)
  if not cur or cur.noFocus then
    local first = UI.firstFocusable(items)
    return first and first.id or nil
  end
  local cx, cy = cur.x + cur.w / 2, cur.y + cur.h / 2
  local best, bestScore
  for _, it in ipairs(items) do
    if it ~= cur and not it.noFocus and not it.navSkip and not it.stripHidden then
      local ix, iy = it.x + it.w / 2, it.y + it.h / 2
      local primary, secondary
      if dx ~= 0 then
        primary = (ix - cx) * dx
        -- overlap on the other axis counts as perfectly lined up
        local overlap = math.min(cur.y + cur.h, it.y + it.h) - math.max(cur.y, it.y)
        secondary = overlap > 0 and 0 or math.abs(iy - cy)
      else
        primary = (iy - cy) * dy
        local overlap = math.min(cur.x + cur.w, it.x + it.w) - math.max(cur.x, it.x)
        secondary = overlap > 0 and math.abs(ix - cx) * 0.2 or math.abs(ix - cx)
      end
      if primary > 4 then
        local score = primary + secondary * 2.5
        if not bestScore or score < bestScore then best, bestScore = it, score end
      end
    end
  end
  return best and best.id or curId
end

function UI.hit(items, mx, my)
  for i = #items, 1, -1 do
    local it = items[i]
    if not it.noFocus and mx >= it.x and mx <= it.x + it.w and my >= it.y and my <= it.y + it.h then
      local c = it.clip
      if not c or (mx >= c[1] and mx <= c[1] + c[3] and my >= c[2] and my <= c[2] + c[4]) then
        return it
      end
    end
  end
  return nil
end

return UI
