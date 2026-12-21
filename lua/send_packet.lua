-- Sends this player's state to the local helper and draws the other player.
-- Also shares this player's screen during battles and shows the other player's battle.
-- Launched by launch.exe with: --lua=<this file> --socket_ip=127.0.0.1 --socket_port=<tcp_port>
local PROFILE_FILE = "profile_pokemon_black_eu.lua"
local SEND_EVERY = 4        -- frames between position sends
local SETTLE_SAMPLES = 2    -- samples held back after a matrix change
local CAP_EVERY = 4         -- frames between screenshots while in a battle
local CACHE_EVERY = 2       -- frames between image cache clears while the mirror is shown

local function script_dir()
  local ok, info = pcall(debug.getinfo, 1, "S")
  if ok and info and info.source then
    return info.source:gsub("^@", ""):match("^(.*[/\\])") or ""
  end
  return ""
end

local DIR = script_dir()
local P = dofile(DIR .. PROFILE_FILE)
assert(P.battle and P.menu, "add the battle and menu entries to the profile")
local SPR = P.sprite
local SPR_PATH = DIR .. SPR.file
local CAP_FILE = DIR .. "cap.png"
local TOP_FILE = DIR .. "peer_top.jpg"
local BOT_FILE = DIR .. "peer_bottom.jpg"
local function u16(a) return memory.read_u16_le(a - P.base, P.domain) end
local function u8(a) return memory.read_u8(a - P.base, P.domain) end

comm.socketServerSetTimeout(2000)  -- unit unverified

