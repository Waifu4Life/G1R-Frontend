function love.conf(t)
  t.identity = "g1r-frontend"
  -- Written for 11.5; it only uses features LOVE 12 still has, so say 12.0
  -- there and skip the "made for a different version" warning.
  t.version = (tonumber(love._version_major) or 11) >= 12 and "12.0" or "11.5"
  -- read, not require: main.lua may still swap in a newer fe/version.lua
  local ok, text = pcall(love.filesystem.read, "fe/version.lua")
  local version = ok and type(text) == "string" and text:match('"([%d%.]+)"') or ""
  t.window.title = "G1R Frontend " .. version
  t.window.width = 1280
  t.window.height = 720
  t.window.minwidth = 640
  t.window.minheight = 360
  t.window.resizable = true
  t.window.highdpi = true
  t.modules.physics = false
  t.modules.video = false
end
