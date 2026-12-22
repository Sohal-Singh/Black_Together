-- Sends this player's state to the local helper and draws the other player.
-- Also shares this player's screen during battles and shows the other player's battle.
-- Chat: T opens a text box, Enter sends, Esc cancels. Text rides on the position packets.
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

-- Reply is "none" or "name|matrix|x|y|xfrac|yfrac|dir[|chat_id|chat_text]|age_ms"
-- (the chat fields are only present while the other player is sending a message)
local function unescape(t)
  return (t:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function parse_other(r)
  if not r or r == "none" then return nil end
  local f = {}
  for part in string.gmatch(r, "[^|]+") do f[#f + 1] = part end
  if #f < 8 then return nil end
  local o = {
    name = f[1], matrix = tonumber(f[2]),
    x = tonumber(f[3]), y = tonumber(f[4]),
    xf = tonumber(f[5]), yf = tonumber(f[6]),
    dir = tonumber(f[7]), age = tonumber(f[#f]),
  }
  if #f >= 10 then
    o.chat_id, o.chat_text = f[8], unescape(f[9])
  end
  return o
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

-- game position (tiles, relative to the camera) -> screen pixels; nil if off the game screen
local function project(tx, ty, cx, cy)
  local dx, dy = tx - cx, ty - cy
  local d = 1 - P.persp_b * dy
  if d < 0.2 then return nil end
  local sx = math.floor(P.screen_x + P.center_x + P.persp_ax * dx / d + 0.5)
  local sy = math.floor(P.screen_y + P.center_y + P.persp_ay * dy / d + 0.5)
  if sx < P.screen_x or sx > P.screen_x + P.screen_w - 1 then return nil end
  if sy < P.screen_y or sy > P.screen_y + P.screen_h - 1 then return nil end
  return sx, sy, d
end

-- ------------------------------------------------------------ chat
local C = P.chat or {}      -- all chat settings live in the profile; these are only fallbacks
local MAX_LEN = C.max_len or 100                   -- characters per message
local OPEN_KEY = (C.open_key or "t"):lower()
local BUBBLE_CHARS = C.bubble_chars or 22          -- wrap width of the bubble above a sprite
local BUBBLE_FRAMES = C.bubble_frames or 360       -- how long a bubble stays (60 frames = 1 s)
local SEND_CHAT_FRAMES = C.send_frames or 90       -- how long a message is attached to the position packets
local LOG_FRAMES = C.log_frames or 600             -- how long log entries stay when the chat box is closed
local LOG_ENTRIES = C.log_entries or 4
local DIM_COLOR = C.dim or 0x66000000
-- text box sizes (tuned with chat_tune.lua)
local CHAR_W, LINE_H = C.char_w or 7.6, C.line_h or 14
local PAD_X, PAD_Y = C.pad_x or 2, C.pad_y or 2
local TEXT_DX, TEXT_DY = C.text_dx or -2, C.text_dy or -2
local FONT_SIZE = C.font_size                       -- nil = BizHawk default
local LOG_CHARS = math.floor((P.screen_w - 8 - 2 * PAD_X) / CHAR_W)
local INPUT_CHARS = math.floor((P.screen_w - 4 - 2 * PAD_X) / CHAR_W)
local INPUT_H = LINE_H + 2 * PAD_Y

local PLAIN = { comma = ",", period = ".", semicolon = ";", apostrophe = "'",
                slash = "/", minus = "-", equals = "=" }          -- slash, minus, equals: names guessed
local SHIFTED = { comma = "<", period = ">", semicolon = ":", apostrophe = "\"",
                  slash = "?", minus = "_", equals = "+" }
local SHIFT_DIGIT = { ["1"] = "!", ["2"] = "@", ["3"] = "#", ["4"] = "$", ["5"] = "%",
                      ["6"] = "^", ["7"] = "&", ["8"] = "*", ["9"] = "(", ["0"] = ")" }
local IGNORE = { left = true, right = true, up = true, down = true, tab = true,
                 ctrl = true, alt = true, capslock = true, numlock = true }

local function to_char(k, shift)
  local l = k:lower()
  if l == "space" then return " " end
  if #k == 1 and k:match("%a") then return shift and k:upper() or k:lower() end
  -- top-row digits: BizHawk's key name (e.g. "Number1" or "D1") is not confirmed, so accept the likely forms
  local d = l:match("^%d$") or l:match("^number(%d)$") or l:match("^d(%d)$")
  if d then return shift and SHIFT_DIGIT[d] or d end
  local kd = l:match("^keypad(%d)$")
  if kd then return kd end
  if shift and SHIFTED[l] then return SHIFTED[l] end
  return PLAIN[l]
end

local function escape(t)   -- "|" separates fields, "%" is the escape character
  return (t:gsub("[%%|]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function wrap(text, width)
  local lines, line = {}, ""
  for w0 in text:gmatch("%S+") do
    local word = w0
    while #word > width do   -- a word longer than a line is split
      if line ~= "" then lines[#lines + 1] = line; line = "" end
      lines[#lines + 1] = word:sub(1, width)
      word = word:sub(width + 1)
    end
    if line == "" then
      line = word
    elseif #line + 1 + #word <= width then
      line = line .. " " .. word
    else
      lines[#lines + 1] = line
      line = word
    end
  end
  if line ~= "" then lines[#lines + 1] = line end
  return lines
end

local chat_open, chat_text = false, ""
local chat_was = {}            -- keys held last frame
local chat_unknown = {}
local out = nil                -- message being sent: { id, text (escaped), untilf }
local chat_counter = 0
local okt, now_t = pcall(os.time)
local chat_base = okt and now_t or 0
local my_bubble, peer_bubble = nil, nil    -- { lines, untilf }
local seen_chat = nil
local log = {}                 -- { lines, frame }

local function add_log(name, text, n)
  log[#log + 1] = { lines = wrap(name .. ": " .. text, LOG_CHARS), frame = n }
  if #log > 20 then table.remove(log, 1) end
end

local function send_chat(n)
  local t = chat_text:match("^%s*(.-)%s*$")
  if t == "" then return end
  chat_counter = chat_counter + 1
  out = { id = tostring(chat_base + chat_counter), text = escape(t), untilf = n + SEND_CHAT_FRAMES }
  my_bubble = { lines = wrap(t, BUBBLE_CHARS), untilf = n + BUBBLE_FRAMES }
  add_log("me", t, n)
end

-- a message from the other player arrives repeatedly; show it once
local function on_chat(n)
  if not remote or not remote.chat_id then return end
  local key = remote.chat_id .. "|" .. remote.chat_text
  if key == seen_chat then return end
  seen_chat = key
  add_log(remote.name, remote.chat_text, n)
  peer_bubble = { lines = wrap(remote.chat_text, BUBBLE_CHARS), untilf = n + BUBBLE_FRAMES }
end

-- keyboard: T opens, Enter sends, Esc cancels. Returns true while the box is open.
local function chat_keys(keys, n)
  local shift = false
  for k, v in pairs(keys) do
    if v and k:lower():find("shift") then shift = true end
  end
  local pressed = {}
  for k, v in pairs(keys) do
    if v and not chat_was[k] then pressed[#pressed + 1] = k end
  end
  chat_was = {}
  for k, v in pairs(keys) do if v then chat_was[k] = true end end

  for _, k in ipairs(pressed) do
    local l = k:lower()
    if not chat_open then
      if l == OPEN_KEY then chat_open, chat_text = true, "" end
    elseif l == "enter" or l == "return" or l == "keypadenter" then
      send_chat(n)
      chat_open = false
    elseif l == "escape" then
      chat_open = false
    elseif l == "backspace" then
      chat_text = chat_text:sub(1, -2)
    else
      local c = to_char(k, shift)
      if c then
        if #chat_text < MAX_LEN then chat_text = chat_text .. c end
      elseif not IGNORE[l] and not l:find("shift") and not l:find("^keypad") and not chat_unknown[k] then
        chat_unknown[k] = true
        console.log("chat: unmapped key " .. k)
      end
    end
  end

  if chat_open then   -- hold every game button off while typing
    local j = joypad.get()
    for k, v in pairs(j) do
      if type(v) == "boolean" then j[k] = false end
    end
    joypad.set(j)
  end
  return chat_open
end

local function box_size(lines)
  local w = 0
  for _, l in ipairs(lines) do if #l > w then w = #l end end
  return math.floor(w * CHAR_W + 2 * PAD_X + 0.5), #lines * LINE_H + 2 * PAD_Y
end

-- Replaces emu.frameadvance(). BizHawk's own hotkeys (e.g. F = Frame Advance) still fire while typing
-- and pause the emulator, and a script waiting in frameadvance would then stall. While the chat is open
-- (and once more after it closes) un-pause and wait for the next frame with emu.yield instead.
local chat_was_open = false
local function next_frame()
  if chat_open or chat_was_open then
    chat_was_open = chat_open
    local f = emu.framecount()
    local guard = 0
    repeat
      client.unpause()
      emu.yield()
      guard = guard + 1
    until emu.framecount() ~= f or guard > 2000
  else
    emu.frameadvance()
  end
end

-- white box with black text, top-left at (x, y)
local function draw_box(x, y, bw, bh, lines)
  gui.drawRectangle(x, y, bw, bh, 0xFF000000, 0xFFFFFFFF)
  for i, l in ipairs(lines) do
    gui.drawString(x + PAD_X + TEXT_DX, y + PAD_Y + TEXT_DY + (i - 1) * LINE_H, l,
      0xFF000000, 0x00000000, FONT_SIZE)
  end
end

-- bubble: bottom centre at (cx, bottom), kept inside the game screen
local function draw_bubble(cx, bottom, lines)
  local bw, bh = box_size(lines)
  local x = math.floor(cx - bw / 2)
  local y = bottom - bh
  x = math.max(P.screen_x + 1, math.min(x, P.screen_x + P.screen_w - bw - 1))
  y = math.max(P.screen_y + 1, y)
  draw_box(x, y, bw, bh, lines)
end

-- chat area: last messages, bottom left of the game screen, above the input box
local function draw_log(n)
  local y = P.screen_y + P.screen_h - INPUT_H - 6
  local count = 0
  for i = #log, 1, -1 do
    local e = log[i]
    if not chat_open and n - e.frame > LOG_FRAMES then break end
    count = count + 1
    if count > LOG_ENTRIES then break end
    local bw, bh = box_size(e.lines)
    y = y - bh
    if y < P.screen_y + 20 then break end
    draw_box(P.screen_x + 2, y, bw, bh, e.lines)
    y = y - 2
  end
end

local function draw_input(n)
  local t = chat_text
  if #t > INPUT_CHARS then t = t:sub(-INPUT_CHARS) end
  local caret = (n % 60 < 30) and "_" or ""
  draw_box(P.screen_x + 2, P.screen_y + P.screen_h - INPUT_H - 2, P.screen_w - 4, INPUT_H, { t .. caret })
end

-- ------------------------------------------------------------ remote player
local function draw_remote(cx, cy, n)
  if not remote or not shown then return end
  step_shown()
  update_motion()
  if hidden() then return end
  if remote.matrix ~= u16(P.matrix) then return end

  local sx, sy, d = project(shown.x, shown.y, cx, cy)
  if not sx then return end

  local ok, top = draw_sprite(sx, sy, d)
  if not ok then
    gui.drawEllipse(sx - 4, sy - 4, 8, 8, 0xFF000000, 0xFFFF3030)
    draw_arrow(sx, sy, remote.dir)
    top = sy - 12
  end
  gui.drawString(sx - 8, top - 12, remote.name, 0xFFFFFFFF, 0xC0000000)
  if peer_bubble and n < peer_bubble.untilf then
    draw_bubble(sx, top - 14, peer_bubble.lines)
  end
  return true
end

-- bubble above this player's own character
local function draw_local_bubble(cx, cy, n)
  if not my_bubble or n >= my_bubble.untilf then return end
  if hidden() then return end
  local tx = u16(P.x_tile) + u16(P.x_frac) / 65536
  local ty = u16(P.y_tile) + u16(P.y_frac) / 65536
  local sx, sy, d = project(tx, ty, cx, cy)
  if not sx then return end
  local top = sy + SPR.off_y - SPR.cell_h * SPR.scale / d
  draw_bubble(sx, math.floor(top) - 2, my_bubble.lines)
end

-- ------------------------------------------------------------ arrow to the other player
local AR = P.arrow or {}
local AR_ON = AR.enabled ~= false
local AR_DEBUG = AR.debug == true
local JUMP_TILES = AR.jump_tiles or 8         -- bigger position change at an area change = jump
local SETTLE_FRAMES = AR.settle_frames or 10  -- wait after own area change before comparing positions
local ARRIVE_TILES = AR.arrive_tiles or 3     -- a last-known spot this close needs no arrow
local AR_MARGIN = AR.margin or 14
local AR_SIZE = AR.size or 14

-- last known position of the other player in each coordinate frame (keyed by frame root)
local lastpos = {}

-- areas (matrix values) joined without a position jump share one coordinate frame
local uf = {}
local function find(m)
  local p = uf[m]
  while p and p ~= m do m = p; p = uf[m] end
  return m
end
local function union(a, b)
  local ra, rb = find(a), find(b)
  if ra == rb then return end
  uf[ra] = rb
  local la, lb = lastpos[ra], lastpos[rb]          -- keep the newer known position
  if la and (not lb or la.t > lb.t) then lastpos[rb] = la end
  lastpos[ra] = nil
end
local function far(x1, y1, x2, y2) return math.max(math.abs(x1 - x2), math.abs(y1 - y2)) end

local me, me_pending = nil, nil         -- own state { m, x, y } and an area change being checked
local r_last = nil                      -- previous sample of the other player
local arrived = nil                     -- last-known spot we are already standing at

local function track_me()
  local m = u16(P.matrix)
  local x = u16(P.x_tile) + u16(P.x_frac) / 65536
  local y = u16(P.y_tile) + u16(P.y_frac) / 65536
  if not me then me = { m = m, x = x, y = y }; return end
  if me_pending then
    me_pending.frames = me_pending.frames - 1
    if me_pending.frames <= 0 then
      local from = me_pending.from
      local d = far(x, y, from.x, from.y)
      if d <= JUMP_TILES then union(from.m, m) end
      if AR_DEBUG then
        console.log(string.format("[arrow] my area %d -> %d, moved %.1f tiles: %s", from.m, m, d,
          d <= JUMP_TILES and "continuous" or "jump"))
      end
      me = { m = m, x = x, y = y }
      me_pending = nil
    end
    return
  end
  if m ~= me.m then
    me_pending = { from = me, frames = SETTLE_FRAMES }   -- position may lag the area value
  else
    me.x, me.y = x, y
  end
end

-- runs when a reply arrives. Remembers where the other player was last seen in each frame, so after a jump
-- (a building) the spot where he left that frame is kept, whatever you do in between.
local function track_remote()
  if not remote then r_last, lastpos, arrived = nil, {}, nil; return end
  local s = { m = remote.matrix, x = remote.x + remote.xf / 65536, y = remote.y + remote.yf / 65536 }
  if r_last and s.m ~= r_last.m then
    local d = far(s.x, s.y, r_last.x, r_last.y)
    if d <= JUMP_TILES then union(r_last.m, s.m) end   -- continuous: one coordinate frame
    if AR_DEBUG then
      console.log(string.format("[arrow] peer area %d -> %d, moved %.1f tiles: %s", r_last.m, s.m, d,
        d <= JUMP_TILES and "continuous" or "jump"))
    end
  end
  lastpos[find(s.m)] = { x = s.x, y = s.y, t = emu.framecount() }
  r_last = s
end

local function draw_peer_arrow(sprite_drawn)
  if not AR_ON or sprite_drawn or not me or me_pending then return end
  local tgt = lastpos[find(me.m)]          -- where he is (or was last) in the frame we are in
  if not tgt or hidden() then return end
  local dx, dy = tgt.x - me.x, tgt.y - me.y
  local dist = math.sqrt(dx * dx + dy * dy)

  -- a last-known spot (he is not in our frame now): no arrow once we are there
  local stale = not remote or find(remote.matrix) ~= find(me.m)
  if stale then
    if arrived == tgt then
      if dist > ARRIVE_TILES + 2 then arrived = nil else return end
    elseif dist < ARRIVE_TILES then
      arrived = tgt
      return
    end
  else
    arrived = nil
  end

  local vx, vy = P.persp_ax * dx, P.persp_ay * dy     -- direction as it appears on screen
  local len = math.sqrt(vx * vx + vy * vy)
  if len < 1 then return end
  vx, vy = vx / len, vy / len

  local cx0, cy0 = P.screen_x + P.center_x, P.screen_y + P.center_y
  local left, right = P.screen_x + AR_MARGIN, P.screen_x + P.screen_w - 1 - AR_MARGIN
  local top, bottom = P.screen_y + AR_MARGIN, P.screen_y + P.screen_h - 1 - AR_MARGIN
  local t = math.huge
  if vx > 1e-6 then t = math.min(t, (right - cx0) / vx) elseif vx < -1e-6 then t = math.min(t, (left - cx0) / vx) end
  if vy > 1e-6 then t = math.min(t, (bottom - cy0) / vy) elseif vy < -1e-6 then t = math.min(t, (top - cy0) / vy) end
  local ax, ay = cx0 + vx * t, cy0 + vy * t          -- arrow centre on the screen edge

  local tipx, tipy = ax + vx * AR_SIZE * 0.6, ay + vy * AR_SIZE * 0.6
  local bx, by = ax - vx * AR_SIZE * 0.4, ay - vy * AR_SIZE * 0.4
  local w = AR_SIZE * 0.45
  local px, py = -vy, vx
  local lx, ly, rx, ry = bx + px * w, by + py * w, bx - px * w, by - py * w
  for i = -w, w, 0.5 do                               -- fill with lines (white)
    gui.drawLine(tipx, tipy, bx + px * i, by + py * i, 0xFFFFFFFF)
  end
  gui.drawLine(tipx, tipy, lx, ly, 0xFF000000)        -- outline (black)
  gui.drawLine(tipx, tipy, rx, ry, 0xFF000000)
  gui.drawLine(lx, ly, rx, ry, 0xFF000000)
end

local arrow_err_shown = false
local function draw_world(n)
  local ok1, e1 = pcall(track_me)
  local cx, cy = cam_estimate()          -- every frame, keeps the history current
  local drawn = draw_remote(cx, cy, n)
  draw_local_bubble(cx, cy, n)
  local ok2, e2 = pcall(draw_peer_arrow, drawn)
  if (not ok1 or not ok2) and not arrow_err_shown then
    arrow_err_shown = true
    console.log("arrow error: " .. tostring(not ok1 and e1 or e2))
  end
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
pcall(client.displaymessages, false)   -- hides BizHawk's "cap.png saved" toasts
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
  chat_keys(k, n)
  if not chat_open then   -- V and B must not react to typing
    if k["V"] and not was_v then view_on = not view_on end
    if k["B"] and not was_b then show_top = not show_top end
  end
  was_v, was_b = k["V"], k["B"]

  -- battle flag: on from the intro to the end (also during healing). The start flag only
  -- turns on in real battles, so capture starts with it and stops when the battle flag drops.
  if not flag_on(P.battle) then
    my_battle = false
  elseif not P.battle_start or flag_on(P.battle_start) then
    my_battle = true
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
      if out and n < out.untilf then msg = msg .. "|" .. out.id .. "|" .. out.text end
      comm.socketServerSend(msg)
      remote = parse_other(comm.socketServerResponse())
      on_packet()
      on_chat(n)
      local okt, errt = pcall(track_remote)
      if not okt and not arrow_err_shown then
        arrow_err_shown = true
        console.log("arrow error: " .. tostring(errt))
      end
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
  -- forced .NET garbage collection: without it BizHawk's memory keeps growing with screenshots
  if GC and n % 60 == 0 and n - last_cap < 180 then pcall(function() GC.Collect() end) end

  gui.clearGraphics()   -- required: without it a stale sprite stays on screen
  if chat_open then     -- dim the picture while typing
    gui.drawRectangle(0, 0, client.bufferwidth(), client.bufferheight(), 0x00000000, DIM_COLOR)
  end
  local okd, errd = pcall(draw_world, n)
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
  local okc, errc = pcall(function()
    draw_log(n)
    if chat_open then draw_input(n) end
  end)
  if not okc then console.log("chat draw error: " .. tostring(errc)) end
  next_frame()
end