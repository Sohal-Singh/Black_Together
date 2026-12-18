# Black Together

A multiplayer overlay for Pokémon Black (Europe) on the BizHawk emulator. Each player runs their own copy of the game. The program reads your position from memory, sends it to the other players, and draws them as a sprite with a name tag on your screen when you are on the same map. The games never talk to each other, and nothing in the game or save is modified.

**Status:** tested with two instances on one PC and with two laptops on the same WiFi network. Internet play is not yet tested.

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
| `name` | the name shown above your sprite. **Every player needs a different name.** |
| `udp_port` | the port you receive on |
| `peer` | the other player's IP address and their `udp_port`, as `IP:port` |
| `udp_bind` | `127.0.0.1` for same-PC testing, `0.0.0.0` to accept packets from other machines |
| `tcp_port` | internal port between the program and BizHawk; leave as is |

### Two instances on one PC

Use `config.ini` and `config_B.ini` with swapped ports (`7001`/`7002`, and `9000`/`9001`), `udp_bind = 127.0.0.1`, and run `launch.exe config_B.ini` for the second one.

### Two or more PCs on the same WiFi or network

1. On each PC, open a terminal and run `ipconfig`. Under your WiFi adapter, note the **IPv4 Address** (for example `192.168.1.23`). Ignore "Connection-specific DNS suffix" and the default gateway.
2. Make sure the network is set to **Private** in Windows settings, and is a normal network, not a guest network (guest, hostel and office networks often block devices from talking to each other).
3. Each player sets, in their own `config.ini`:
   ```ini
   [player]
   name = A            # a different name on each PC

   [network]
   peer = 192.168.1.40:7001    # the OTHER player's IPv4 address and UDP port
   tcp_port = 9000
   udp_port = 7001
   udp_bind = 0.0.0.0
   ```
4. Run `launch.exe` on each PC. Allow the Windows Firewall prompt for private networks.
5. Load your saves. You'll see each other when you are on the same map.

If the PCs cannot reach each other, test with `ping <other PC's IP>` first.

### Over the internet

Not yet tested. A VPN tool that gives each player a private address is the likely route; use that address as `peer`.

## Troubleshooting

- **"File not found" on start:** check the `[paths]` section of `config.ini` against your actual filenames.
- **No sprite:** you must be on the same map, and not in a battle, menu or door transition. Both players must have started their game from a loaded save.
- **Sprite disappears after 2-3 seconds:** the other player stopped sending (closed, or a network problem).
- **Port already in use:** a leftover `helper.exe` may still be running. End it in Task Manager.
- **Players can't see each other on the same network:** check that every player has a **different** `name` (two identical names hide each other), that `peer` is the other player's IPv4 address, and that `udp_bind = 0.0.0.0`.
- **Firewall:** if the helper window keeps showing `other: none`, Windows Firewall may be blocking the port. Allow it for private networks, or run this once in an Administrator PowerShell:
  `New-NetFirewallRule -DisplayName "Black Together UDP" -Direction Inbound -Protocol UDP -LocalPort 7001 -Action Allow -Profile Private`
- **Helper output:** the console shows lines like `mine: ... | other: ...`. `other: none` means no packets are arriving.

## Limits

- One game and region only (Pokémon Black, Europe).
- Two players.
- Male player sprite only.
- No hiding during dialogue or cutscenes.
- The overlay is always drawn on top of the scene (no occlusion behind objects).

