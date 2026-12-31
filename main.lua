-- G1R Frontend: a launcher for Gen1 Recomp.
--
-- Controls
--   Keyboard: arrows move, Enter picks, Esc goes back, Page Up / Page Down
--             step through the tabs.
--   Gamepad:  D-pad or left stick moves, A picks, B goes back, LB / RB step
--             through the tabs.
--   Mouse:    point and click, wheel scrolls, right-click goes back.
--   Drop a picture on a game to use it as its art, or a mod .zip on the
--   window to install it.

---------------------------------------------------------------------------
-- Self-update boot (see fe/selfupdate.lua)
-- A newer build fetched by "Update Frontend" lives in the save folder as
-- updates/G1R-Frontend-<version>.love, named in updates/current.txt. When it
-- is newer than this file, it is mounted over this one and its main.lua runs
-- instead. A build that didn't finish starting last time (updates/starting.txt
-- still names it) is set aside and this built-in build runs.
-- Only love.filesystem is used here: nothing of the frontend is loaded yet.
---------------------------------------------------------------------------
if not FE_BOOTED then
  FE_BOOTED = "builtin"
  local fs = love.filesystem
  local function parts(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    return a and { tonumber(a), tonumber(b), tonumber(c) or 0 } or nil
  end
  local function newer(x, y)
    local a, b = parts(x), parts(y)
    if not a then return false end
    if not b then return true end
    for i = 1, 3 do
      if a[i] ~= b[i] then return a[i] > b[i] end
    end
    return false
  end
  local function versionHere()
    local text = fs.getInfo("fe/version.lua") and fs.read("fe/version.lua")
    return text and text:match('"([%d%.]+)"') or nil
  end
  local function setAside(file)
    pcall(fs.write, "updates/failed.txt", tostring(file))
    pcall(fs.remove, "updates/current.txt")
    pcall(fs.remove, "updates/starting.txt")
  end
  local ok, err = pcall(function()
    local cur = fs.getInfo("updates/current.txt") and fs.read("updates/current.txt")
    local version, file = tostring(cur or ""):match("^%s*([%d%.]+)%s*|%s*(%S+)")
    if not (version and file and fs.getInfo(file)) then return end
    -- the built-in build is the newer one (copied over by hand): use it
    if not newer(version, versionHere()) then return end
    local last = fs.getInfo("updates/starting.txt") and fs.read("updates/starting.txt")
    if last and last:match("^%s*(.-)%s*$") == file then setAside(file) return end
    if not fs.mount(file, "", false) then return end
    if versionHere() ~= version or not fs.getInfo("main.lua") then
      fs.unmount(file)
      return
    end
    for name in pairs(package.loaded) do
      if name:match("^fe%.") then package.loaded[name] = nil end
    end
    local chunk = fs.load("main.lua")
    fs.write("updates/starting.txt", file)
    FE_BOOTED = file
    chunk()
  end)
  if FE_BOOTED ~= "builtin" then
    if ok then return end
    -- the newer build broke while loading: back to this one
    pcall(fs.unmount, FE_BOOTED)
    setAside(FE_BOOTED)
    FE_BOOT_ERROR = tostring(err)
    FE_BOOTED = "builtin"
    for name in pairs(package.loaded) do
      if name:match("^fe%.") then package.loaded[name] = nil end
    end
  end
end

local UI = require("fe.ui")
local FS = require("fe.nativefs")
local R = require("fe.recomp")
local O = require("fe.overlays")
local Config = require("fe.config")
local Main = require("fe.mainscreen")

local App = {}
local stack = {}
local canvas
local view = { scale = 1, ox = 0, oy = 0 }
local items = {}
local toast = { text = nil, time = 0 }
local busyText
local lastMouse = { x = -1, y = -1 }
local windowSaveTimer = 0
local touch = nil   -- the finger being followed (see "Touch screens" below)

---------------------------------------------------------------------------
-- Screen stack (main screen at the bottom, pop-ups above it)
---------------------------------------------------------------------------
local function top() return stack[#stack] end

function App.push(screen)
  stack[#stack + 1] = screen
  screen.focus = nil
end

function App.pop()
  if #stack > 1 then table.remove(stack) end
end

function App.setFocus(id) top().focus = id end

function App.toScreen(x, y, w, h) return x, y, w, h end   -- scissor works in canvas pixels

function App.toast(text)
  toast.text, toast.time = text, 3
end

function App.busy(text) busyText = text end

-- Network jobs run on the helper thread; cb(result) runs when it answers.
local pending, nextId = {}, 0
function App.request(job, cb)
  nextId = nextId + 1
  job.id = nextId
  pending[nextId] = cb
  App.updateIn:push(job)
end

-- A long task with a :step() method (ID Sync). Runs a little each frame
-- behind a busy screen; done(ok, job, err) when it finishes.
local runningJob
function App.runJob(title, job, done)
  runningJob = { title = title, job = job, done = done }
  busyText = title
end

---------------------------------------------------------------------------
-- Window: fullscreen or a normal window, remembered between sessions
---------------------------------------------------------------------------
local function rememberWindow()
  if love.window.getFullscreen() then return end
  local w, h = love.window.getMode()
  local x, y, display = love.window.getPosition()
  local maximized = love.window.isMaximized and love.window.isMaximized() or false
  local cur = Config.data.window or {}
  if maximized then
    -- keep the size it had before it was maximized
    cur.maximized = true
  else
    cur = { w = w, h = h, x = x, y = y, display = display, maximized = false }
  end
  Config.data.window = cur
end

-- Back to a normal window: the remembered size and place, or (first time)
-- three quarters of the screen, centred. LOVE keeps a fullscreen window's
-- size when fullscreen is switched off, so the size is always set here.
local function restoreWindow()
  local win = Config.data.window
  local display = type(win) == "table" and tonumber(win.display) or 1
  local dw, dh = love.window.getDesktopDimensions(display)
  local w, h, x, y
  if type(win) == "table" and tonumber(win.w) and tonumber(win.h)
      and win.w < dw and win.h < dh then
    w, h, x, y = win.w, win.h, win.x, win.y
  else
    w, h = math.floor(dw * 0.75), math.floor(dh * 0.75)
    x, y = math.floor((dw - w) / 2), math.floor((dh - h) / 2)
  end
  local flags = { fullscreen = false, borderless = false, resizable = true,
    minwidth = 640, minheight = 360, highdpi = true, display = display, x = x, y = y }
  local ok = pcall(love.window.setMode, w, h, flags)
  if not ok then pcall(love.window.updateMode, w, h, flags) end
  if type(win) == "table" and win.maximized and love.window.maximize then pcall(love.window.maximize) end
end

function App.setFullscreen(full)
  -- a phone has no window to go back to, and remaking it would reset rotation
  if UI.mobile then return end
  if full == love.window.getFullscreen() then return end
  if full then
    rememberWindow()
    love.window.setFullscreen(true, "desktop")
  else
    restoreWindow()
  end
  Config.data.fullscreen = full
  Config.save()
end

function App.toggleFullscreen() App.setFullscreen(not love.window.getFullscreen()) end

function App.message(title, text, buttons)
  App.push(O.message(title, text, buttons))
end

local function useFolder(dir)
  R.setup(dir)
  if not R.exe then
    App.message("Gen1 Recomp not found",
      "That folder doesn't have the Gen1 Recomp program in it. Pick the folder that holds gen1recomp"
      .. (FS.windows and ".exe." or "."), {
      { label = "Try again", onPress = function() App.askFolder() end },
      { label = "Back" },
    })
    R.root = nil
    return
  end
  Config.set("recompDir", dir)
  pcall(R.installCompanion)
  Main.refreshAll()
  App.toast("Gen1 Recomp found" .. (R.portable and " (portable)" or ""))
end

function App.askFolder()
  App.message("Where is Gen1 Recomp?",
    "Pick the folder that holds the Gen1 Recomp program. The frontend remembers it.", {
    { label = "Find folder", fill = UI.colors.green, onPress = function()
      App.push(O.fileBrowser({ title = "Gen1 Recomp folder", folders = true,
        start = Config.data.recompDir,
        hint = "Open the folder with Gen1 Recomp in it, then press \"Use this folder\".",
        onPick = useFolder }))
    end },
    { label = "Later" },
  })
end

O.app = App

---------------------------------------------------------------------------
-- Finding Gen1 Recomp on start-up
---------------------------------------------------------------------------
local function autoDetect()
  local candidates = {}
  if Config.data.recompDir then candidates[#candidates + 1] = Config.data.recompDir end
  local base = love.filesystem.getSourceBaseDirectory and love.filesystem.getSourceBaseDirectory()
  if base then
    base = FS.norm(base)
    candidates[#candidates + 1] = base
    local par = FS.parent(base)
    if par then candidates[#candidates + 1] = par end
  end
  local src = love.filesystem.getSource and love.filesystem.getSource()
  if src then candidates[#candidates + 1] = FS.norm(src) end
  for _, dir in ipairs(candidates) do
    if R.findExe(dir) then
      R.setup(dir)
      if Config.data.recompDir ~= dir then Config.set("recompDir", dir) end
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- LOVE callbacks
---------------------------------------------------------------------------
function love.load()
  love.graphics.setDefaultFilter("linear", "linear")
  love.keyboard.setKeyRepeat(true)
  -- on a phone the canvas is made once the screen's shape is known (computeView)
  if not UI.mobile then canvas = love.graphics.newCanvas(UI.W, UI.H) end
  Config.load()
  -- open the way it was left: fullscreen, or a window at its old size and place
  if Config.data.fullscreen == false and not UI.mobile then
    restoreWindow()
  else
    pcall(love.window.setFullscreen, true, "desktop")
  end
  local found = autoDetect()
  if found then pcall(R.installCompanion) end
  Main.init(App)
  stack = { Main }
  App.updateIn = love.thread.getChannel("fe_update_in")
  App.updateOut = love.thread.getChannel("fe_update_out")
  -- channels outlive a restart: drop anything left from before it
  App.updateIn:clear()
  App.updateOut:clear()
  local thread = love.thread.newThread("fe/update_worker.lua")
  thread:start()
  App.thread = thread
  if not found then App.askFolder() end
  App.VERSION = require("fe.version")
  pcall(love.window.setTitle, "G1R Frontend " .. tostring(App.VERSION))
  if FE_BOOT_ERROR then
    App.message("Update Frontend", "The downloaded build didn't start, so the frontend "
      .. "went back to build " .. tostring(App.VERSION) .. ".\n\n" .. FE_BOOT_ERROR)
    FE_BOOT_ERROR = nil
  end
end

-- A canvas for the current shape. Its sharpness is capped so a tall phone
-- screen can't go over the GPU's texture limit or use much more memory than
-- the 1920x1080 canvas does on the same phone.
local function makeMobileCanvas()
  if canvas then canvas:release() end
  local dpi = love.graphics.getDPIScale()
  local limit = love.graphics.getSystemLimits().texturesize
  dpi = math.min(dpi, limit / math.max(UI.W, UI.H), math.sqrt(20000000 / (UI.W * UI.H)))
  canvas = love.graphics.newCanvas(UI.W, UI.H, { dpiscale = dpi })
end

local function computeView()
  local x, y = 0, 0
  local w, h = love.graphics.getDimensions()
  if UI.mobile then
    -- stay clear of camera cut-outs and rounded corners
    local ok, sx, sy, sw, sh = pcall(love.window.getSafeArea)
    if ok and sw and sh and sw > 0 and sh > 0 then x, y, w, h = sx, sy, sw, sh end
    if UI.fit(w, h) or not canvas then
      makeMobileCanvas()
      touch = nil      -- a rotation ends whatever the finger was doing
      Main.layoutChanged()
    end
  end
  local s = math.min(w / UI.W, h / UI.H)
  view.scale = s
  view.ox = x + math.floor((w - UI.W * s) / 2)
  view.oy = y + math.floor((h - UI.H * s) / 2)
end

local function toDesign(x, y)
  return (x - view.ox) / view.scale, (y - view.oy) / view.scale
end

local function rebuild()
  local screen = top()
  items = screen:build() or {}
  if not screen.focus or not UI.findItem(items, screen.focus) then
    local id = screen.defaultFocus and screen:defaultFocus()
    if not (id and UI.findItem(items, id)) then
      local first = UI.firstFocusable(items)
      id = first and first.id or nil
    end
    screen.focus = id
  end
end

local function focusItem() return UI.findItem(items, top().focus) end

local function press(item)
  if not item then return end
  -- picking anything outside an open Menu closes it
  if #stack == 1 and Main.menuOpen and item.kind ~= "dd" and item.kind ~= "menu" then
    Main.menuOpen = nil
  end
  if item.disabled then
    if item.onPress then item.onPress() end   -- lets disabled buttons explain themselves
    return
  end
  if item.onPress then item.onPress() end
end

local function navigate(dx, dy, source)
  if busyText then return end
  local screen = top()
  if screen.nav and screen:nav(dx, dy) then return end
  rebuild()
  local id = UI.moveFocus(items, screen.focus, dx, dy)
  if id ~= screen.focus then
    screen.focus = id
    local it = UI.findItem(items, id)
    if it and screen.onFocus then screen:onFocus(it, source or "keys") end
  end
end

local function accept()
  if busyText then return end
  rebuild()
  press(focusItem())
end

local function back()
  if busyText then return end
  local screen = top()
  if screen.back then screen:back() end
end

local function stepTab(dir)
  if busyText then return end
  if #stack == 1 and Main.stepTab then Main:stepTab(dir) end
end

-- A downloaded build counts as started once it has run for a few seconds.
local bootSettle = 0
function love.update(dt)
  if FE_BOOTED and FE_BOOTED ~= "builtin" and bootSettle >= 0 then
    bootSettle = bootSettle + dt
    if bootSettle > 3 then
      pcall(love.filesystem.remove, "updates/starting.txt")
      bootSettle = -1
    end
  end
  if toast.time > 0 then toast.time = toast.time - dt end
  if windowSaveTimer > 0 then
    windowSaveTimer = windowSaveTimer - dt
    if windowSaveTimer <= 0 then rememberWindow() Config.save() end
  end
  -- results from the update thread
  local res = App.updateOut and App.updateOut:pop()
  while res do
    local cb = pending[res.id]
    pending[res.id] = nil
    if cb then
      local ok, err = pcall(cb, res)
      if not ok then App.message("Error", tostring(err)) end
    end
    res = App.updateOut:pop()
  end
  if runningJob then
    local rj = runningJob
    local t0 = love.timer.getTime()
    local ok, finished
    repeat
      ok, finished = pcall(rj.job.step, rj.job)
    until not ok or finished or love.timer.getTime() - t0 > 0.03
    local pct = 0
    if ok and rj.job.progress then
      local okP, p = pcall(rj.job.progress, rj.job)
      pct = okP and tonumber(p) or 0
    end
    busyText = ("%s  %d%%"):format(rj.title, math.floor(pct * 100))
    if not ok or finished then
      runningJob = nil
      busyText = nil
      rj.done(ok, rj.job, not ok and finished or nil)
    end
  end
  if App.thread then
    local err = App.thread:getError()
    if err then
      App.thread = nil
      if not runningJob then busyText = nil end
      App.message("Updates", "The update helper stopped: " .. tostring(err))
    end
  end
  -- held D-pad / stick repeat
  App.pollStick(dt)
  Main:update(dt)
end

function love.draw()
  computeView()
  rebuild()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 1)
  for i, screen in ipairs(stack) do
    if i == #stack then
      screen:draw(items, screen.focus)
    else
      screen:draw(screen:build() or {}, nil)
    end
  end
  if toast.time > 0 and toast.text then
    local font = UI.sans(26)
    local w = math.min(font:getWidth(toast.text) + 60, UI.W - 40)
    local x = (UI.W - w) / 2
    local y = UI.H - (UI.mobile and 250 or 170)   -- phones: above the game dots
    love.graphics.setColor(0.1, 0.1, 0.1, 0.92)
    love.graphics.rectangle("fill", x, y, w, 56, 12, 12)
    UI.textCentered(toast.text, font, x, y, w, 56, UI.colors.white)
  end
  if busyText then
    love.graphics.setColor(0, 0, 0, 0.75)
    love.graphics.rectangle("fill", 0, 0, UI.W, UI.H)
    UI.textCentered(busyText, UI.pixel(44), 0, 0, UI.W, UI.H, UI.colors.white)
  end
  love.graphics.setCanvas()
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(canvas, view.ox, view.oy, 0, view.scale, view.scale)
end

function love.resize()
  computeView()
  windowSaveTimer = 1.5   -- remember the new size once resizing settles
end

function love.quit()
  rememberWindow()
  Config.data.fullscreen = love.window.getFullscreen()
  Config.save()
  return false
end

-- Coming back to the frontend (after playing) re-reads saves and mods.
function love.focus(f)
  if f and #stack >= 1 then Main.refreshAll() end
end

function love.keypressed(key)
  local screen = top()
  if screen.keypressed and screen:keypressed(key) then return end
  if key == "up" then navigate(0, -1)
  elseif key == "down" then navigate(0, 1)
  elseif key == "left" then navigate(-1, 0)
  elseif key == "right" then navigate(1, 0)
  elseif key == "return" or key == "kpenter" then accept()
  elseif key == "escape" then back()
  elseif key == "pageup" then stepTab(-1)
  elseif key == "pagedown" then stepTab(1)
  elseif key == "f5" then Main.refreshAll() App.toast("Refreshed")
  elseif key == "f11" then App.toggleFullscreen()
  end
end

function love.textinput(t)
  local screen = top()
  if screen.textinput then screen:textinput(t) end
end

---------------------------------------------------------------------------
-- Gamepad (XInput layout: A picks, B goes back)
---------------------------------------------------------------------------
local held = { dir = nil, timer = 0 }
local DIRS = { dpup = { 0, -1 }, dpdown = { 0, 1 }, dpleft = { -1, 0 }, dpright = { 1, 0 } }

function love.gamepadpressed(_, button)
  -- the Confirm / Cancel swap only changes the controller
  if Config.data.swapAB then
    if button == "a" then button = "b" elseif button == "b" then button = "a" end
  end
  local d = DIRS[button]
  if d then
    navigate(d[1], d[2])
    held.dir, held.timer, held.src = d, 0.38, button
    return
  end
  if button == "a" then accept()
  elseif button == "b" then back()
  elseif button == "leftshoulder" then stepTab(-1)
  elseif button == "rightshoulder" then stepTab(1)
  end
end

function love.gamepadreleased(_, button)
  if held.src == button then held.dir, held.src = nil, nil end
end

function App.pollStick(dt)
  -- left stick behaves like the D-pad
  local dir
  for _, js in ipairs(love.joystick.getJoysticks()) do
    if js:isGamepad() then
      local x, y = js:getGamepadAxis("leftx"), js:getGamepadAxis("lefty")
      if math.abs(x) > 0.6 or math.abs(y) > 0.6 then
        if math.abs(x) > math.abs(y) then dir = { x > 0 and 1 or -1, 0 }
        else dir = { 0, y > 0 and 1 or -1 } end
      end
    end
  end
  if dir then
    -- held.dir is nil once the stick has been let go (held.src can still
    -- say "stick"), so check it before reading it
    local same = held.src == "stick" and held.dir ~= nil
      and held.dir[1] == dir[1] and held.dir[2] == dir[2]
    if not same then
      navigate(dir[1], dir[2])
      held.dir, held.timer, held.src = dir, 0.38, "stick"
      return
    end
  elseif held.src == "stick" then
    held.dir, held.src = nil, nil
  end
  if held.dir then
    held.timer = held.timer - dt
    if held.timer <= 0 then
      navigate(held.dir[1], held.dir[2])
      held.timer = 0.09
    end
  end
end

---------------------------------------------------------------------------
-- Mouse
---------------------------------------------------------------------------
function love.mousemoved(x, y, _, _, istouch)
  if busyText or istouch then return end
  if math.abs(x - lastMouse.x) < 2 and math.abs(y - lastMouse.y) < 2 then return end
  lastMouse.x, lastMouse.y = x, y
  local mx, my = toDesign(x, y)
  rebuild()
  local it = UI.hit(items, mx, my)
  local screen = top()
  if it and not it.navSkip and it.id ~= screen.focus then
    screen.focus = it.id
    if screen.onFocus then screen:onFocus(it, "mouse") end
  end
end

function love.mousepressed(x, y, button, istouch)
  -- a finger is handled by love.touch* below; skip its mouse twin
  if busyText or istouch then return end
  local mx, my = toDesign(x, y)
  if button == 1 then
    rebuild()
    local it = UI.hit(items, mx, my)
    if it then
      if not it.navSkip then top().focus = it.id end
      press(it)
    end
  elseif button == 2 then
    back()
  end
end

function love.wheelmoved(_, dy)
  local screen = top()
  if screen.wheel then screen:wheel(dy) end
end

---------------------------------------------------------------------------
-- Touch screens: tap = click, drag up/down = scroll, and on the phone layout
-- drag left/right = swipe the games or scroll the top and bottom menus
---------------------------------------------------------------------------
local TAP_SLOP, NOTCH = 16, 80   -- in design pixels

function love.touchpressed(id, x, y)
  if busyText or touch then return end   -- one finger drives
  local mx, my = toDesign(x, y)
  local screen = top()
  touch = { id = id, x = mx, y = my, lastX = mx, lastY = my, moved = false, acc = 0, screen = screen,
            lastT = love.timer.getTime(), vx = 0 }
  rebuild()
  local it = UI.hit(items, mx, my)
  if it and not it.navSkip and it.id ~= screen.focus then
    screen.focus = it.id
    if screen.onFocus then screen:onFocus(it, "mouse") end
  end
end

function love.touchmoved(id, x, y)
  if not touch or touch.id ~= id then return end
  local mx, my = toDesign(x, y)
  if not touch.moved and (math.abs(mx - touch.x) > TAP_SLOP
      or math.abs(my - touch.y) > TAP_SLOP) then
    touch.moved = true
  end
  if not touch.moved then return end
  -- a sideways drag belongs to whatever it started on (games, top or bottom menu)
  if touch.drag == nil then
    local s = top()
    touch.drag = s == touch.screen and s.dragBegin
      and s:dragBegin(touch.x, touch.y, mx - touch.x, my - touch.y) or false
  end
  if touch.drag then
    local now = love.timer.getTime()
    local dx, dt = mx - touch.lastX, now - touch.lastT
    if dt > 0 then touch.vx = touch.vx * 0.4 + (dx / dt) * 0.6 end
    touch.lastX, touch.lastT = mx, now
    touch.screen:dragMove(touch.drag, dx)
    return
  end
  local dy = my - touch.lastY
  touch.lastY = my
  local screen = top()
  if screen ~= touch.screen or not screen.wheel then return end
  if type(screen.scroll) == "number" then
    screen.scroll = screen.scroll - dy
    screen:wheel(0)                 -- clamps
  elseif screen == Main then
    screen:wheel(dy / 120)          -- the Mods list scrolls 120 per notch
  else
    touch.acc = touch.acc + dy
    while touch.acc >= NOTCH do screen:wheel(1) touch.acc = touch.acc - NOTCH end
    while touch.acc <= -NOTCH do screen:wheel(-1) touch.acc = touch.acc + NOTCH end
  end
end

function love.touchreleased(id, x, y)
  if not touch or touch.id ~= id then return end
  local t = touch
  touch = nil
  if t.drag then
    -- a finger that stopped before lifting isn't a flick
    local still = love.timer.getTime() - t.lastT > 0.1
    t.screen:dragEnd(t.drag, still and 0 or t.vx)
    return
  end
  if t.moved or busyText or top() ~= t.screen then return end
  local mx, my = toDesign(x, y)
  rebuild()
  local it = UI.hit(items, mx, my)
  if it then
    if not it.navSkip then
      top().focus = it.id
      if t.screen.afterTap then t.screen:afterTap() end
    end
    press(it)
  end
end

---------------------------------------------------------------------------
-- Drag and drop
---------------------------------------------------------------------------
function love.filedropped(file)
  local path = FS.norm(file:getFilename())
  local ext = FS.ext(path)
  if #stack > 1 then return end
  rebuild()
  local mx, my = toDesign(love.mouse.getPosition())
  local over = UI.hit(items, mx, my) or focusItem()
  if ext == "zip" then
    Main.importModZip(path)
  elseif ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "bmp" or ext == "tga" then
    if over and over.game then Main.setCustomArt(over.game, path)
    else App.toast("Drop the picture on a game to use it as its art.") end
  elseif ext == "sav" or ext == "srm" then
    if over and over.game and not over.game.soon then Main.importSave(over.game, path)
    else App.toast("Drop the save on a game to import it.") end
  end
end
