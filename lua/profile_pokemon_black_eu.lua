-- Game profile: Pokemon Black (Europe)
-- Addresses are absolute DS addresses (0x02xxxxxx). The HUD subtracts base
-- to get BizHawk "Main RAM" offsets.

return {
  name   = "Pokemon Black (EU)",
  domain = "Main RAM",
  base   = 0x02000000,

  -- Position (verified on this ROM)
  x_tile = 0x0224F912,
  x_frac = 0x0224F910,   -- 8192 per sub-step, 8 per tile, rest = 32768
  y_tile = 0x0224F91A,
  y_frac = 0x0224F918,

  -- Facing: raw value / 16384 = index
  facing = 0x0224F924,
  dir_names = {
    [0] = "up",
    [1] = "left",
    [2] = "down",
    [3] = "right",
  },

  -- Area identifiers
  zone   = 0x0224F90C,   -- local zone, changes at route boundaries
  matrix = 0x02251192,   -- global map grid: same for whole overworld, equals zone indoors

  -- Movement speed in sub-units per frame (|change in x| + |change in y|).
  speeds = {
    walk = 4096,  -- measured: 8192 every 2 frames
    run  = nil,   -- measure when Running Shoes unlocked
    bike = nil,   -- measure when Bike unlocked
  },

  -- Layout constants
  tile_units = 65536,    -- fraction units per tile
  rest_frac  = 32768,

  persp_ax = 18.0, persp_ay = 14.2, persp_b = 0.042,   -- tuned by eye on pinned dot
  screen_x = 0, screen_y = 0,        -- top-left of the game screen in gui coords (left screen)
  screen_w = 256, screen_h = 192,
  center_x = 128, center_y = 96,     -- player's feet (measured)

  cam_x_frac = 0x02282334,   -- X fraction inferred from layout, not yet seen moving
  cam_x_tile = 0x02282336,
  cam_y_frac = 0x0228233C,
  cam_y_tile = 0x0228233E,

  smooth    = 0.5,   -- fraction of the remaining gap closed per frame
  snap_dist = 8,     -- tiles; a bigger jump on the same map is treated as a teleport

  cam_lag = -2.5,    -- frames; positive or negative, tuned by eye

  dir_vec = {
    [0] = {0, -1},
    [1] = {-1, 0},
    [2] = {0, 1},
    [3] = {1, 0},
  },

  arrow_len = 10,    -- fallback arrow when the sprite cannot be drawn

  sprite = {
    file = "hero_male.png",
    cell_w = 28,
    cell_h = 34,
    row = { [0] = 0, [1] = 2, [2] = 1, [3] = 3 },   -- game facing -> sheet row
    idle = 0,
    walk = { 1, 2 },
    run = { 3, 4, 5 },
    scale = 0.9,
    off_x = 0,
    off_y = 4,
    stride = 0.7,
    run_speed = 0.09,   -- confirmed by testing
  },

  -- Battle flags (found with ramfilter.lua; a better single flag is still on the to-do list).
  -- battle: 1 from the battle intro to the end, also during healing at a Pokemon Center.
  -- battle_start: only 1 in real battles and turns on a little later; the viewer starts capturing
  -- when it is on and stops when `battle` drops.
  battle       = { addr = 0x022565E8, eq = 1 },
  battle_start = { addr = 0x0225672D, eq = 1 },
  menu   = { addr = 0x022150AC, eq = 20 },             -- battle viewer: hidden while this is on

  -- Chat (T opens the text box, Enter sends, Esc cancels). Box sizes were tuned with chat_tune.lua,
  -- which prints the size values ready to paste here.
  chat = {
    open_key      = "t",
    max_len       = 100,         -- characters per message
    bubble_chars  = 22,          -- wrap width of the bubble above a sprite
    bubble_frames = 360,         -- bubble lifetime (60 frames = 1 s)
    send_frames   = 90,          -- message is attached to the position packets this long
    log_frames    = 600,         -- log entries stay this long when the box is closed
    log_entries   = 4,
    dim           = 0x66000000,  -- darkening while typing (ARGB)
    char_w = 7.6, line_h = 14, pad_x = 2, pad_y = 2, text_dx = -2, text_dy = -2,
    font_size = nil,             -- nil = BizHawk default font
  },

  -- Arrow to the other player (shown only when his sprite is not on screen).
  -- Areas (matrix values) are linked as one coordinate frame when the position does not jump at an area change.
  arrow = {
    enabled       = true,
    jump_tiles    = 8,    -- a position change bigger than this at an area change counts as a jump
    settle_frames = 10,   -- frames to wait after your own area change before comparing positions
    arrive_tiles  = 3,    -- no arrow to a last-known spot once you are this close (comes back beyond +2)
    debug         = false, -- true: print every area change and whether it was a jump
    margin        = 14,   -- distance from the screen edge, in pixels
    size          = 14,   -- arrow size, in pixels
  },

  hide = {
    { addr = 0x022565E8, eq = 1 },   -- battle (and healing)
    { addr = 0x022150AC, eq = 20 },             -- menus and door fades (36 when closed)
  },

  height       = 0x0224F914,
  cam_yaw      = 0x0228AF46,
  follow_areas = { [28] = true },
  cam3d = {
    eye = 0x0228AF00,
    look = 0x02282334,
    f = 266.6,
    foot = 0.25,
  },
}