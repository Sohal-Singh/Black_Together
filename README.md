# Black Together

A multiplayer overlay for Pokémon Black (Europe) on the BizHawk emulator. Each player runs their own copy of the game. The program reads your position from memory, sends it to the other players, and draws them as a sprite with a name tag on your screen when you are on the same map. The games never talk to each other, and nothing in the game or save is modified.

**Status:** tested with two instances on one PC. LAN and internet play are not yet tested.

**Not included:** collisions, trading, battles, or any interaction between players.

## What you need

- Windows
- [BizHawk](https://github.com/TASEmulators/BizHawk) 2.11.1 (NDS core). It needs the Microsoft Visual C++ redistributable, which BizHawk's own page links to.
- Your own legal copy of Pokémon Black (Europe) as a `.nds` file. The ROM is not included and cannot be shared.

## Folder layout

```
BLACK_TOGETHER\
  BizHawk\          (the BizHawk folder, with EmuHawk.exe inside)
  rom\              (your Pokémon Black .nds file)
  lua\              (socket_pos.lua, the profile, hero_male.png)
  helper.exe
  launch.exe
  config.ini
```

## Setup

1. Put BizHawk in the `BizHawk` folder and your ROM in `rom`.
2. Open `config.ini` and set:
   - `name`: the name shown above your sprite
   - `rom`: your ROM's exact filename
   - `peer`: the other player's `IP:port` (see below)
3. Double-click `launch.exe`. BizHawk opens with the game and the overlay script loaded automatically.
4. Load your save. Both players need to be on the same map to see each other.

Windows may show a SmartScreen warning ("More info", then "Run anyway") and a firewall prompt the first time. Allow the firewall on private networks. Some antivirus programs flag programs built with PyInstaller; the source is in this repository.

## Playing with another person

Each player edits their own `config.ini`:

| Setting | Meaning |
|---|---|
| `udp_port` | the port you receive on |
| `peer` | the other player's address and their `udp_port` |
| `udp_bind` | `127.0.0.1` for same-PC testing, `0.0.0.0` to accept packets from other machines |
| `tcp_port` | internal port between the program and BizHawk; leave as is |

Same PC (two instances): use `config.ini` and `config_B.ini` with swapped ports, and run `launch.exe config_B.ini` for the second one.

Same network: set `udp_bind = 0.0.0.0` and `peer` to the other PC's local IP (find it with `ipconfig`). *Untested.*

Over the internet: use a VPN tool, or forward the UDP port on your router. *Untested.*

## Troubleshooting

- **"File not found" on start:** check the `[paths]` section of `config.ini` against your actual filenames.
- **No sprite:** you must be on the same map, and not in a battle, menu or door transition. Both players must have started their game from a loaded save.
- **Sprite disappears after 2-3 seconds:** the other player stopped sending (closed, or a network problem).
- **Port already in use:** a leftover `helper.exe` may still be running. End it in Task Manager.

## Limits

- One game and region only (Pokémon Black, Europe).
- Two players.
- Male player sprite only.
- No hiding during dialogue or cutscenes.
- The overlay is always drawn on top of the scene (no occlusion behind objects).

