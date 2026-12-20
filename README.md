# Black Together

A multiplayer overlay for Pokémon Black (Europe) on the BizHawk emulator. Each player runs their own copy of the game. The program reads your position from memory, sends it to the other players, and draws them as a sprite with a name tag on your screen when you are on the same map. The games never talk to each other, and nothing in the game or save is modified.

**Status:** tested with two instances on one PC, two laptops on the same WiFi, and two laptops on different WiFi networks over Tailscale. Three or more players are not supported yet.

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

### Over the internet (Tailscale)

Players on different networks connect through [Tailscale](https://tailscale.com), a free VPN-style tool that gives each PC a private address.

1. Everyone installs Tailscale and signs in with their own Google, Microsoft or Apple account.
2. One person (the host) opens the admin console, goes to **Users**, and chooses **Invite external users**. Invite each friend by email (or generate a link).
3. Each friend accepts the invite in a browser, signs in, then makes sure their Tailscale app is switched to the host's network. Right-click the Tailscale tray icon to switch accounts if needed.
4. In the admin console's **Machines** page, everyone notes their own `100.x.x.x` address and sends it to the others.
5. Check the connection first: `ping <the other player's 100.x address>`.
6. Set `config.ini` the same way as for a local network, but with `peer = <their 100.x address>:7001`, `udp_bind = 0.0.0.0` and a different `name` for each player.
7. Run `launch.exe`.

Only invite people you trust: anyone in your Tailscale network can reach the port the program listens on. Check Tailscale's website for its current free-plan limits and terms.

## Troubleshooting

- **"File not found" on start:** check the `[paths]` section of `config.ini` against your actual filenames.
- **No sprite:** you must be on the same map, and not in a battle, menu or door transition. Both players must have started their game from a loaded save.
- **Sprite disappears after 2-3 seconds:** the other player stopped sending (closed, or a network problem).
- **Port already in use:** a leftover `helper.exe` may still be running. End it in Task Manager.
- **Players can't see each other on the same network:** check that every player has a **different** `name` (two identical names hide each other), that `peer` is the other player's IPv4 address, and that `udp_bind = 0.0.0.0`.
- **Firewall:** if the helper window keeps showing `other: none`, Windows Firewall may be blocking the port. Allow it for private networks, or run this once in an Administrator PowerShell:
  `New-NetFirewallRule -DisplayName "Black Together UDP" -Direction Inbound -Protocol UDP -LocalPort 7001 -Action Allow -Profile Private`
- **Helper output:** the console shows lines like `mine: ... | other: ...`. `other: none` means no packets are arriving.
- **Ping works but no sprite over Tailscale:** you shouldn't normally need to change anything, but if Windows Firewall is blocking the program, allow `helper.exe` when Windows asks, or check that it is allowed in Windows Defender Firewall settings. As a last resort, an Administrator PowerShell can add a rule for the port, restricted to Tailscale's addresses:
  `New-NetFirewallRule -DisplayName "Black Together UDP (Tailscale)" -Direction Inbound -Protocol UDP -LocalPort 7001 -Action Allow -RemoteAddress 100.64.0.0/10`
- **Stopped working after some weeks:** Tailscale may need you to sign in again (key expiry).
- **Second account does not show up as a machine:** the Tailscale app is probably still on the old network. Switch accounts from the tray icon.

## Limits

- One game and region only (Pokémon Black, Europe).
- Two players.
- Male player sprite only.
- No hiding during dialogue or cutscenes.
- The overlay is always drawn on top of the scene (no occlusion behind objects).

