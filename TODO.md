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

1. ~~Interface + registry; Direct, Gateway and Tailscale as providers without behaviour change.~~ Built; re-run `TESTPLAN.md` (Tailscale and gateway sections) against real servers. One deliberate change: an unknown route id is now an error instead of a silent fallback to Direct.
2. Generic definitions per file: a provider declares its definition type (fields, `Secret` fields to the vault with a provider-namespaced target); stored under a top-level key per provider. Keep reading/writing `tailnets`/`gateways` as they are, so older versions can still open the file. Round-trip tests.
3. Generic management screen built from those definitions (own frame stays possible, e.g. "Test verbinding").
4. Core-owned loopback listener (`SO_EXCLUSIVEADDRUSE`, own-PID check) for new tunnel providers, which then only dial the target.
5. A second provider (for example SSH forwarding / jump host) as proof that the interface holds.
6. Protocol axis (`SupportedProtocols`) together with the CLI shells below.
7. Chains (hop list per server), only when needed.

## CLI shells in tabs (local and remote)

Goal: besides RDP, open shells as tabs in the same session panes:
- local: cmd.exe, PowerShell (Windows PowerShell 5.1 and pwsh);
- remote: SSH (PuTTY-like), PowerShell remoting (`Enter-PSSession`, WinRM).

### Approach (to decide)

- **ConPTY + own terminal view** (preferred): `CreatePseudoConsole` runs the process (`cmd.exe`, `powershell.exe`, `pwsh.exe`, Windows' own `ssh.exe`) and the tab renders its VT output.
  - Rendering: xterm.js in `TEdgeBrowser` (WebView2) is the pragmatic route; a native Delphi VT parser/renderer is a lot of work. WebView2 needs the runtime (present on Windows 11) and the loader DLL (DLL-planting rules).
  - Rejected for now: reparenting a conhost/Windows Terminal window with `SetParent`. Windows Terminal does not support it and it is fragile.
- **SSH:** start with `ssh.exe` (OpenSSH, System32) inside ConPTY. Own SSH library (libssh2 or similar) only if needed. That would make it a pinned DLL, like tsbridge.
- **Routes:** remote shells use the same routes as RDP. A Tailscale/tunnel provider forwards port 22/5985/5986 instead of 3389. This depends on the tunnel providers above.

### Points to work out

- **Session abstraction:** `TRdcSessionManager`, `RdcmX.UI.SessionPanes`, tabs, detach/fullscreen and the "Connected" section now assume `TRdpSession`. A common session interface is needed (state, host window, caption, close, detach). Check whether WebView2 survives `SetParent` (detach) and never recreates its handle.
- **Model:** per server a protocol (RDP/SSH/PowerShell remoting) in an `rdcmx*` section, never in the `.rdg`. RDCMan would still show the server as RDP. Local shells need a node type without a host, or a fixed "Local" entry.
- **Credentials:** SSH passwords and key passphrases only via the vault, with the same host binding. SSH private keys preferably via ssh-agent / Windows OpenSSH agent, not in the vault.
- **SSH host key verification:** never skip it. Decide between our own known_hosts (vault/settings) and the user's `~/.ssh/known_hosts`, and show the prompt for an unknown or changed host key in the tab.
- **WinRM:** HTTPS (5986) by default; HTTP only with Kerberos, warn as for the redirections.
- **Keys:** the same issue as RDP: VCL shortcuts must not steal keys from the terminal (`CN_KEY*` handling, see `RdcmX.Rdp.Session`).
- **Logging:** never log terminal input (passwords typed in the shell).
