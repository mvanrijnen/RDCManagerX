# TODO

## Pluggable route providers

**Status (2026-12-02, branch `feature/route-providers`):** step 1 is built. Routes are providers (`RdcmX.Routes`, `RdcmX.Route.Direct`/`Gateway`/`Tailscale`); see CLAUDE.md "Routes (providers)". Decisions: modular at the route level (tunnels are one kind of route), one unit per route, no DLL plugins, no chains yet (one route per server, design leaves room for a hop list later). Not built yet: steps 2-5 below, the protocol axis (comes with the CLI shells), a core-owned loopback listener.

Goal: adding a new route (SSH forwarding / jump host, WireGuard userspace, Cloudflare Access, Teleport, ...) means writing **one new unit** that is compiled in. No DLL plugins: they would clash with the DLL-planting rules and the SHA-256 pinning of `tsbridge.dll`.

Scope: a route says how a connection reaches its server. Either it adjusts the protocol settings (RD Gateway on the control: RDP only) or it provides a local loopback endpoint that forwards to the server (any protocol).

### What exists (step 1)

- `RdcmX.Routes`: `TRdcRouteProvider` + `TRdcRouteRegistry`, `TRdcRouteEndpoint` for local forwards, `IRdcRouteFields` for the route tab. The route id is the persisted `rdcmxRoute/route` value.
- Providers: `RdcmX.Route.Direct`, `RdcmX.Route.Gateway`, `RdcmX.Route.Tailscale`, each registered in its `initialization` and listed in the dpr.
- Core rules a provider cannot bypass: loopback-only endpoint address, authentication level for vault passwords (decided from `UsesLocalEndpoint`), login URLs only https, secrets only through `IRdcSecretAccess`, unknown route = error.

### Still Tailscale/gateway specific (later steps)

- Definitions per file: `TRdcFile.Tailnets`/`Gateways` with their own JSON keys and management screens (`RdcmX.UI.Tailnets`, `RdcmX.UI.Gateways`).
- Provider values in `rdcmxRoute` have fixed accessors (`TailnetId`, `TailnetHost`, `GatewayId`); new providers use `Values[...]` with prefixed element names.
- Vault keys: `TailnetHostKey`, `TailnetAuthKeyTarget`/`TailnetStateKeyTarget`, `GatewayTarget` live in `RdcmX.Credentials`.
- The Tailscale forward lives in the Go bridge (with its own PID check), not in a core-owned listener.

### Steps

1. ~~Interface + registry; Direct, Gateway and Tailscale as providers without behaviour change.~~ Built; re-run `TESTPLAN.md` (Tailscale and gateway sections) against real servers. The gateway test waits until the user has a real RD Gateway available at work. One deliberate change: an unknown route id is now an error instead of a silent fallback to Direct.
2. Generic definitions per file: a provider declares its definition type (fields, `Secret` fields to the vault with a provider-namespaced target); stored under a top-level key per provider. Keep reading/writing `tailnets`/`gateways` as they are, so older versions can still open the file. Round-trip tests.
3. Generic management screen built from those definitions (own frame stays possible, e.g. "Test verbinding").
4. Core-owned loopback listener (`SO_EXCLUSIVEADDRUSE`, own-PID check) for new tunnel providers, which then only dial the target.
5. A second provider (for example SSH forwarding / jump host) as proof that the interface holds.
6. Protocol axis (`SupportedProtocols`) together with the CLI shells below.
7. Chains (hop list per server), only when needed.

## CLI shells in tabs (local and remote)

