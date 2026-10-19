-- "Update Frontend": the frontend updating itself from its GitHub releases
-- (Waifu4Life/G1R-Frontend).
--
-- How it works
--   The G1R-Frontend.love you run is never overwritten (Windows won't let a
--   running file be replaced, and the Steam Deck shortcut keeps pointing at
--   it). A newer build is downloaded into the frontend's own save folder:
--     updates/G1R-Frontend-<version>.love   the newer build
--     updates/current.txt                   "<version>|<that file>"
--   On start, main.lua runs that build instead of the built-in one when it is
--   newer. If it fails to start, main.lua goes back to the built-in build by
--   itself (see the top of main.lua).
--
-- What a release needs
--   A tag such as "1.03.0" and one of these attached:
--     G1R-Frontend.love  (or any .love), or
--     a .zip with G1R-Frontend.love inside (like G1R-Frontend-1_03_0.zip).
--   Optional: sha256sums.txt ("<sha256>  <file name>" per line). When it is
--   there, the download must match it.

local S = require("fe.serial")
local R = require("fe.recomp")
local VERSION = require("fe.version")

local SU = {
  VERSION = VERSION,
  REPO = "Waifu4Life/G1R-Frontend",
}
SU.API = "https://api.github.com/repos/" .. SU.REPO .. "/releases/latest"

local fs = love.filesystem
local DIR = "updates"

