-- Chat box tuner. Run it INSTEAD of socket_pos.lua (Lua Console, or lua = lua\chat_tune.lua in config.ini).
-- Up/Down select a value, Left/Right (or Comma/Period) lower/raise it (hold to repeat),
-- P = print the line to paste. (Number keys are BizHawk savestate-slot hotkeys, so they are not used.)
local function script_dir()
  local ok, info = pcall(debug.getinfo, 1, "S")
  if ok and info and info.source then
    return info.source:gsub("^@", ""):match("^(.*[/\\])") or ""
  end
  return ""
end
local P = dofile(script_dir() .. "profile_pokemon_black_eu.lua")

-- starting values come from the profile's chat table; FONT_SIZE 0 means BizHawk's default
local C = P.chat or {}
local params = {
  { name = "CHAR_W",    v = C.char_w or 7.6,    step = 0.1, note = "width of one character" },
  { name = "LINE_H",    v = C.line_h or 14,     step = 1,   note = "distance between text lines" },
  { name = "PAD_X",     v = C.pad_x or 2,       step = 1,   note = "space left/right of the text" },
  { name = "PAD_Y",     v = C.pad_y or 2,       step = 1,   note = "space above/below the text" },
  { name = "TEXT_DX",   v = C.text_dx or -2,    step = 1,   note = "move text right/left inside the box" },
  { name = "TEXT_DY",   v = C.text_dy or -2,    step = 1,   note = "move text down/up inside the box" },
  { name = "FONT_SIZE", v = C.font_size or 0,   step = 1,   note = "0 = default font size" },
}
local function val(i) return params[i].v end

local function draw_box(x, y, bw, bh, lines)
  gui.drawRectangle(x, y, bw, bh, 0xFF000000, 0xFFFFFFFF)
  local size = val(7) > 0 and val(7) or nil
  for i, l in ipairs(lines) do
    gui.drawString(x + val(3) + val(5), y + val(4) + val(6) + (i - 1) * val(2), l,
      0xFF000000, 0x00000000, size)
  end
end

local function box_size(lines)
  local w = 0
  for _, l in ipairs(lines) do if #l > w then w = #l end end
  return math.floor(w * val(1) + 2 * val(3) + 0.5), #lines * val(2) + 2 * val(4)
end

local function sample(x, y, lines)
  local bw, bh = box_size(lines)
  draw_box(x, y, bw, bh, lines)
  return bh
end

local W22 = string.rep("W", 22)
local I22 = string.rep("i", 22)
local selected = 1
local held = {}

local function line_to_paste()
  local size = val(7) > 0 and tostring(val(7)) or "nil"
  return string.format("char_w = %.1f, line_h = %d, pad_x = %d, pad_y = %d, text_dx = %d, text_dy = %d, font_size = %s,",
    val(1), val(2), val(3), val(4), val(5), val(6), size)
end

local function adjust(dir)
  local p = params[selected]
  p.v = math.floor((p.v + dir * p.step) * 100 + 0.5) / 100
  if p.v < 0 and p.name ~= "TEXT_DX" and p.name ~= "TEXT_DY" then p.v = 0 end
end

local was = {}
console.log("chat_tune: Up/Down select, Left/Right change, P prints the line for the profile's chat table")
while true do
  local k = input.get()

  -- keep the game from reacting to these keys
  local j = joypad.get()
  for name, v in pairs(j) do
    if type(v) == "boolean" then j[name] = false end
  end
  joypad.set(j)

  if k["Down"] and not was["Down"] then selected = selected % #params + 1 end
  if k["Up"] and not was["Up"] then selected = (selected - 2) % #params + 1 end
  for _, key in ipairs({ "Left", "Right", "Comma", "Period" }) do
    if k[key] then
      held[key] = (held[key] or 0) + 1
      if held[key] == 1 or (held[key] > 20 and held[key] % 3 == 0) then
        adjust((key == "Right" or key == "Period") and 1 or -1)
      end
    else
      held[key] = 0
    end
  end
  if k["P"] and not was["P"] then console.log(line_to_paste()) end
  was = {}
  for key, v in pairs(k) do if v then was[key] = true end end

  gui.clearGraphics()

  -- samples, laid out on the game screen like the real chat
  local y = P.screen_y + 6
  y = y + sample(P.screen_x + 6, y, { "Hi!" }) + 4
  y = y + sample(P.screen_x + 6, y, { "hello there friend" }) + 4
  y = y + sample(P.screen_x + 6, y, { "A longer message that", "wraps onto line 2" }) + 4
  y = y + sample(P.screen_x + 6, y, { W22 }) + 4          -- widest letters
  y = y + sample(P.screen_x + 6, y, { I22 }) + 4          -- narrowest letters

  -- input box at the bottom, filled to the last character that fits
  local input_chars = math.floor((P.screen_w - 4 - 2 * val(3)) / val(1))
  local full = string.sub(string.rep("0123456789", 10), 1, input_chars)
  local ih = val(2) + 2 * val(4)
  draw_box(P.screen_x + 2, P.screen_y + P.screen_h - ih - 2, P.screen_w - 4, ih, { full })

  -- readout on the right screen
  local hx = P.screen_x + P.screen_w + 6
  gui.drawString(hx, 4, "CHAT TUNER", 0xFFFFFFFF, 0xC0000000)
  for i, p in ipairs(params) do
    local mark = (i == selected) and ">" or " "
    local shown = (p.step < 1) and string.format("%.1f", p.v) or tostring(math.floor(p.v))
    gui.drawString(hx, 4 + i * 14, string.format("%s %d %-9s %s", mark, i, p.name, shown),
      0xFFFFFFFF, 0xC0000000)
  end
  gui.drawString(hx, 4 + 9 * 14, params[selected].note, 0xFFFFFFFF, 0xC0000000)
  gui.drawString(hx, 4 + 11 * 14, "Up/Down pick   Left/Right change", 0xFFFFFFFF, 0xC0000000)
  gui.drawString(hx, 4 + 12 * 14, "P = print the profile line", 0xFFFFFFFF, 0xC0000000)

  emu.frameadvance()
end