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
  -- Fill in after measuring with the HUD. Leave nil until measured.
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
  
  smooth    = 0.5,  -- fraction of the remaining gap closed per frame
  snap_dist = 8,     -- tiles; a bigger jump on the same map is treated as a teleport

  cam_lag = -2.5,   -- frames; positive or negative, tuned by eye

  dir_vec = { 
    [0] = {0, -1}, 
    [1] = {-1, 0}, 
    [2] = {0, 1}, 
    [3] = {1, 0} 
  },

  arrow_len = 10,

  sprite = {
    file = "hero_male.png",
    cell_w = 28,
    cell_h = 34,
    row = { [0] = 0, [1] = 2, [2] = 1, [3] = 3 },
    idle = 0,
    walk = { 1, 2 },
    run = { 3, 4, 5 },
    scale = 0.9,
    off_x = 0,
    off_y = 4,
    stride = 0.7,
    run_speed = 0.09,
  },

  hide = {
    { addr = 0x022565E8, eq = 1 },   -- battle (and healing)
    { addr = 0x022150AC, eq = 20 },             -- menus and door fades (36 when closed)
  },

  battle = { addr = 0x022565E8, eq = 1 },         -- on from battle intro to end (also during healing)
  battle_start = { addr = 0x0225672D, eq = 1 },   -- only in real battles; turns on a bit later
  menu   = { addr = 0x022150AC, eq = 20 },

}