-- GitHub's release text is Markdown; show it as plain lines.
function SU.cleanNotes(md)
  md = tostring(md or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
  local out = {}
  for line in (md .. "\n"):gmatch("(.-)\n") do
    line = line:gsub("^%s*#+%s*", "")          -- headings
    line = line:gsub("%*%*(.-)%*%*", "%1")      -- bold
    line = line:gsub("__(.-)__", "%1")
    line = line:gsub("`", "")
    line = line:gsub("%[(.-)%]%((.-)%)", "%1")  -- links keep their text
    line = line:gsub("^%s*[%*%+]%s+", "- ")     -- bullets
    out[#out + 1] = line
  end
  -- drop blank lines at the start and end, and runs of blank lines
  local text = table.concat(out, "\n"):gsub("\n\n\n+", "\n\n")
  return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

function SU.parse(body)
  local doc = S.decodeJson(body)
  if type(doc) ~= "table" or not doc.tag_name then
    local msg = type(doc) == "table" and doc.message or nil
    return nil, msg and ("GitHub said: " .. msg) or "GitHub's answer couldn't be read."
  end
  local version = tostring(doc.tag_name):gsub("^[vV]", "")
  local rel = {
    version = version,
    date = tostring(doc.published_at or doc.created_at or ""):match("^(%d+%-%d+%-%d+)") or "",
    notes = SU.cleanNotes(doc.body),
  }
  local loveFile, zip
  for _, a in ipairs(doc.assets or {}) do
    local name = tostring(a.name or "")
    local lower = name:lower()
    if lower == "sha256sums.txt" then
      rel.sumsUrl = a.browser_download_url
    elseif lower:match("%.love$") then
      if not loveFile or lower == "g1r-frontend.love" then loveFile = a end
    elseif lower:match("%.zip$") and lower:find("frontend", 1, true) then
      zip = zip or a
    end
  end
  local asset = loveFile or zip
  if asset then
    rel.assetName = asset.name
    rel.assetUrl = asset.browser_download_url
    rel.zipped = asset == zip
  end
  return rel
end

-- true when the release is newer than the build that is running now
function SU.isNewer(rel)
  return rel and R.compareVersions(rel.version, VERSION) > 0
end

function SU.check(App, done)
  App.request({ cmd = "fetch", url = SU.API }, function(res)
    if not res.ok then done(nil, res.message) return end
    local rel, err = SU.parse(res.body)
    done(rel, err)
  end)
end

---------------------------------------------------------------------------
-- Installing a downloaded release
---------------------------------------------------------------------------
local function findLove(dir)
  for _, name in ipairs(fs.getDirectoryItems(dir)) do
    local path = dir .. "/" .. name
    local info = fs.getInfo(path)
    if info and info.type == "file" and name:lower():match("%.love$") then return path end
    if info and info.type == "directory" then
      local found = findLove(path)
      if found then return found end
    end
  end
  return nil
end

-- the version a .love says it is, without running it
local function versionOf(file)
  local point = "fe_check"
  if not fs.mount(file, point) then return nil, "The downloaded file isn't a frontend build." end
  local ok = fs.getInfo(point .. "/main.lua") ~= nil
  local text = fs.getInfo(point .. "/fe/version.lua") and fs.read(point .. "/fe/version.lua")
  fs.unmount(file)
  if not ok then return nil, "The downloaded file isn't a frontend build." end
  local v = text and text:match('"([%d%.]+)"')
  if not v then
    return nil, "That build can't update itself (it's older than 1.03.0), so it wasn't installed."
  end
  return v
end

-- Turns the download into updates/G1R-Frontend-<version>.love and points
-- current.txt at it. Returns true, or nil and a message.
local function install(rel)
  local downloaded = DIR .. "/" .. rel.assetName
  local target = DIR .. "/G1R-Frontend-" .. rel.version .. ".love"
  local data
  if rel.zipped then
    local point = "fe_unpack"
    if not fs.mount(downloaded, point) then
      fs.remove(downloaded)
      return nil, "The downloaded zip couldn't be opened."
    end
    local inner = findLove(point)
    data = inner and fs.read(inner)
    fs.unmount(downloaded)
    fs.remove(downloaded)
    if not data then return nil, "The release zip has no G1R-Frontend.love inside." end
  else
    data = fs.read(downloaded)
    if downloaded ~= target then fs.remove(downloaded) end
    if not data then return nil, "The download couldn't be read back." end
  end
  if not fs.write(target, data) then return nil, "Couldn't save the new build." end
  local v, err = versionOf(target)
  if not v then fs.remove(target) return nil, err end
  if R.compareVersions(v, VERSION) <= 0 then
    fs.remove(target)
    return nil, ("The release says %s, but the file inside is %s, which isn't newer."):format(rel.version, v)
  end
  if v ~= rel.version then
    -- trust the file over the tag
    local fixed = DIR .. "/G1R-Frontend-" .. v .. ".love"
    if fixed ~= target then
      fs.write(fixed, data)
      fs.remove(target)
      target = fixed
    end
  end
  -- keep only the new build
  for _, name in ipairs(fs.getDirectoryItems(DIR)) do
    local path = DIR .. "/" .. name
    if path ~= target and name:match("^G1R%-Frontend%-.+%.love$") then fs.remove(path) end
  end
  fs.remove(DIR .. "/failed.txt")
  fs.remove(DIR .. "/starting.txt")
  if not fs.write(DIR .. "/current.txt", v .. "|" .. target) then
    return nil, "Couldn't save which build to start."
  end
  return true
end

-- Download, install, then restart into the new build.
function SU.update(App, rel)
  if not (rel and rel.assetUrl) then
    App.message("Update Frontend", ("Build %s is on GitHub, but it has no G1R-Frontend.love "
      .. "or frontend .zip attached, so there's nothing to download."):format(tostring(rel and rel.version)))
    return
  end
  if not fs.createDirectory(DIR) then
    App.message("Update Frontend", "Couldn't make the updates folder.")
    return
  end
  local path = fs.getSaveDirectory() .. "/" .. DIR .. "/" .. rel.assetName
  App.busy("Downloading build " .. rel.version .. "...")
  App.request({ cmd = "download", url = rel.assetUrl, path = path,
    sumsUrl = rel.sumsUrl, name = rel.sumsUrl and rel.assetName or nil }, function(r)
    App.busy(nil)
    if not r.ok then App.message("Update failed", r.message) return end
    local ok, err = install(rel)
    if not ok then App.message("Update failed", err) return end
    SU.restart(App)
  end)
end

-- Restarting reloads everything; main.lua then starts the new build.
function SU.restart(App)
  if App.updateIn then App.updateIn:push({ cmd = "stop" }) end
  if App.thread then pcall(App.thread.wait, App.thread) end
  App.thread = nil
  love.event.quit("restart")
end

return SU