-- Reply is "none" or "name|matrix|x|y|xfrac|yfrac|dir|age_ms"
local function parse_other(r)
  if not r or r == "none" then return nil end
  local f = {}
  for part in string.gmatch(r, "[^|]+") do f[#f + 1] = part end
  if #f < 8 then return nil end
  return {
    name = f[1], matrix = tonumber(f[2]),
    x = tonumber(f[3]), y = tonumber(f[4]),
    xf = tonumber(f[5]), yf = tonumber(f[6]),
    dir = tonumber(f[7]), age = tonumber(f[8]),
  }
end

local remote = nil           -- last received state, nil = no peer
local last_matrix, settle = nil, 0
local failed = false

-- smoothed position of the remote player (tiles)
local shown = nil

local function on_packet()
  if not remote then shown = nil; return end
  local tx = remote.x + remote.xf / 65536
  local ty = remote.y + remote.yf / 65536
  if not shown
     or shown.matrix ~= remote.matrix
     or math.abs(tx - shown.x) > P.snap_dist
     or math.abs(ty - shown.y) > P.snap_dist then
    shown = { x = tx, y = ty, matrix = remote.matrix }   -- snap
  end
  shown.tx, shown.ty = tx, ty
end

local function step_shown()
  if not shown then return end
  shown.x = shown.x + (shown.tx - shown.x) * P.smooth
  shown.y = shown.y + (shown.ty - shown.y) * P.smooth
end

-- camera with a velocity-based correction (RAM value runs ahead of the picture)
local hist = {}
local HIST_N = 4

local function cam_estimate()
  local cx = u16(P.cam_x_tile) + u16(P.cam_x_frac) / 65536
  local cy = u16(P.cam_y_tile) + u16(P.cam_y_frac) / 65536
  local last = hist[#hist]
  if last and (math.abs(cx - last.x) > 2 or math.abs(cy - last.y) > 2) then
    hist = {}   -- camera jumped (map change): forget old motion
  end
  hist[#hist + 1] = { x = cx, y = cy }
  if #hist > HIST_N + 1 then table.remove(hist, 1) end
  local n = #hist - 1
  local vx, vy = 0, 0
  if n > 0 then
    vx = (cx - hist[1].x) / n
    vy = (cy - hist[1].y) / n
  end
  return cx + vx * P.cam_lag, cy + vy * P.cam_lag
end

-- fallback marker if the sprite cannot be drawn
local function draw_arrow(sx, sy, dir)
  local v = P.dir_vec[dir]
  if not v then return end
  local vx, vy = v[1], v[2]
  local L = P.arrow_len
  local tx, ty = sx + vx * L, sy + vy * L
  local col = 0xFFFFFFFF
  gui.drawLine(sx, sy, tx, ty, col)
  local px, py = -vy, vx
  gui.drawLine(tx, ty, tx - vx * 3 + px * 3, ty - vy * 3 + py * 3, col)
  gui.drawLine(tx, ty, tx - vx * 3 - px * 3, ty - vy * 3 - py * 3, col)
end

-- walk/run animation state from the smoothed position
local motion = { v = 0, phase = 0, px = nil, py = nil }

local function update_motion()
  if not shown then motion.px = nil; motion.v = 0; return end
  if motion.px then
    local ddx, ddy = shown.x - motion.px, shown.y - motion.py
    local dist = math.sqrt(ddx * ddx + ddy * ddy)
    if dist > 2 then dist = 0 end   -- snap or teleport, not movement
    motion.v = motion.v * 0.8 + dist * 0.2
    motion.phase = motion.phase + dist
  end
  motion.px, motion.py = shown.x, shown.y
end

local warned = false

local function draw_sprite(sx, sy, d)
  local row = SPR.row[remote.dir]
  if not row then return false end
  local col = SPR.idle
  if motion.v > 0.015 then
    local set = (motion.v > SPR.run_speed) and SPR.run or SPR.walk
    col = set[math.floor(motion.phase / SPR.stride) % #set + 1]
  end
  local sc = SPR.scale / d
  local dw, dh = SPR.cell_w * sc, SPR.cell_h * sc
  local dx = math.floor(sx + SPR.off_x - dw / 2 + 0.5)
  local dy = math.floor(sy + SPR.off_y - dh + 0.5)
  local ok = pcall(gui.drawImageRegion, SPR_PATH,
    col * SPR.cell_w, row * SPR.cell_h, SPR.cell_w, SPR.cell_h,
    dx, dy, math.floor(dw + 0.5), math.floor(dh + 0.5))
  if not ok and not warned then
    console.log("sprite draw failed, using dot: " .. SPR_PATH)
    warned = true
  end
  return ok, dy
end

local function hidden()
  for _, h in ipairs(P.hide) do
    local v = u8(h.addr)
    if h.eq then
      if v == h.eq then return true end
    elseif v >= h.min and v <= h.max then
      return true
    end
  end
  return false
end

local function draw_remote()
  local cx, cy = cam_estimate()          -- every frame, keeps the history current
  if not remote or not shown then return end
  step_shown()
  update_motion()
  if hidden() then return end
  if remote.matrix ~= u16(P.matrix) then return end

  local dx = shown.x - cx
  local dy = shown.y - cy
  local d = 1 - P.persp_b * dy
  if d < 0.2 then return end
  local sx = math.floor(P.screen_x + P.center_x + P.persp_ax * dx / d + 0.5)
  local sy = math.floor(P.screen_y + P.center_y + P.persp_ay * dy / d + 0.5)
  if sx < P.screen_x or sx > P.screen_x + P.screen_w - 1 then return end
  if sy < P.screen_y or sy > P.screen_y + P.screen_h - 1 then return end

  local ok, top = draw_sprite(sx, sy, d)
  if not ok then
    gui.drawEllipse(sx - 4, sy - 4, 8, 8, 0xFF000000, 0xFFFF3030)
    draw_arrow(sx, sy, remote.dir)
    top = sy - 12
  end
  gui.drawString(sx - 8, top - 12, remote.name, 0xFFFFFFFF, 0xC0000000)
end

-- ------------------------------------------------------------ battle viewer
local function flag_on(h)
  local v = u8(h.addr)
  if h.eq then return v == h.eq end
  return v >= h.min and v <= h.max
end

local HAS_IO = io ~= nil and io.open ~= nil
local function exists(path)
  if not HAS_IO then return true end   -- cannot check, so just try to draw
  local ok, f = pcall(io.open, path, "rb")
  if ok and f then
    f:close()
    return true
  end
  return false
end

pcall(client.setscreenshotosd, false)
pcall(client.displaymessages, false)

local okgc, GC = pcall(function() return luanet.import_type("System.GC") end)
if not okgc then GC = nil end

local start = emu.framecount()
local view_on, show_top = true, true     -- V toggles the viewer, B switches top/bottom
local was_v, was_b = false, false
local mirror_active = false
local last_cap = -1000
local my_battle = false

while true do
  local n = emu.framecount()
  local k = input.get()
  if k["V"] and not was_v then view_on = not view_on end
  if k["B"] and not was_b then show_top = not show_top end
  was_v, was_b = k["V"], k["B"]

  if not flag_on(P.battle) then
    my_battle = false
  elseif not P.battle_start or flag_on(P.battle_start) then
    my_battle = true   -- stays on until the battle flag drops
  end
  
  local my_menu = flag_on(P.menu)

  if not failed and n % SEND_EVERY == 0 then
    local ok, err = pcall(function()
      local matrix = u16(P.matrix)
      if last_matrix ~= nil and matrix ~= last_matrix then settle = SETTLE_SAMPLES end
      last_matrix = matrix
      if settle > 0 then
        settle = settle - 1
        return
      end
      local msg = string.format("%d|%d|%d|%d|%d|%d",
        matrix, u16(P.x_tile), u16(P.y_tile),
        u16(P.x_frac), u16(P.y_frac), u16(P.facing) // 16384)
      comm.socketServerSend(msg)
      remote = parse_other(comm.socketServerResponse())
      on_packet()
    end)
    if not ok then
      console.log("send error: " .. tostring(err))
      failed = true
    end
  end

  -- share this player's screen while in a battle (the helper sends cap.png)
  if my_battle and n % CAP_EVERY == 0 then
    client.screenshot(CAP_FILE)
    last_cap = n
  end
  if mirror_active and n % CACHE_EVERY == 0 then gui.clearImageCache() end
  if GC and n % 60 == 0 and n - last_cap < 180 then pcall(function() GC.Collect() end) end

  gui.clearGraphics()   -- required: without it a stale sprite stays on screen
  local okd, errd = pcall(draw_remote)
  if not okd then console.log("draw error: " .. tostring(errd)); remote = nil; shown = nil end

  -- the other player's battle on this player's bottom screen
  mirror_active = false
  if n - start > 90 and not my_menu and not my_battle then
    local pic = show_top and TOP_FILE or BOT_FILE
    if view_on and exists(pic) then
      local ok = pcall(gui.drawImageRegion, pic, 0, 0, 256, 192, 256, 0, 256, 192)
      if ok then
        mirror_active = true
        gui.drawString(258, 2, show_top and "peer top" or "peer bottom", 0xFFFFFFFF, 0xC0000000)
      end
    end
    if not mirror_active then
      gui.drawString(258, 178, view_on and "Battle viewer: ON" or "Battle viewer: OFF",
        0xFFFFFFFF, 0xC0000000)
    end
  end
  emu.frameadvance()
end