**Status (2026-12-02, branch `feature/cli-shells`, on top of `feature/route-providers`):** steps 1-3 are built.
- Step 1: the session abstraction (`RdcmX.SessionBase`: `TRdcSession`; `TRdpSession` derives from it; `TRdpHost` became `TRdcSessionHost` in `RdcmX.SessionHost`). The manager, panes, tabs and session windows no longer depend on RDP.
- Step 2: `rdcmxProtocol` (`TRdcxProtocolSettings`: `protocol` RDP/Shell, `shell` cmd/powershell/pwsh; does not inherit, never in the `.rdg`). Properties tab "Type" (servers only). `TRdcSessionManager.Connect` → `ConnectShell`/`ConnectRdp`. Shells are never pinged.
- Step 3: `RdcmX.Terminal.Session` (`TRdcTerminalSession`): ConPTY (`RdcmX.ConPty`) + xterm.js 6.0.0 in a `TEdgeBrowser` inside the session host. `WebView2Loader.dll` is embedded and pinned (`mvr.Win.PinnedDll` from mvrCommon, `RdcmX.WebView2`). Tested on this PC: PowerShell starts, typing and output work, `exit` closes the tab. Tests: `RdcmX.Tests.Terminal` (protocol section, ConPTY output and input).

Goal (user's list, 2026-12-02): SSH, Windows Terminal, cmd, Windows PowerShell.
- In tabs: cmd.exe, Windows PowerShell (5.1) and pwsh, SSH (PuTTY-like); later PowerShell remoting (`Enter-PSSession`, WinRM).
- Windows Terminal cannot be embedded in a tab (no reparenting): offer "Open in Windows Terminal" (`wt.exe`, new tab/window with the shell or the ssh command) as an external option next to the tab.
- Import PuTTY configuration: saved sessions from `HKCU\Software\SimonTatham\PuTTY\Sessions` (HostName, PortNumber, UserName, Protocol, PublicKeyFile, proxy) become SSH servers in a group; only protocol ssh. Trusted host keys from `...\PuTTY\SshHostKeys` only after explicit confirmation (they decide which servers are trusted). Passwords are not in PuTTY's registry; key files stay where they are (path only).

### Steps

1. ~~Session abstraction~~ (built, see status).
2. ~~Server protocol in the model~~ (built; a local shell is a server entry with protocol Shell, no separate "Shells" root).
3. ~~Terminal view + ConPTY~~ (built: xterm.js in WebView2).
4. SSH through `ssh.exe` in ConPTY: **built for route Direct** (protocol SSH, inheritable `rdcmxSsh`: port, user, key file, jump host; host keys checked by ssh against the user's known_hosts; keys via ssh-agent; passwords typed in the tab). Through Tailscale and WireGuard: built (issue #8; ssh.exe to the forward with HostKeyAlias, started suspended until the bridge allows its PID); not yet tested against real servers. Still to do: password from the vault (with host binding). Tested by the user against real SSH servers (2026-12-08), including the "login as" prompt for servers without a user name and closing a tab at once.
5. "Open in Windows Terminal": **built** (Server menu; shells, SSH with route Direct, PowerShell remoting; issue #39). Not yet tested by the user.
6. ~~PuTTY import~~ (built 2026-12-08: Server > PuTTY-sessies importeren; SSH sessions only, no host keys, .ppk keys and proxies reported; tested by the user with real PuTTY sessions 2026-12-08). Possible later: take over the trusted host keys after explicit confirmation (convert PuTTY's `SshHostKeys` format to known_hosts lines).
7. ~~PowerShell remoting~~ (built 2026-12-08: protocol PSRemoting, `Enter-PSSession` in a terminal tab, HTTPS by default, route Direct only). Still to do: a test against a real WinRM server (only tested: the script, validation and the failing connect), Tailscale route (forward 5985/5986), password from the vault.
8. ~~Elevated shells~~ (built 2026-12-08 as variant B below: "As administrator" on the Type tab starts a separate elevated RDCManagerX window for that one shell through UAC). Tested by the user with a real UAC prompt (2026-12-08).

### Approach (to decide)

- **ConPTY + own terminal view** (preferred): `CreatePseudoConsole` runs the process (`cmd.exe`, `powershell.exe`, `pwsh.exe`, Windows' own `ssh.exe`) and the tab renders its VT output.
  - Rendering: xterm.js in `TEdgeBrowser` (WebView2) is the pragmatic route; a native Delphi VT parser/renderer is a lot of work. WebView2 needs the runtime (present on Windows 11) and the loader DLL (DLL-planting rules).
  - Rejected for now: reparenting a conhost/Windows Terminal window with `SetParent`. Windows Terminal does not support it and it is fragile.
- **SSH:** start with `ssh.exe` (OpenSSH, System32) inside ConPTY. Own SSH library (libssh2 or similar) only if needed. That would make it a pinned DLL, like tsbridge.
- **Routes:** remote shells use the same routes as RDP. A Tailscale/tunnel provider forwards port 22/5985/5986 instead of 3389. This depends on the tunnel providers above.

### Elevated shells (administrator)

A non-elevated process cannot start an elevated child in its own pseudo console: UAC elevation only goes through `ShellExecute` "runas", and that process always gets its own console window. Options:

1. Start RDCManagerX itself as administrator: every shell is elevated. Works today; downside: everything runs elevated (RDP, tsbridge).
2. **Windows `sudo`** (Windows 11 24H2+, mode "inline"): the tab starts `sudo.exe <shell>`, the UAC prompt appears and the elevated shell runs in the same tab. Little work. Requires an admin to enable sudo (Settings > System > For developers) with mode inline; not on Windows 10.
3. **Own elevated helper** (like gsudo): RDCManagerX starts itself with "runas" in a helper mode that creates the ConPTY and the shell and talks to the tab over a named pipe (ACL only the user's SID, verify the client process). Works everywhere; most work and most sensitive.

Risk for 2 and 3: the non-elevated tab feeds keystrokes into an elevated shell, so malware running as the user can type into it through RDCManagerX without its own UAC prompt (Microsoft names this risk for sudo inline). Rules:
- every elevated shell asks a new UAC prompt;
- the tab is clearly marked (red edge or shield, "Administrator" in the caption);
- elevated is never the default and never comes from the file alone: a shared `.rdg`/`.rdcx` may not start an elevated shell without approval on this PC (like `adApprovals`, kept in `settings.json`).

4. **RDCManagerX elevated, shells lowered** (user pointer 2026-12-08: Raymond Chen, "How can I launch an unelevated process from my elevated process, redux", The Old New Thing 2019-04-25): the user starts RDCManagerX as administrator; a shell marked "As administrator" simply inherits that, every other shell is started unelevated with Explorer as parent (`OpenProcess(PROCESS_CREATE_PROCESS)` on the shell window's process, `PROC_THREAD_ATTRIBUTE_PARENT_PROCESS` next to our `PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE`). Works on Windows 10 too, no helper. Downsides: everything else (RDP, tsbridge, WebView2) then runs elevated; per the article's comments the environment and the token's security descriptor may come from the elevated process, and it fails when RDCManagerX was started with runas as another user; with UAC off Explorer itself is elevated. To verify first: that a child with another parent still attaches to our pseudo console.

Advice: start with option 2 as the choice "As administrator (via sudo)" on the Type tab; when sudo is missing or not in inline mode, the tab says so with an explanation. Option 3 only if needed on Windows 10 or without sudo.

### Properties dialog per type (user request 2026-12-02, built)

The Type tab is the first tab and the dialog opens on it (servers). Only the tabs that matter are shown (`ApplyProtocolLayout`): RDP = everything except SSH; SSH = General, Type, SSH, Route; Shell = General and Type, host name and Wake-on-LAN disabled. Fields that do not apply are disabled (the shell choice only for Shell). Groups show every tab. Not yet seen on screen by the user.

### Start command and folder for local shells (user request 2026-12-02, built)

Type tab fields "Starten in map" and "Opdracht bij starten" (e.g. one item per project with `claude`). A command from the file asks once per PC (shell + command + folder). Not yet tested by the user in the app.

### Open points after step 3

- Not tested yet: detach/fullscreen of a terminal tab (WebView2 after `SetParent` of the host; may need `NotifyParentWindowPositionChanged`), split panes, DPI change, the dark/light theme (the terminal is always dark), group connect with shells in it.
- Once, on the very first start (new WebView2 profile), PowerShell exited with code 0 after 0.9 s; not reproduced afterwards. Watch for it.
- A new terminal takes the keyboard focus when its tab is showing (like the RDP control). Clicking the tab of an existing terminal: check that the focus goes into the terminal.
- `tsbridge.dll` could move to `mvr.Win.PinnedDll` (mvrCommon; it is gzip-compressed, so `TPinnedDllSpec` needs a decompress option first).
- Font, font size and scrollback are fixed in `Source\Terminal\terminal.html`; settings later.
- Manual/README: describe local shells once SSH is there (or earlier if the user wants).

### Points to work out

- **Session abstraction:** done (step 1). Still to check: whether WebView2 survives `SetParent` (detach) and never recreates its handle.
- **Model:** per server a protocol (RDP/SSH/PowerShell remoting) in an `rdcmx*` section, never in the `.rdg`. RDCMan would still show the server as RDP. Local shells need a node type without a host, or a fixed "Local" entry.
- **Credentials:** SSH passwords and key passphrases only via the vault, with the same host binding. SSH private keys preferably via ssh-agent / Windows OpenSSH agent, not in the vault.
- **SSH host key verification:** never skip it. Decide between our own known_hosts (vault/settings) and the user's `~/.ssh/known_hosts`, and show the prompt for an unknown or changed host key in the tab.
- **WinRM:** HTTPS (5986) by default; HTTP only with Kerberos, warn as for the redirections.
- **Keys:** the same issue as RDP: VCL shortcuts must not steal keys from the terminal (`CN_KEY*` handling, see `RdcmX.Rdp.Session`).
- **Logging:** never log terminal input (passwords typed in the shell). `RdcmX.Terminal.Session` logs only state changes and the program path.

## External password vaults (future, issue #53)

Today RDCManagerX has one password store: its own vault (`TRdcPasswordVault`, master password, AES-256-GCM, DPAPI on
top in Credential Manager). Many admins already keep their credentials elsewhere. Idea: external vaults as an extra,
**read-only** source next to the built-in vault, never instead of it.

Candidates:

- **KeePass `.kdbx`** (KDBX 4: Argon2 + AES/ChaCha20): open a database with its master password (and optional key
  file), pick an entry per server/group by UUID (never by title alone, titles are not unique). Parsing in Delphi or in
  the Go bridge (a maintained KDBX library exists for Go); the database stays read-only.
- **Bitwarden / Vaultwarden**: through the official `bw` CLI (session key only in memory) or the API with a client
  id/secret from the vault; self-hosted Vaultwarden needs the server URL (https only, like the control URL check).
- **Windows Credential Manager** as a source: read existing generic or domain credentials the user already has
  (e.g. `TERMSRV/<host>` saved by mstsc), after an explicit choice per server; never write there outside the vault.

Rules that must carry over:

- A password from an external vault is bound to the same approved hosts as a vault password
  (`CredentialContextFor` / `LoadApproved`); a reference in the file must not be able to send a password to another
  host.
- Only a reference (vault type + entry id) goes into the `.rdcx`/sidecar, never the password; nothing in the `.rdg`.
- Fetched passwords are wiped after use (`WipeString`), never cached on disk, never logged.
- `AuthenticationLevelFor` treats them like vault passwords.
- Unlocking an external vault happens just in time and respects the auto-lock timeout.

Open points: which one first (KeePass has the widest use among admins), how to choose an entry in the properties
dialog (a picker per vault type behind an interface like `IRdcBlobStore`), and testing without real vaults (fixtures).
