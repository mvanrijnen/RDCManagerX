# RDCManagerX features

**English** | [Nederlands](FEATURES.nl.md) · Back to the [README](README.md) · Full manual: [mvanrijnen.github.io/RDCManagerX](https://mvanrijnen.github.io/RDCManagerX/)

A short overview of everything RDCManagerX does. The README and the manual explain each part in detail.

## RDP sessions

- **Dynamic resolution:** the remote desktop follows the size of the pane or window, without reconnecting and without
  smart sizing. Other display modes per server or group: window size at connect, a fixed size, or full screen.
- **Desktop scale** per server or group (automatic follows the monitor DPI), and per open session from the tab menu.
- **Tabs** for every session: drag to reorder or to another pane. Selecting a server in the tree shows its tab.
- **[Multi-view](README.md#multi-view-split-screen):** two panes side by side or stacked, or a grid of 4 or 8.
- **Detach** a session into its own window, or **full screen**; closing the window docks it again.
- **Connect a group:** every server in a group (and its subgroups) with one logon prompt, spread over the panes.
- **[Experience](README.md#experience)** settings like mstsc (connection speed, wallpaper, font smoothing, ...),
  auto-reconnect and *keep session active*.
- Local resources (clipboard, drives, printers, smart cards, audio, ...), console/admin session, start program,
  load-balance info.

## Files and organisation

- **RDCMan compatible:** reads and writes `.rdg` files; an unchanged file is written back byte for byte, and RDCMan
  can keep opening it. Own format `.rdcx` (JSON) as an alternative.
- Several files open at once, each as a root in the tree; groups and servers with **inherited settings**.
- **Search** (Ctrl+F) filters the tree on name or host.
- **Connected**, **Recent** and **Favorites** sections at the top of the tree.
- Credential profiles, duplicate server (Ctrl+Shift+D), drag and drop, optional automatic saving, a one-time `.bak`
  and detection of changes made by another program.
- **[A shortcut per environment](README.md#a-shortcut-per-environment):** open specific files from the command
  line, with `/title:` for the title bar.

## Connection routes

Per server or group ([details](README.md#connection-routes)):

- **Direct**, with the RDCMan gateway settings.
- **[RD Gateway](README.md#rd-gateway)** definitions per file, password in the vault.
- **[Tailscale](README.md#tailscale)** built in: no Tailscale client needed, only RDCManagerX's own traffic goes
  through the tailnet. **Check security** reports an allow-all policy, a missing tag, Tailnet Lock, shared devices,
  routes and (optionally) open ports on your targets.
- **WireGuard** tunnel in user space: no driver, no admin rights, no WireGuard app; import a `.conf` file.
- **SSH jump host** (bastion): RDP and SSH through an SSH tunnel to the jump host, with password, key file (also
  PuTTY `.ppk`), the OpenSSH agent or Pageant; the jump host's key is checked against your known_hosts, and no other program can use the tunnel.

## Terminal tabs

- **[SSH](README.md#terminal-tabs)** with the Windows OpenSSH client, also through Tailscale or WireGuard;
  known_hosts checking stays on. Keys from a file, the Windows OpenSSH agent or Pageant (also PuTTY `.ppk` keys).
- **Copy and paste** like Windows Terminal, optionally **copy on select** like PuTTY.
- **PowerShell remoting** (Enter-PSSession over HTTPS or HTTP, Kerberos/Negotiate).
- **Local shells** (cmd, Windows PowerShell, PowerShell 7) with a start folder and start command, optionally as
  administrator in a separate elevated window.
- **Open in Windows Terminal** instead of a tab, for shells, SSH (route Direct) and PowerShell remoting.
- **Import PuTTY sessions.**

## Active Directory

- Link a group to an **OU**: computers become servers, sub-OUs become groups, refreshed on demand or when the file
  opens ([details](README.md#active-directory)).
- **Windows LAPS**: fetch the local administrator password from AD just in time (Windows LAPS, also encrypted, and
  legacy LAPS); never stored.

## Reachability

- Optional background **ping** (ICMP, with a TCP fallback) with coloured server icons: reachable, not reachable, or
  **wrong host** (a stale DNS record pointing at another computer, found through NetBIOS).
- Tooltips with session state, last seen and the comment; **Wake-on-LAN** per server.

## Security

- **[Password vault](README.md#how-passwords-are-stored)** (off by default): master password that is never stored,
  AES-256-GCM per password, Windows Credential Manager with DPAPI, auto-lock.
- A remembered password goes **only to hosts you approved**; with a vault password the server certificate is
  checked strictly on direct and gateway routes.
- Passwords never go into files, settings or the log; passwords in an RDCMan file are removed when it is opened.
- A **warning** when a file shares drives, ports or devices, or runs a start program or start command.
- DLLs are only loaded from System32 or pinned by SHA-256; a warning when started from the Downloads folder.

## Interface

- **English and Dutch**, following the Windows display language or chosen in Options.
- **Light, dark** or following Windows.
- Window layout remembered per monitor configuration.
- Hints on every field; the **online manual** opens with F1.
- **Update check** once a day (can be turned off): it only reads the latest version from GitHub and never downloads
  or installs anything.
- **Debug log** for troubleshooting (Help > Debug log, or `/debuglog`).

## Installing

- **setup.exe** (all users or only you), **MSI** (Intune, GPO, SCCM) or a **portable zip**.
- **[Package managers](README.md#package-managers):** Scoop now; winget and Chocolatey pending.
- Windows 10/11, 64-bit. Free and open source (MIT).
