# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

RDCManagerX: a Delphi 13 Florence (VCL, Win64) RDP connection manager modelled on Microsoft's Remote Desktop Connection Manager (working title in the assignment: RDCManX, hence the `RdcmX.*` unit prefix). Its key feature is **dynamic resolution**: the remote desktop follows the panel size via `IMsRdpClient9.UpdateSessionDisplaySettings`, without reconnecting and without smart sizing. Source control is git, published on GitHub (`https://github.com/mvanrijnen/RDCManagerX`, public; the local folder name still says SVN). The UI is bilingual (English/Dutch, see "Language, GitHub and documentation"); the Dutch texts are the source.

Status:
- Phase 1 is built: tree, session tabs and dynamic resolution.
- The storage layer is built: reading and writing `.rdg` and `.rdcx` (tested). The File menu covers it in the UI.
- Phase 2 is built:
  - the properties dialog covers every settings section except encryptionSettings;
  - credential-profile management;
  - Wake-on-LAN.

Phase 4: undock and fullscreen are built (see "Detach / fullscreen"). Thumbnails are **not planned** (user decision 2026-12-19: privacy, live miniatures of every session show up in screen sharing and to onlookers, and the user has no use for them); do not propose them on your own, but revisit the decision when users ask for them (issue #37). RDCMan thumbnail settings in `.rdg` files are still preserved.

Where data is stored:
- Connection data goes in the `.rdg` (RDCMan-compatible).
- RDCManX extras (display mode, WOL) go in the sidecar `<file>.rdg.rdcx.json`, or inside a `.rdcx`.
- App settings (window layout, recent files, files open at exit) go in `%APPDATA%\RDCManagerX\settings.json`. `TRdcAppSettings.Save` writes **only keys changed in this session** (per-key snapshot at load, merged into the file as it is now on disk; `layouts` per monitor key; nothing changed means no write). This stops a second, older instance from reverting settings such as "Wachtwoorden onthouden" (user request). At startup, if the option is off but the vault exists, it is turned back on (`DropLegacyPasswords`).
- The debug log goes in `%LOCALAPPDATA%\RDCManagerX\debug.log`, only while it is on: setting `debugLog` (Help > Debuglog: toggle, open, clear; read in the dpr via `RdcStartupDebugLog`) or `/debuglog` for one run. `TRdcLog` is the app's layer over mvrCommon's `TLogger` (`mvr.Core.Log`: one lock, so `Clear` and threads do not collide; lines with timestamp and level; rotates at 5 MB to `debug.1.log`). Every unhandled exception goes into it (`Application.OnException` → `TRdcLog.WriteException`: class, message, address as `RDCManagerX.exe+$offset` and the stack captured at raise time by `TStackTrace` from `mvr.Win.StackTrace`, installed once the log is first switched on and then left in place). The Release build writes a detailed `Win64\Release\RDCManagerX.map` (local only, never distribute it); `python Tools\map-lookup.py <map> <debug.log>` resolves the addresses to procedure and line. The map must come from the same build as the exe.

## Hard rules from the user

- **Passwords are stored ONLY in Windows Credential Manager, and only when "Wachtwoorden onthouden" is enabled in Options (off by default).** This revises the earlier rule "never store passwords" (user decision, 2026-11-24).
  - The "Wachtwoord onthouden" checkbox in the password prompt is **never checked by default**, also for a group connect. A password is stored only when the user ticks it.
  - `RdcmX.Credentials` is the only unit that writes passwords. It is a **vault with a master password** (`TRdcPasswordVault`, user decision "A"):
    - PBKDF2-HMAC-SHA256 (600000 iterations, random salt) derives an AES-256 key from the master password. Each password is sealed with AES-256-GCM (`RdcmX.Crypto`, CNG/bcrypt); the AAD is the lowercased target name, so an item cannot be moved to another account.
    - The result goes into Credential Manager (`CredWrite`, generic credential, persisted `LOCAL_MACHINE`, DPAPI on top). The item `RDCManagerX:vault` holds iterations, salt and an encrypted check text; the master password itself is never stored.
    - The key lives in memory protected by `CryptProtectMemory`. The vault auto-locks after `autoLockMinutes` (Options, default 15, 0 = never) and has File menu items "Wachtwoordkluis vergrendelen" and "Hoofdwachtwoord wijzigen..." (re-encrypts everything, two-phase, under the mutex `Global\RDCManagerX.VaultChange.<user SID>` so console and RDP sessions of the same user are serialized; every vault write takes that mutex and first checks that the store still uses its key, otherwise it locks).
    - Turning the option on asks for a new master password (`RdcmX.UI.MasterPassword`, at least 16 characters and no obvious pattern: `TRdcPasswordVault.CheckMasterPassword` refuses few distinct characters, a repeated block, keyboard/alphabet runs and a common word with only digits/punctuation; no composition rules); cancelling leaves the option off. A forgotten master password can only be handled by emptying the vault.
    - Stored items without a vault (from before the vault existed) are wiped at startup, and the option is turned off (`DropLegacyPasswords`).
    - The store is behind `IRdcBlobStore`; the tests (`Tests\RdcmX.Tests.Vault.pas`) use an in-memory store and never touch Credential Manager.
  - Credentials are keyed per account: `RDCManagerX:account:<domain\user>`. Local accounts are keyed per server: `RDCManagerX:server:<host>:<user>`.
  - **An account password is bound to approved hosts** (security review 2026-11-25, user decision): the encrypted payload holds the password plus host keys (`DirectHostKey`, `TailnetHostKey` = hash of the control URL + tailnet MagicDNS suffix + the device's resolved MagicDNS name (`ts3:`; a device without suffix or name gets no vault host, and `LoadApproved` never releases a password without hosts); on the Tailscale route the credentials are asked in `TRdcSessionManager.FinishEndpointConnect` once the endpoint is ready and the target resolved (not before; `DeferRouteCredentials` is off during a group connect with one typed password), `ViaGatewayHostKey` = gateway + server for every gateway in the path, whatever credSharing says). `TRdcSessionManager.CredentialContextFor` (→ the route provider's `CredentialContext`) lists where a connection's password goes; `TRdcPasswordVault.LoadApproved` asks once for hosts not approved yet (`ConfirmHostApproval`, default No; No = normal prompt). Saving a typed password approves that connection's hosts. Group connect shows one check list of all new hosts (`ApproveGroupHosts` → `RdcmX.UI.HostApproval`, unchecked by default, hosts from AD marked); unchecked hosts go to the normal prompt without a second question (`FBatchDeclinedKeys`). Old items (plain payload) count as approved for nothing.
  - With a vault password `AuthenticationLevelFor(level, fromVault, localEndpoint)` forces 1 (required) for routes to the server itself (Direct, Gateway; second security review, user decision), and at least 2 (warn) for routes with a local endpoint (Tailscale), because the connection goes to 127.0.0.x and the certificate name never matches. The core decides this from `UsesLocalEndpoint`, not the provider. Certificate pinning for Tailscale was rejected: the control does not expose the server certificate.
  - Prompts show the real host next to the caption (the caption comes from the file).
  - Passwords never go into `.rdg`/`.rdcx`/sidecar, `settings.json` or the log. The log contains only the target name.
  - Password strings are overwritten after use (`WipeString`).
  - A stored password rejected by the server is forgotten automatically: disconnect reason 2055/2567, marked ONZEKER.
  - Turning the option off deletes all stored passwords after confirmation (`DeleteAll`).
  - The server menu has "Onthouden wachtwoord vergeten" for the selected server's account.
- What still applies from the old rule:
  - The `.rdg` reader clears every `<password>` text and adds a warning to `TRdcFile.Warnings`.
  - Writers always emit an empty `<password />`.
  - The password is asked at every connect (`RdcmX.UI.CredentialPrompt`), handed to the control and cleared. `AllowCredentialSaving` is False.
  - User name and domain may be stored. The logon prompt has "Gebruikersnaam en domein onthouden" (user request, separate from the password, unchecked by default): `TfrmMain.RememberUserName` writes them into the server's (group connect: the group's) own logon section as custom credentials.
- Open sessions are shown as **tabs**. Double-click or Enter connects the server, or activates its tab if it is already open.
  - Selecting a server in the tree that has an open tab shows that tab (`ShowTabOfSelectedServer`, user decision 2026-11-24, replaces "the tree does not switch the session"). Keyboard focus stays in the tree and a detached window is not brought forward (`FSelectingFromTree`). Not the other way round: activating a tab leaves the tree selection alone (user decision 2026-12-02; following the tab made the tree jump).
  - A session that ends normally closes its tab: user disconnect, or the server ending it (`TRdcSessionManager.EndedNormally`, queued via `CloseTabAfterDisconnect`). After an error the tab stays open with the message. A fallback reconnect (`ReconnectPending`) does not count as an end.
  - Logging off a session ("Afmelden") was removed at the user's request (2026-11-25): it was "not the right way". Do not reintroduce it without asking.

## Build and test

Delphi 13 Florence (RAD Studio 37.0) is at `C:\Program Files (x86)\Embarcadero\Studio\37.0` (on some PCs on D:). From cmd:

```
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild RDCManagerX.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /nologo /v:minimal
msbuild Tests\RDCManagerXTests.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /nologo /v:minimal
Tests\Win64\Debug\RDCManagerXTests.exe --exitbehavior:Continue
```

- The build must produce no warnings or hints.
- After every build the PostBuildEvent calls `Tools\afterbuild.cmd <Config> <exe path>` (if present). In the repository that file is empty and stays empty; locally the user fills it (Release: copy the exe to the deploy share) and marks it with `git update-index --skip-worktree Tools/afterbuild.cmd`, so never commit local content. The Release copy is what the user tests and distributes, so builds meant for the user are Release builds.
  - If the share is unreachable the script prints a warning and the build does not fail.
  - Use `$(MSBuildProjectDirectory)\$(Platform)\$(Config)` in build events, not `$(OUTPUTPATH)`: that macro is still empty at evaluation time in a command-line msbuild.
- DCU output for all builds: `$(DCUFolder)\$(ProductVersion)\$(ProjectName)\$(Platform)\$(Config)`, set by `3thParty\mvrCommon\tools\DcuOutput.props` (imported by both dprojs). From the command line it reads DCUFolder from the IDE registry and ProductVersion from `$(BDS)`; without DCUFolder it falls back to `.\$(Platform)\$(Config)\dcu`.
- Version scheme `yyyy.mm.dd.xxx` (no semantic versioning; xxx = build number of the day, zero-padded, restarting at 001 each day).
  - mvrCommon's `3thParty\mvrCommon\tools\Version.targets`, imported by the dproj, runs its `NextVersion.ps1` before `BrccCompile`. A PreBuildEvent is too late because it runs after the resource compile.
  - Settings in `version.config.json` (scheme `date`, counter `daily`, rcFile `Source\Version.rc`, language 0413; keep the scheme and the daily counter). The script increments `BuildNumber.json` and generates `Source\Version.rc` (VERSIONINFO), which is linked via `{$R 'Version.res' 'Source\Version.rc'}`.
  - `VerInfo_IncludeVerInfo` is false, otherwise there are two version resources. Do not turn it back on in the project options.
  - The status bar shows the version far right (`AppVersionText`/`LayoutStatusBar`).
- App icon: `RDCManagerX.ico` (`Icon_MainIcon`). It is generated with System.Drawing: 16-128 px as DIB, 256 px as PNG, and simpler shapes at 24 px and below. `RDCManagerX.res` is regenerated on every build.
- Tests are DUnitX (console). Run a single test with `--run:RdcmX.Tests.Storage.TStorageTests.RoundTripIsByteIdentical`.
- Test data: `Samples\Voorbeeld.rdg` is a real RDCMan 2.90, schema 3 file, anonymised (root group CONTOSO, generic host and user names; keep it free of real names). The tests find it by walking up from the exe.
  - Its round-trip must stay **byte-identical**.
  - Optional: `Samples\password-test.rdg`.
- RDP behaviour has no automated tests; the user tests it against real servers. Turn on Help > Debuglog (or start with `/debuglog`) to write `%LOCALAPPDATA%\RDCManagerX\debug.log`.

## Language, GitHub and documentation

- **UI language** (`mvr.Core.Lang` from mvrCommon, user request: everything bilingual): gettext style. The Dutch texts in code and DFMs are the msgids; English comes from `Source\Lang\en.po`, embedded as RCDATA `LANG_EN` (`Source\Lang.rc`), next to `MVR_LANG_EN` (`3thParty\mvrCommon\lang\en.po`, the texts of the mvrCommon units; a translation in `LANG_EN` wins).
  - Every user-visible literal in code goes through `_('Dutch text')`; format strings too (`Format(_('%s is online (%d ms)'), [...])`). Build sentences as one `Format(_())`, not by concatenating fragments. The argument must be a constant (literals, `#nn`, `+`), otherwise the extractor cannot find it. Do not wrap log lines, keys, persisted or compared values.
  - Forms translate their DFM in `DoCreate` (`TranslateComponent(Self)`, before OnCreate). Only stored properties are translated, so action-linked controls keep following their action. The main form re-links `tbMenu.Menu` afterwards so the toolbar menu buttons pick up the translated captions.
  - The language (`language` in `settings.json`: system/en/nl, Options dialog) is applied once at startup in the dpr (`ApplyStartupSettings`), like the theme; a change applies at the next start. `system` = Dutch when the Windows display language is Dutch, otherwise English.
  - After changing UI texts: `Tools\i18n.cmd update`, translate the new entries in `en.po`, and `Tools\i18n.cmd check` must pass (no missing translations, no non-constant `_()` arguments). New fields and hints need an English translation too.
  - `mvr.Core.Lang` has no VCL dependency (`TranslateComponent` works through RTTI), so the console test project can use units that call `_`. Without a catalogue (tests, Dutch) `_` returns the source text.
- **Code comments and commit messages:** new ones in English (user decision 2026-11-25). Existing Dutch comments stay; translate them only in code you are changing anyway.
- **README:** `README.md` (English, what GitHub shows) and `README.nl.md` (Dutch), with a language switch at the top. Keep both in sync. The full build (tests, tsbridge.dll, texts, manual, release) is in `BUILDING.md`/`BUILDING.nl.md`; the README only has a short build section that links there. Update them when the build changes.
- **GitHub Pages:** `.github/workflows/pages.yml` publishes the manual (en/nl, HTML and PDF, landing page `Docs\site\index.html` with download button, features and the screenshots from `Docs\images`) to `https://mvanrijnen.github.io/RDCManagerX/` on changes in `Docs`. `Tools\site-layout.py` lays the manual pages out like a CHM viewer (contents tree from the h2/h3 headings, top bar with language switch and PDF); the app's own copy is unchanged. Help > Online manual opens the site in the UI language.
- **Security scans:** `.github/workflows/codacy.yml` (SARIF split per tool: code scanning accepts one run per category) and `devskim.yml`. Actions are pinned to commit SHAs with the version in a comment; `actions/checkout` always with `persist-credentials: false`.
- **Reproducible tsbridge build:** `.github/workflows/tsbridge.yml` rebuilds the DLL with the pinned toolchain and fails when its SHA-256 differs from `cTsBridgeSha256` or from the committed `tsbridge.dll.gz` (attests provenance on main).
- **Three release variants** (user decision 2026-12-08: portable, exe installer, MSI): the zip (portable), `RDCManagerX-<version>-setup.exe` (Inno Setup, `Installer\RDCManagerX.iss`: all users or only me, optional `.rdcx`/`.rdg` association) and `RDCManagerX-<version>-win64.msi` (WiX 5, `Installer\RDCManagerX.wxs`, per machine for Intune/GPO), built by `Tools\make-installers.ps1` from the same Release exe. The installers put `tsbridge.dll` and `WebView2Loader.dll` next to the exe; the exe prefers a copy next to itself when its SHA-256 matches its build (`TPinnedDll.Load` from mvrCommon, `TRdcTsBridge.EnsureLoaded`) and otherwise extracts the embedded one, so one exe serves all three. Stay on WiX 5 (6+ needs the OSMF EULA). The two installers refuse each other (same Program Files folder): the setup.exe checks the MSI's packed UpgradeCode under `HKLM\SOFTWARE\Classes\Installer\UpgradeCodes` (`InitializeSetup`), the MSI has a `Launch` condition on the Inno uninstall key `{AppId}_is1` in HKLM (tested 2026-12-08: an MSI left at 0% because a setup.exe install was in the same folder). Never change the Inno `AppId` or the MSI `UpgradeCode`. MSI version = `yy.mm.(dd*1000+xxx)`. Code signing (Certum open-source cloud certificate, SimplySign; user decision 2026-12-08): `Tools\sign.ps1`, called by both release scripts and by Inno Setup (`SignTool`, `SignedUninstaller`); thumbprint only in `RDCMX_SIGN_THUMBPRINT` or the git-ignored `Tools\signing.local.json`, never in git; without it nothing is signed and the build still works. `tsbridge.dll` stays unsigned (SHA-256 pin and reproducible build).
- **Package managers** (#30): `Tools\make-packages.ps1` generates the winget manifests (`Packaging\winget`), the Chocolatey package (`Packaging\chocolatey`, installs the MSI) and the Scoop bucket (`bucket\rdcmanagerx.json`, portable zip) from the published GitHub release (asset digests, MSI ProductCode read from the download); run it after every release and commit the result. Publishing is automated (#48, user decision 2026-12-20): `.github/workflows/packages.yml` runs on a published (non-pre-release) release, regenerates the files, submits the winget manifests with `wingetcreate submit` (pinned, SHA-256 checked; secret `WINGET_TOKEN`, classic PAT with `public_repo`) and pushes the `.nupkg` to community.chocolatey.org (secret `CHOCOLATEY_API_KEY`); each step is skipped without its secret; manual run with `workflow_dispatch` (tag, publish off = only generate). Never submit by hand next to it. The installers never contain the manifests.
- **GitHub releases** (user decision): never the bare exe, always a zip made with `Tools\make-release-zip.ps1` plus its `version.json` (`RDCManagerX-<version>-win64.zip` with the exe and LICENSE, in `Win64\Release`); tag `v<version>`; normal releases marked latest (no pre-release unless asked); publish with the `github` skill (command RELEASE or GITHUB), which always builds and uploads the setup.exe and msi too; SHA-256 of every asset and the exe in the notes.
- **Public repo:** keep real names, hosts and company references out of everything committed (docs, samples, PDFs; `Samples/` is git-ignored). Test data with fake secrets must not look like real keys (build them from pieces), or GitHub secret scanning flags them.

## Architecture

### RDP

- **`Source\Imports\MSTSCLib_TLB.pas`**: generated with `tlibimp -P -Hr- C:\Windows\System32\mstscax.dll`.
  - Hand patch after regenerating: `property ConnectWithEndpoint: POleVariant1` must become `OleVariant` (a tlibimp bug).
  - `TRdpSession.CreateControl` probes each CLSID with `CoCreateInstance` (12 → 9) before it constructs the `TOleControl`. The typelib lists classes that the DLL may not be able to create.
- **`RdcmX.SessionHost`**: `TRdcSessionHost` is the fixed window that holds one session's control and paints the status text.
- **`RdcmX.SessionBase`**: `TRdcSession`, the protocol-neutral base of every session (state `TRdcSessionState`, host, last error, events, virtual keep-alive/DPI/scale/input window). `TRdcSessionManager`, panes, tabs and session windows only use this; RDP-only things (settings, `DisplayInfo`) need an `is TRdpSession` check. `TRdcTerminalSession` is the second session type (see Local shells).
- **`RdcmX.Rdp.Session`**: `TRdpSession` (a `TRdcSession`) owns the control.
  - State machine and the resize debounce, starting only after `OnLoginComplete`. While the top-level window (main form or session window) is minimized nothing is sent (`IsWindowMinimized`, the timer polls until restore); `ApplyDisplayUpdate` then sends only a size that differs from the last one sent, so minimize/restore no longer resizes the remote desktop.
  - DPI scale factors, verification through `OnRemoteDesktopSizeChange`, and the reconnect fallback.
  - Every new connection gets a fresh ActiveX control (`RecreateControl` in `Connect` once the control had a connection): reusing it after a takeover or a failed auto-reconnect ended in access violations. Only the control is replaced, never the host. No keep-alive pulses while the control auto-reconnects (`FAutoReconnecting`).
  - The unit header lists the known uncertainties about ActiveX behaviour.
  - It hooks `WindowProc` so that `CN_KEY*` messages only reach the control's `TranslateAccelerator`. Otherwise VCL shortcuts, dialog keys and Alt would steal keys from the remote session. For the same reason the main form actions have no `ShortCut`; keys are handled in `tvServersKeyDown`.
- **`RdcmX.Sessions`**: `TRdcSessionManager` maps server to session.
  - All hosts live permanently in `pnlSession`; only `Visible` is toggled.
  - It frees sessions with a delay through a posted message, never inside their own events.
  - `BuildSettings` maps the effective model settings to `TRdpConnectionSettings`.

### Routes (providers), Tailscale and gateway

User docs: `README.md`. Manual test plan: `TESTPLAN.md`. Design and next steps: `TODO.md`.

- **Route providers** (`RdcmX.Routes`, user decision 2026-12-02: routes modular, one unit per route, no DLL plugins, no chains yet): `TRdcRouteProvider` + `TRdcRouteRegistry`. Each route is a unit that registers itself in its `initialization` and is listed in the dpr: `RdcmX.Route.Direct`, `RdcmX.Route.Gateway`, `RdcmX.Route.Tailscale`, `RdcmX.Route.WireGuard`, `RdcmX.Route.SshJump`. `TRdcSessionManager`, the route tab and the ping know routes only through `RdcmX.Routes`; the unit header says how to write a new provider.
  - The route id is the persisted value of `rdcmxRoute/route` (`TRdcxRouteSettings.RouteId`, constants `cRdcRouteDirect`/`Tailscale`/`Gateway`). An unknown id is an error in the tab (`RdcRouteProviderOf`), never a fallback to Direct.
  - Routes to the server itself override `ApplyRdpSettings` (Direct: the `.rdg` gatewaySettings; Gateway: the `TRdcGatewayDef`) and `CredentialContext`. Routes through a local forward override `UsesLocalEndpoint`, `EndpointKey` and `CreateEndpoint` and return a `TRdcRouteEndpoint` (async `Open`, `Revalidate`/`IsAlive` for reuse, `CredentialContext` after resolving, `PendingLoginUrl`).
  - The core enforces: endpoint address must be loopback (`TUrl.IsLoopbackIPv4` in `FinishEndpointConnect`), the authentication level for vault passwords, login URLs only https (`TShellHelper.OpenHttpsUrl`), secrets only through `IRdcSecretAccess`. The checks come from mvrCommon (`mvr.Core.Url`, no VCL, used by the tests; `mvr.Win.Shell`).
  - Route tab fields come from `DescribeFields` (`IRdcRouteFields`, every field with a hint; element names unique on the tab; a provider may add another section of the node with `UseSection`, Direct does that for `gatewaySettings`). Only the chosen route's fields are enabled.
  - `ReachesTargetDirectly` (Direct only) decides whether ping and the NetBIOS name check apply.
- **Connecting** (`TRdcSessionManager.BuildSettings`/`Connect`):
  - Route `Gateway`: `RdcmX.Route.Gateway` maps the `TRdcGatewayDef` (password from the vault for "own credentials"). `TRdpSession.ApplyGatewaySettings` raises when `GatewayIsSupported = 0`, so it never silently connects directly.
  - Routes with a local endpoint (Tailscale): `ConnectViaEndpoint` calls `TRdpSession.BeginPrepare` (state connecting, status text), `CreateEndpoint` + `Open` (Tailscale: `TRdcTailnetManager.Acquire`, check target, forward on `127.0.0.2:0`), then `FinishEndpointConnect` (credentials if deferred, `SetEndpoint`, `Connect`), or `PrepareFailed` (error stays in the tab).
  - One endpoint per session (`TRdcSessionRoute`): it lives until the session is released (tab closed), so reconnects reuse the forward (same `Key`, `IsAlive`, `Revalidate`). `ReleaseEndpoint` frees it; the endpoint's destructor removes the forward and releases the network.
  - `OpenPendingLogins` (timer) opens an endpoint's login URL in the browser (Tailscale interactive login) once per URL while it opens.
  - `DisplayName` keeps status texts on the real server name; `TRdcRouteEndpoint.StatusName` adds what the route resolved.
  - The Tailscale provider gets its `TRdcTailnetManager` and the settings.json opt-ins (`OnOptions`) from the main form (`RdcTailscaleRoute`); it is cleared before the manager is freed.
- **Certificates and NLA via 127.0.0.2**: there is no ActiveX property for the expected server name (`AuthenticationServiceClass` is only the SPN class). Expect a certificate-name warning; Kerberos falls back to NTLM. This is documented in the README.
- **Management screens**: `RdcmX.UI.Tailnets` (with "Test verbinding" through the same manager) and `RdcmX.UI.Gateways` (File menu, per selected file). They reach the vault through `IRdcSecretAccess`, which `TfrmMain` implements. Route tab: `TfrmProperties.BuildRoutePage` (choice list and fields from the registry, `TRdcRouteFieldsAdapter`).

- **WireGuard route** (issue #8; user decisions 2026-12-12: one tunnel per definition, SSH may use it, PowerShell remoting stays Direct): `RdcmX.Route.WireGuard` + `RdcmX.WireGuard` (no VCL: conf parser, validation, `RdcBuildWireGuardConfig`). Same bridge and C API as Tailscale (`TsNetCreate` with `"kind":"wireguard"`, `wg.go`: Tailscale's wireguard-go fork + netstack, user space, no driver/admin); the `TRdcTailnetManager` runs it under id `wg:<id>`. Definitions `TRdcFile.WireGuards` (`wireguards` in sidecar/.rdcx), managed in `RdcmX.UI.WireGuards` (File > WireGuard-tunnels: import wg-quick `.conf`, first `[Peer]` only; generate key via `TsWgGenerateKey`). Private key and PSK only in the vault, bound to id + endpoint + server public key (`WireGuardKeyTarget`/`WireGuardPskTarget`); host approval key `WireGuardHostKey` (server key + target IP). Targets only within AllowedIPs, names only through the tunnel's DNS, never system DNS. The fork does not roam: the server needs this peer without a fixed endpoint, the client always has the endpoint. Bridge version 2 functions (`TsNetAllowPid`, `TsWg*`) are bound optionally (`TRdcTsBridge.HasWireGuard`), so an older DLL still serves Tailscale.
- **SSH jump host route** (issue #49): `RdcmX.Route.SshJump` + `RdcmX.SshJump` (no VCL: validation, `RdcBuildSshJumpConfig`, host key answer). Same bridge (`TsNetCreate` with `"kind":"ssh"`, `ssh.go`: golang.org/x/crypto/ssh, one SSH connection per definition, a `direct-tcpip` channel per forward accepted by the same PID-checked loopback forwarder; never `ssh.exe -L`, see #44); the manager runs it under id `ssh:<id>`. Definitions `TRdcFile.SshJumps` (`sshJumps` in sidecar/.rdcx), managed in `RdcmX.UI.SshJumps` (File > SSH-jumphosts); auth password (keyboard-interactive fallback), key file (local absolute path, no UNC; OpenSSH/PEM, or PuTTY `.ppk` v2/v3 read by `ppk.go`: MAC always checked, Argon2id/Argon2i, no DSA), the OpenSSH agent pipe or Pageant (#54). Host key: before logon `TsSshProbeHostKey` (bridge version 4, bound optionally: `HasSshJump`) checks `%USERPROFILE%\.ssh\known_hosts`; unknown = `RdcApproveSshHostKey` (default Cancel), then that exact SHA256 fingerprint is passed as `approvedHostKey` and appended to known_hosts; changed = always refused; another key type than known_hosts lists = retry restricted to the known types, never a prompt. The password/passphrase is only sent after the key check, sits only in the vault (`SshJumpSecretTarget`: id + host:port + user + kind) and is asked in `RdcmX.UI.SshJumpPrompts` (remember unchecked). Host approval key `SshJumpHostKey` (fingerprint + target). Keepalive 30 s; a dead client is redialled on the next forward. Not yet tested against a real bastion.
- **SSH through a route with a local endpoint** (Tailscale, WireGuard, SSH jump host): `ConnectTerminal` → `ConnectViaEndpoint` (shared with RDP; `TRdcSessionRoute.SshOptions`) → `FinishTerminalEndpoint`: ssh.exe to `127.0.0.x:<port>` with `-o HostKeyAlias=<real host>` (`[host]:port` for another port) and `-o CheckHostIP=no`, so known_hosts still checks the real server, and `-o ClearAllForwardings=yes` (`TRdcSshOptions.NoForwardings`, #44): a LocalForward/DynamicForward from the user's ssh_config would open a localhost port any process could use to reach the server through the tunnel. The pseudo console starts ssh.exe suspended (`TRdcPseudoConsole.OnProcessCreated`), the endpoint allows that PID (`AllowProcess` → `TsNetAllowPid`, only a direct child of our process) and then resumes it. A jump host is refused with a tunnel route (ssh would reach it outside the tunnel).
- **Route per server/group**: section `rdcmxRoute` (`TRdcxRouteSettings`, inheritable, never in the `.rdg`): `Direct` (default; existing `gatewaySettings` from the `.rdg` keep applying), `Tailscale` (tailnetId, optional tailnetHost; empty = server host name), `WireGuard` (wireguardId, optional wireguardHost), `SshJump` (sshJumpId, optional sshJumpHost) or `Gateway` (gatewayId).
- **Definitions per file** (user decision: bound to the file, secrets are not): `TRdcFile.Tailnets` (`TRdcTailnetDef`) and `TRdcFile.Gateways` (`TRdcGatewayDef`), stored as `tailnets`/`gateways` at the top level of the `.rdcx` or the sidecar. A gateway's `TailnetId` is reserved for "gateway via tailnet" (not built).
- **Secrets only in the vault**, keyed by id: `TailnetAuthKeyTarget`, `TailnetStateKeyTarget` (random 32 bytes, base64), `GatewayTarget`. Emptying the vault or turning the option off therefore also drops them.
- **`Bridge\tsbridge`** (Go, `tailscale.com/tsnet`, c-shared, amd64 only): build with `Tools\build-tsbridge.cmd [test]` → `Bridge\bin\Win64\tsbridge.dll`. The script also writes `tsbridge.dll.gz`, which is embedded in the exe as RCDATA `TSBRIDGE` (`Source\TsBridge.rc`; the test project embeds it too via `Tests\TsBridgeTest.rc`). The user's launcher copies only the exe. An installed copy next to the exe with the right hash is used as is (setup.exe/MSI). Otherwise, at first use `TRdcTsBridge` extracts it to `%LOCALAPPDATA%\RDCManagerX\bin\tsbridge-<hash16>.dll` (temp file + `MoveFileEx`; re-extracted when the hash differs; old versions cleaned up), then verifies the hash under lock and loads it. All of that is `TPinnedDll` from mvrCommon (`mvr.Win.PinnedDll`, `Compression` Gzip), the same loader as `WebView2Loader.dll`. Without the resource it falls back to next to the exe. Loading from memory was rejected: an unreliable manual loader for a Go DLL, and it looks like malware to EDR. Separate DLL copies (post-build, Win64\Debug) are gone. Needs Go (`%LOCALAPPDATA%\Programs\go`) and mingw-w64 (winget WinLibs), in exactly the versions pinned in the script (`PIN_GO`/`PIN_GCC`/`PIN_LD`; it refuses others unless `TSBRIDGE_ALLOW_OTHER_TOOLCHAIN=1`). The build is reproducible (`-trimpath -buildvcs=false`, empty build ID, no PE timestamp; GNU ld derives the image base from the output name, so keep `tsbridge.dll`). When bumping Go or WinLibs, update the script's pins and the workflow's WinLibs URL/SHA-256 together. C API: `TsNetCreate/Up/GetStatus/AddForward/RemoveForward/Close`, `TsLastError`, `TsBridgeVersion`; text goes into caller buffers (return = bytes needed). Non-ephemeral state is AES-256-GCM with the state key from the vault plus DPAPI on top; a non-ephemeral network without a state key is refused. `TS_NO_LOGS_NO_SUPPORT` is set (no log upload); debug logging only to a file and always redacted.
- **Security rules (user request: "100% veilig")**:
  - Forwards bind loopback only, with `SO_EXCLUSIVEADDRUSE`, and accept only connections whose client side belongs to our own PID (`GetExtendedTcpTable`; mstscax runs in-process).
  - Targets are resolved only against tailnet peers (`resolveInTailnet`: MagicDNS name (FQDN or first label)/Tailscale IP/approved subnet route, never exit-node 0/0, never system DNS). The self-chosen `HostName` only matches with the opt-in `matchHostName`, and shared-in peers (other MagicDNS domain or `AltSharerUserID`) are skipped unless `allowShared`. Both opt-ins live in `settings.json` (`tailnetHostNameMatch`/`tailnetAllowShared`, keyed by `TailnetBindingKey`), never in the file: a file must not loosen this. `TsNetResolvedTarget` gives what the last check resolved to; the session status shows it. tsnet's `Dial` would otherwise `SystemDial` non-tailnet addresses.
  - Control URL must be https (http only to localhost), checked in Go and Delphi. Login URLs open only when they are https (`TShellHelper.OpenHttpsUrl`).
  - Secrets are bound to their server: the vault target contains a hash of the normalized control URL or the gateway `host:port`.
  - Values from files (localAddress, nodeHostName, controlUrl) are re-validated at use.
  - `tsbridge.dll` is pinned by SHA-256: `Tools\build-tsbridge.cmd` writes `Source\RdcmX.TsBridgeHash.inc`, so **rebuild the exe after rebuilding the DLL**. The file is hashed and loaded while held open without write/delete sharing, with `LOAD_LIBRARY_SEARCH_SYSTEM32`, so its imports come only from System32 (not from the user-writable extraction folder).
- **Tailscale security check** (issue #47, user request): button "Beveiliging controleren" in `RdcmX.UI.Tailnets` starts the network like "Test verbinding", then `TRdcTailnetManager.SecurityCheck` (background thread, holds an extra ref, uses only the handle) calls bridge version 3 `TsNetSecurityCheck`/`TsNetSecurityResult` (`Bridge\tsbridge\secaudit.go`): the packet filter rules for our own node (`DebugPacketFilterRules`: who may connect TO it; it needs none, any source on all ports = allow-all policy), tags, tailnet lock, shared peers, exit nodes, subnet routers, and optional TCP probes (22, 135, 445, 5985, 5986; targets resolved like a forward, max 16) to the file's servers on that tailnet, only after a question (default No). The bridge reports facts; `RdcmX.TailnetAudit` (no VCL, tested) judges them and always ends with "no guarantee"; `RdcmX.UI.TailnetAudit` shows the report. Never present it as proof that a tailnet is safe; a Tailscale API audit (read-only key) is a possible later step, not built.
- **`RdcmX.Tailscale`**: `TRdcTsBridge` loads the DLL lazily from the exe folder only and never calls `FreeLibrary`. `TRdcTailnetManager` refcounts nodes per id, runs `Up` in a background thread, and a `Release` during startup aborts it (orphan flag; the Up thread finishes the cleanup).

### Local shells (terminal tabs)

- **Protocol per server:** `rdcmxProtocol` (`TRdcxProtocolSettings`: `protocol` RDP/SSH/PSRemoting/Shell, `shell` cmd/powershell/pwsh, `startFolder`, `startCommand`). It does **not** inherit (read `Settings.Protocol`, never Effective) and is never in the `.rdg`; RDP = no own section. `TRdcSessionManager.Connect` dispatches to `ConnectTerminal` (`IsTerminal`: SSH, PSRemoting, Shell) or `ConnectRdp`. Shells are never pinged; for SSH and PowerShell remoting the ping's TCP fallback uses their port (`PingPortOf`). `TfrmProperties.SaveToNode` keeps the protocol section for every terminal type (it used to keep it only for Shell, so SSH silently became RDP again).
- **Properties per type** (user request): the Type tab is the first tab and the dialog opens on it (servers only, `BuildProtocolPage`). `ApplyProtocolLayout` shows only the tabs that matter (RDP: all but SSH and PowerShell remoting; SSH: General, Type, SSH, Route; PSRemoting: General, Type, PowerShell remoting, Route; Shell: General, Type) and disables fields that do not apply. Groups show every tab. A new tab or field that only applies to one type must be added to that mapping.
- **Start command and folder** (local shells, user request: e.g. several Claude Code sessions per project folder): the command goes to PowerShell as `-NoExit -EncodedCommand` (UTF-16LE base64, no quoting issues), to cmd as `/s /k "..."`; one line only; the folder must be a local absolute path (`~\`, `%VAR%` expanded, never UNC). A command from the file runs only after approval on this PC (`TfrmMain.ApproveStartCommand`, default No; `shellCommandApprovals` in `settings.json`, key = hash of shell + command + folder via `RdcShellApprovalKey`); entering or changing it in the properties dialog counts as approval (`ApproveEditedStartCommand`).
- **As administrator** (local shells only, `runAsAdmin` in `rdcmxProtocol`; user decision 2026-12-08, variant B "a separate elevated window", modelled on TreeSize asking to restart elevated): RDCManagerX itself stays unelevated. `TRdcSessionManager.ConnectTerminal` → `StartAdminShell` → `RdcStartAdminShell` (`RdcmX.AdminShell`, no VCL) starts this exe through UAC (`ShellExecuteEx` runas) with `/adminshell:<base64url JSON>` (shell, command, expanded folder, caption); no tab is created, UAC No = not connected. The dpr calls `RdcRunAdminShellIfRequested` (`RdcmX.UI.AdminShell`) before `CreateForm(TfrmMain)`: that instance shows only `TfrmAdminShell` (one `TRdcTerminalSession`, no files, vault or RDP), validates the request again with `RdcShellLaunch`, titles "Administrator:" only when `RdcIsProcessElevated`, and closes on a normal end. An elevated process uses its own WebView2 user data folder (`WebView2Admin`): WebView2 refuses a folder shared across elevation levels. Already elevated = a normal tab. `runAsAdmin` from a file needs approval like a start command (`RdcShellApprovalKey(..., aAdmin = True)`, a different key, so approving a normal start never approves an elevated one; own warning text in `ApproveStartCommand`); ticking it in the properties dialog counts as approval. Never make it a default. Mapped network drives are usually invisible to the elevated token (documented in the hint and manual).
- **SSH** (`RdcmX.Terminal.Commands`, no VCL): `ssh.exe` from `System32\OpenSSH` in a terminal tab; settings `rdcmxSsh` (`TRdcxSshSettings`, inherits: port, userName, identityFile, jumpHost). Host key checking is left to ssh and the user's known_hosts/ssh_config; RDCManagerX never passes an option that loosens it. Every value is validated (`RdcSshIsValid*`: no leading `-`, safe characters, the host after `--`; key file only a local absolute path, never UNC, because ssh would open it over SMB). Passwords are typed in the tab, never on the command line. Without a user name anywhere ssh.exe would silently use the Windows user name, so `ConnectTerminal` asks first (`OnAskSshUser` → `TfrmMain.AskSshUser` → `RdcmX.UI.SshUserPrompt`, like PuTTY's "login as:"; "remember" unchecked by default and written into the server's own `rdcmxSsh`, copying the inherited values first; a group connect reuses the typed group user name). Closing a terminal tab terminates its program at once (`TRdcPseudoConsole.CloseConsole`) before `ClosePseudoConsole`: ssh.exe reacted slowly to CTRL_CLOSE_EVENT and the UI waited up to 3 s. Route Direct, or a route with a local endpoint (see "SSH through a route"); other routes give an error in the tab.
- **PowerShell remoting** (`RdcPsRemotingLaunch`/`RdcPsRemotingScript`): Windows PowerShell or pwsh runs `Enter-PSSession` from a script passed with `-NoExit -EncodedCommand`; settings `rdcmxPsRemoting` (`TRdcxPsRemotingSettings`, inherits: `transport` https (default, 5986)/http (5985, WinRM encrypts with Kerberos/NTLM), `remotePort` (0 = default), `psAuthentication` Default/Kerberos/Negotiate only (never Basic or CredSSP), `remoteUser`, `configurationName` (JEA), `client`). Element names differ from other sections so the per-element hints (`ApplyFieldHints`) stay unambiguous. Values are validated and then single-quoted (`PsQuote`); with a user the password is read in the tab as a SecureString (`Read-Host -AsSecureString`). A failed connect exits with code 1, so the tab keeps the message. RDCManagerX never changes TrustedHosts. Only route Direct (user decision 2026-12-12: Kerberos/NTLM and the HTTPS certificate name do not work through 127.0.0.x without loosening checks). Not yet tested against a real WinRM server.
- **Pageant** (#54, `pageant.go`): Pageant 0.75+ serves the OpenSSH agent protocol on `\\.\pipe\pageant.<user>.<hex>`; the bridge lists the pipes and uses one only when the process serving it runs as the same Windows user (`GetNamedPipeServerProcessId` + token SID), never recomputing the name. SSH tabs: `rdcmxSsh/sshAgent` (default/pageant/none, inherits); with Pageant `SshOptionsFor` asks the bridge (`TsSshPageantPipe`, bridge version 5) and ssh.exe gets `-o IdentityAgent=//./pipe/...` (forward slashes, as `pageant --openssh-config` writes; validated by `RdcSshIsValidPageantPipe`); a `.ppk` key file is then not passed to ssh.exe (it cannot read it), without Pageant it is refused with the way out. `TestRealPageant` (Go, `RDCMX_PAGEANT_TEST=1`, only when Pageant is not running) checks our `.ppk` files and the pipe search against the real pageant.exe.
- **PuTTY import** (`RdcmX.PuttyImport`, no VCL; dialog `RdcmX.UI.PuttyImport`; Server menu "PuTTY-sessies importeren..."): reads `HKCU\Software\SimonTatham\PuTTY\Sessions`, only protocol ssh; host (also `user@host`), port, user and a key path validated like SSH (a `.ppk` comes with `sshAgent` = pageant and a note); proxy settings are reported, not taken over; passwords and trusted host keys (`SshHostKeys`) are never imported. Servers go to the subgroup `PuTTY` of the target group with an own `rdcmxSsh` section; a second import skips sessions already there (`RdcPuttyAlreadyIn`).
- **`RdcmX.Terminal.Session`**: `TRdcTerminalSession` (a `TRdcSession`), started with a `TRdcTerminalLaunch` (program, command line, caption, key for reuse). A `TEdgeBrowser` (alClient) inside the session host shows `Source\Terminal\terminal.html` (xterm.js inlined, `RdcTerminalPageHtml`, loaded with `NavigateToString`); JSON web messages both ways (`ready`/`resize`/`in`/`copy`/`paste` from the page; `out` (base64)/`paste`/`reset`/`focus` to it). Every other navigation is cancelled, new windows are refused, dev tools, context menu, zoom, browser accelerator keys and host objects are off; the page has a CSP `default-src 'none'`. The shell starts on `ready`; exit code 0 = normal end (tab closes), another code keeps the tab with a closing line. Programs are started by full path (System32, `%ProgramFiles%\PowerShell\7`), never through the search path. Never log terminal input.
- **`RdcmX.ConPty`**: `TRdcPseudoConsole` (`CreatePseudoConsole`, imported `delayed`). `STARTF_USESTDHANDLES` with empty handles is required: otherwise a child inherits our redirected standard handles and its output never reaches the pseudo console (found by the test). A reader thread buffers output and queues one drain; on exit the waiter lets output settle (ConPTY renders asynchronously) before the console is closed. No VCL: tested in `Tests\RdcmX.Tests.Terminal.pas`.
- **WebView2**: `WebView2Loader.dll` (Microsoft, from NuGet) is embedded (RCDATA `WEBVIEW2LOADER`, `Source\Terminal.rc`) and loaded through `mvr.Win.PinnedDll` (mvrCommon; extract to `%LOCALAPPDATA%\RDCManagerX\bin`, SHA-256 `cWebView2LoaderSha256` in `RdcmX.WebView2`, load by full path with `LOAD_LIBRARY_SEARCH_SYSTEM32`), then `Winapi.EdgeUtils.SetWebView2Path` points the VCL to that path. User data folder: `%LOCALAPPDATA%\RDCManagerX\WebView2`. Needs the Evergreen WebView2 Runtime. Versions, hashes and the update procedure: `Source\Terminal\README.md` (the files are `-text` in `.gitattributes`).
- **Testing the UI from a script:** start the exe with `APPDATA` pointed to an empty folder that holds only `RDCManagerX\settings.json` with `{"checkForUpdates": false}`: every start with a fresh profile would otherwise fetch `version.json`, and those downloads are the user's estimate of daily users. With the user's own profile the app reopens the user's files and keystrokes can connect real servers (happened once, 2026-12-02). Never send global keystrokes (`keybd_event`/SendInput) while the user is working at the PC: `SetForegroundWindow` then fails and the keys go to the user's own window (happened 2026-12-02). Ask the user to test instead.

### Reachability (ping)

- **Setting:** `rdcmxRoute.ping` (route tab, inherits from file/group; default off). It applies only to route Direct, because Tailscale and gateway targets are not directly reachable from this PC.
- **`RdcmX.Ping`:** `RdcCheckHost` tries ICMP echo (`IcmpSendEcho`, no admin needed) and, if that fails, a TCP connect to the RDP port, because Windows often blocks ICMP. It is IPv4 only.
- **`TRdcPinger`:** a thread that runs a round every 30 s with `TParallel.For` and delivers results via `TThread.Queue(Self, ...)`. `Destroy` calls `RemoveQueuedEvents`.
- **Main form:**
  - `UpdatePingTargets` runs on open/close/`MarkModified`, and only pushes when the target set changed.
  - `PingResultsArrived` updates the icons.
  - A server not in a session has a tinted server icon (`TintedPixels`; user request): blue `ciServer` means no ping or no result yet, green `ciServerOnline` means reachable, red `ciServerOffline` means not reachable. Orange `ciServerWrongHost` means reachable by name, but the NetBIOS node status (UDP 137, `RdcNetBiosName`, like `nbtstat -A`) on that address returns a different computer name. That points to a stale DNS A record (typical when DHCP hands the address to another device and DNS scavenging is off). With no NetBIOS answer the identity is not checked, and servers entered by IP are skipped. Sessions keep the untinted icon with a coloured dot.
  - The status bar shows "online (n ms)" or "niet bereikbaar (sinds hh:nn)" for the selected server.


### Help and hints

- **Help > Online manual (F1):** `ShowOnlineManual` opens the manual site in the UI language. The manual is not embedded in the exe: the CHM and the embedded HTML fallback were dropped (user decision 2026-12-08); do not bring them back without asking.
- **Building the manual:**
  - The sources are `Docs\RDCManagerX-Handleiding.html` (Dutch) and `Docs\RDCManagerX-Manual.html` (English). **Keep both in sync**: every change goes into both.
  - `Tools\build-help.ps1` prints both PDFs via Edge (`--print-to-pdf`, no header/footer so no local path ends up in them). After changing the manual: run it and commit the PDFs; the site follows through `pages.yml`.
- **Hints (user request: clear explanations everywhere):**
  - DFM controls and their labels have `Hint`, and each form has `ShowHint = True`.
  - Generic section pages get their hints via `TRdcSectionPage.SetHint` (`TfrmProperties.ApplyFieldHints`, keyed by element name); the inherit checkbox also has one.
  - Tree tooltips (`UpdateTreeHint`/`ServerHint`):
    - for a server: session state, reachability, last seen, last check and the comment;
    - for groups: the number of servers reachable.
  - New fields need a hint too.

### Model and storage

- **`RdcmX.XmlTree`**: a lightweight element tree plus a writer that copies RDCMan's .NET XmlWriter output:
  - UTF-8 BOM, CRLF, 2-space indent;
  - `<x />` for empty elements;
  - no trailing newline;
  - escaping of `& < >`.
- **`RdcmX.Model`**: `TRdcFile` > `TRdcGroup` > `TRdcServer`.
  - **Server fields**: `Name` = host name, `DisplayName` is optional, and `Caption` is the display name with fallback to `Name`.
  - **Properties and settings sections are stored as XML elements with typed accessors.** This keeps unknown elements, unknown enum values and partial sections intact on round-trip.
  - **Sections**, in rdg order: logonCredentials, connectionSettings, gatewaySettings, remoteDesktop, localResources, securitySettings, displaySettings, encryptionSettings, plus `rdcmx` (RDCManX extras, never written to `.rdg`).
  - **Inheritance:**
    - A missing section means inherit.
    - A missing child element inside an own section means the RDCMan default; it does not inherit.
    - `Effective*` falls back to `AppDefaults`.
  - **`ResolveLogon`/`SplitLogon`** handle `DOMAIN\user`, `.\user`, UPNs and `scope="File"` profile references.
  - **Paths** use the `<favorites>` format (`root name\group\...\caption`). `Path(True)` adds `#n` for duplicate captions. `FindByPath` resolves both forms.
  - Defaults and enum values marked `ONZEKER` are not confirmed; verify them against a reference file from RDCMan.
- **Storage units:**
  - `RdcmX.Storage.Rdg`: bytes ↔ model, read through MSXML (`Xml.XMLDoc`) and written through `TRdcXmlWriter`. Unknown elements are kept with an anchor (the preceding known element).
  - `RdcmX.Storage.Sidecar`: `<file>.rdg.rdcx.json` with the RDCManX extras.
  - `RdcmX.Storage.Json`: `.rdcx` with `formatVersion` 1.
  - `RdcmX.Storage`: `IRdcFileStorage`/`TRdcStorage` handles the choice by extension, atomic save (`TAtomicFile` from mvrCommon: `.tmp` + `MoveFileEx`; `settings.json` is saved the same way), a one-time `.bak`, and detection of external changes by timestamp plus SHA-256, with a callback.

### UI

- **`RdcmX.UI.Main`**:
  - Left side: `pnlLeft` with the search box (`sbSearch`, Ctrl+F) and the tree. Right side: `pnlSession`, the session area, managed by `RdcmX.UI.SessionPanes`.
  - The search box filters the tree on caption or host name, keeping the groups above each match. With text in it, its button is a cross that clears the search (`RdcmX.UI.SearchBox`, an interposer for `TSearchBox`, listed after `Vcl.WinXCtrls`; user request).
  - While a filter is active, every group is expanded but the expand state is not written to the model (`FFilter`).
  - The tree has no lines and uses hover highlighting and full-row selection. Its item height (26 px at 96 DPI) is set in `RebuildImages`, because a handle recreate resets it.
  - The File menu covers new, open (also from the command line), recent files, save, save as (converts between `.rdg` and `.rdcx`), save all and close.
  - Each open file is a root node; `*` marks unsaved changes. Every model change in the UI must call `MarkModified`.
  - Files that were open at exit are reopened at startup. Files on the command line (a shortcut per environment, user request 2026-12-08) open instead of those, and then `FinalizeForm` leaves `openFiles` alone (`FCommandLineFiles`); `/title:"..."` adds a suffix to the caption and `Application.Title`; without it the command-line file names without folder and extension are the suffix (`ApplyTitleSuffix`, display only, control characters dropped, max 80). Recent and open files are kept in `%APPDATA%\RDCManagerX\settings.json` (`RdcmX.AppSettings`).
  - Window layout is stored per monitor configuration (`MonitorConfigKey`) and restored with `SetWindowPlacement`, called twice to handle DPI changes. It covers position, size, maximized and the tree width in 96-DPI units.
  - The tree is sorted alphabetically with groups first (`CompareTreeNodes`). This is display only; the model and file order stay unchanged.
- **Local resources**: `RdcmX.Sessions.BuildSettings` maps the effective `localResources` to `TRdpConnectionSettings`, and `TRdpSession.ApplyConnectSettings` sets them on the control. This covers clipboard, drives, printers, ports, smart cards, PnP devices, audio and the keyboard hook. The enum order matches the control values.
- **`RdcmX.UI.Properties`**: the properties dialog.
  - The DFM holds the General tab (with Wake-on-LAN for servers) and the Logon tab (custom credentials or a file profile).
  - Every other section is a generic tab built in `BuildSectionPages` with **`RdcmX.UI.SectionPage`**. Each field maps to one XML element (text, number, bool or choice).
  - One tab can cover several sections (`AddSection`/`UseSection`), all under a single inherit checkbox.
    - **Weergave** = `rdcmx` (mode, scale, wait time, fallback) + `remoteDesktop` (fixed size, colour depth) + `displaySettings` (smart sizing).
    - Thumbnail settings are not shown, but they are kept for RDCMan.
    - `sameSizeAsClientArea`/`fullScreen` are derived from the display mode on save, but only when the mode changed.
  - A section that inherited when the dialog opened and was not touched keeps inheriting.
  - Saving writes only fields whose value actually changed. Unknown enum values and missing elements therefore survive an unchanged OK.
  - Unchecking "inherit" on an empty section copies the inherited values as the starting point.
  - Choosing a display mode on the "Dynamische resolutie" tab also sets `sameSizeAsClientArea`/`fullScreen` on the Remote desktop tab, if that tab has own settings.
- **`RdcmX.UI.Profiles`**: manages the `<credentialsProfiles>` of a file (File > Credential-profielen).
  - Renaming a profile updates every reference (`TRdcFile.RenameProfileReferences`, scope="File" in logon and gateway sections).
  - A profile that is still referenced cannot be deleted.
- **`RdcmX.WakeOnLan`**: sends the magic packet as a UDP broadcast.
  - The MAC address, broadcast address and port live in the `rdcmxHost` section (`TRdcxHostSettings`, never in the `.rdg`). This section does **not** inherit: read it from the server's own `Settings.Host`, never through `Effective`.
- **`RdcmX.UI.CredentialPrompt`**, **`RdcmX.UI.Icons`**.
- **Connect settings**: `BuildSettings` also maps:
  - connection: console/admin session, start program, load-balance info;
  - gateway: host, bypass local, cred sharing, creds source, user/domain. For route Direct (the `.rdg` gatewaySettings) it never passes a gateway password, so Windows prompts for it when needed. Only route Gateway with "own credentials" passes a password, and that one comes from the vault.
  - `TRdpSession.ApplyConnectionOptions`/`ApplyGatewaySettings` set these on the control.

### Critical pitfalls

- **Never change the VCL `Parent`** of the RDP `TOleControl` or its `TRdcSessionHost`, and never recreate a window handle that contains them. Doing so recreates the window handle and kills the session.
  - The tab strips (`RdcmX.UI.TabStrip`) deliberately do not contain the hosts.
  - Undock and fullscreen move the host with `Winapi.Windows.SetParent`.
- **Never call Connect/Disconnect/Reconnect, or free a session, synchronously inside RDP event handlers.** Use the posted messages instead.
- **Source files must be UTF-8 with BOM.** Without a BOM the compiler reads them as ANSI and non-ASCII literals (`·`, `ë`) show up garbled (`Â·`).
- **Split session area** (`RdcmX.UI.SessionPanes`, View menu):
  - Modes: one pane; two side by side or stacked, with a draggable splitter; or a grid of 4 (2x2) or 8 (4x2) equal panes.
  - Each pane has its own tab strip: **`RdcmX.UI.TabStrip`**, a custom-painted flat tab bar with close buttons that replaces TTabControl.
    - It takes its colours from `TStyleManager.ActiveStyle`, not from `StyleServices(Self)`. The control has `StyleElements = []` and would otherwise get system colours.
    - The accent line under the selected tab marks the active pane.
  - Every control lives in `pnlSession`: the tab strips, the splitter, the placeholders and all RDP hosts. Hosts use `Align = alNone`. `TRdcSessionManager.ShowServers(servers, rects)` positions them; their VCL Parent never changes.
  - `OnPlaceHost` sets the host's position before Connect, because the initial resolution follows the host size.
  - A click inside a session activates its pane: `TRdcSessionHost.OnActivated` via `WM_PARENTNOTIFY`.
  - Clicking an empty pane makes it active.
  - A tab moves by dragging it to another tab strip or empty pane, or through the tab menu ("volgend vak").
  - Dragging within its own strip reorders it live (`ReorderDraggedTab`; it moves only once the cursor would be on the dragged tab after the move, so tabs of different widths do not flip back and forth). Tab widths fit the caption (`TRdcTabStrip.TabWidths`), and the caption is the host without domain unless a display name is set (`TabCaptionOf`).
  - The session area colours follow the theme: `TRdcSessionPanes.ApplyColors(IsActiveStyleDark)`.
  - `settings.json` stores `splitMode` and `splitRatio`.
- **Theme** (`mvr.UI.Theme` from mvrCommon, View > Thema): System/Light/Dark, stored as `theme` in `settings.json`.
  - Styles are the `.vsf` files in `3thParty\mvrCommon\styles`, embedded as `VCLSTYLE` resources by `Source\Styles.rc` (not `Custom_Styles` in the dproj).
    - Light is "Windows11 Modern Light" (taken from the Delphi Skia4Delphi sample).
    - Dark is "Windows11 Modern Dark" (from GetIt). A style that is not embedded falls back to the plain "Windows" style.
    - Light and Dark are the same Embarcadero pair (version 2.0), so they differ only in colour.
    - `Vcl.Styles` must be in a uses clause, otherwise the embedded styles are not registered.
    - **Do not save Project Options > Appearance.** The IDE would write its own `Custom_Styles` list into the dproj and embed styles twice.
  - **`TStyleManager.SetStyle` recreates every window handle** (tested), which would kill RDP sessions. The theme is therefore set in the dpr before `CreateForm` (`ApplyStartupSettings`).
  - At runtime the theme only switches when no tabs are open; otherwise it applies at the next start. The same applies to System when Windows switches (`WM_SETTINGCHANGE` "ImmersiveColorSet").
  - The RDP host, `pnlSession` and the placeholder have `StyleElements = []`.
- **UI tests via scripts**:
  - The main menu is not the form's menu (`Form.Menu` is empty). It is a toolbar menu (`tbMenu.Menu = mmMain`) above the tree, so the session area starts directly under the title bar. Script tests therefore click the `TToolBar` buttons.
  - With a VCL style active the menu bar is drawn by the style, so `GetMenu` finds nothing. VCL also adds `&` accelerators automatically (e.g. `B&eeld`).
  - Menu commands work via `WM_COMMAND` with the item IDs. Those IDs are the same for every run of the same build.
  - Keystrokes via SendKeys often do not arrive, because a background process does not get the focus.
- **Connected** (user request): a third shortcut section at the very top with every server whose session is connecting or connected (`TRdcSessionManager.ConnectedServers`); `UpdateConnectedSection` (queued from `SessionsStateChanged`) rebuilds the sections only when that set changes. Delete is disabled there (the entry is the server itself).
- **Favorites and Recent** (`RdcmX.Shortcuts`; settings `favorites`, `recentServers`, `recentServerCount`) are client settings and are never written to the file.
  - Favorites are stored per file; Recent holds the last N connected servers (N is set in Options; a group connect does not add to it).
  - Entries are stored as file plus `Path(True)`. While a file is open, an entry points to the server object itself, so renaming or moving a server does not break it; paths are refreshed when saving or closing.
  - In the tree they appear as extra root nodes with `TRdcTreeShortcut` as `Data` instead of a `TRdcNode`. Always go through `NodeOfTreeNode`/`SelectedNode`, which map a shortcut to the real server.
  - Shortcut nodes cannot be renamed or dragged. Delete only removes the entry from its list.
- **Duplicate server** (user request 2026-12-08, Ctrl+Shift+D; Ctrl+D is Disconnect): `TRdcServer.Duplicate` copies properties, all settings sections and unknown elements but never `rdcmxAdItem` (an AD refresh would take the copy for the original); `DuplicateSelectedServer` opens the copy in the properties dialog (OK adds it to the same group, Cancel frees it) and approves a copied start command only when it was changed there.
- **Connect a group**: the credentials are asked once and reused for every server in the group, including subgroups (`FBatch*`). The password is kept only during the loop. The sessions are spread over the panes.
- **Detach / fullscreen** (`RdcmX.UI.SessionWindow`, tab menu):
  - `TRdcSessionManager.Detach` moves the host with `Winapi.Windows.SetParent` into a separate window. The VCL Parent stays `pnlSession`, and `ShowServers` skips detached hosts.
  - Switching between window and fullscreen moves the host to a **new** window. Never change the border style of an existing window: that recreates its handle and would destroy the host along with it.
  - Closing a session window re-docks the session; it does not disconnect.
  - **Flicker:**
    - The buttons are TSpeedButtons, because a TButton cancels its click when the RDP control takes the focus back.
    - The host area (`TRdcHostArea`) uses `WS_CLIPCHILDREN` and fills only the area the session does not cover.
    - While the window border is dragged (`WM_ENTERSIZEMOVE`..`WM_EXITSIZEMOVE`) the session keeps its size and gets one new size on release.
    - On detach the host is placed in the window before it is shown.
  - Before a session is freed, and in `FinalizeForm`, every host is re-attached first (`Reattach`/`DockAllServers`).
- **Desktop scale**: `rdcmx` element `desktopScale`, where 0 means automatic (it follows the monitor DPI).
  - It can be set per server or group under Properties > Dynamische resolutie.
  - For one open session it can also be changed through the tab menu "Schaal" (`TRdpSession.SetDesktopScale`).
  - In dynamic mode the change is applied immediately via `UpdateSessionDisplaySettings`; in the other modes it takes effect at the next connect.
  - `EffectiveDesktopScale` replaces `DesktopScaleFromDpi` wherever a scale is sent.
- **Experience tab** (`rdcmxExperience`, `TRdcxExperienceSettings`, inherits, never in the `.rdg`; user request): connection speed (`NetworkConnectionType`, Auto = 7 with `BandwidthDetection`), the six mstsc "allow" options (`PerformanceFlags`, computed in the model; `PresetFor` sets the check boxes per speed like mstsc), persistent bitmap caching, `EnableAutoReconnect`, and *Keep session active*: `TRdcSessionManager.PulseIdleSessions` (every 2 min) calls `TRdpSession.KeepAlivePulse` (a 1-pixel mouse move posted to the control's `IHWindowClass` input window, ONZEKER) for logged-in sessions without the keyboard focus, or all when this PC has been idle for a minute; `keepAliveInterval` (60 s) is set for every session, so a connection that died on the way is detected and auto-reconnect starts. Pulses are logged (debug log). A session that stays black after idle while connected was traced to the target PC (screen saver + WDDM display driver for RDP); `Tools\rdp-check.ps1` (read only) and `Tools\rdp-blackscreen-fix.ps1` (backup, `-Undo`) are run on the target and documented under Troubleshooting. Whether the posted mouse pulse counts as input on the server is not confirmed yet.
- **Active Directory link** (user request): section `rdcmxAd` (`TRdcxAdSettings`) on a group, does **not** inherit (no inherit box: `TRdcSectionPage.HideInherit`; empty OU = no own section, like Wake-on-LAN; read `Settings.Ad.IsLinked`, never Effective). `RdcmX.AdLdap` queries OUs and computers via ADSI/ADO (`ADsDSOObject`, late bound, current Windows account, secure + signing + sealing) in a background thread (`TfrmMain.RefreshAdGroup`, result via `TThread.Queue` behind `FAdGuard`, group found back by path). `RdcmX.AdSync` turns the result into normal groups/servers marked with their DN (`rdcmxAdItem`), matched on DN at the next refresh; gone = removed unless busy (open session) or a group that still holds other nodes; manual nodes are never touched; a nested linked group is skipped; only OUs holding an included computer (after the disabled/name filters, at any depth) become groups. `dNSHostName` is validated (`RdcAdCheckHostName`: host name characters, no port, dotted names must end with the OU's DC= domain or a configured `dnsSuffixes` entry); invalid ones are skipped. The result lists added/renamed/removed/skipped names; a manual refresh shows them (`ShowAdSyncSummary`). Name filter validated (`RdcAdIsValidNameFilter`), at most 5000 entries, 60 s timeouts; the query question shows the real target (`RdcAdTargetOf`: an empty server means the domain of the OU's DC= parts) and warns for IP addresses or servers outside this PC's domain. The first query per server + OU asks once per PC (`adApprovals` in `settings.json`); refresh on open only for approved ones.
- **Redirection warning** (`RdcmX.Redirections`, security review point 10): opening a file whose effective settings share drives, ports, printers, PnP devices or the microphone, set a start program, the keyboard hook "Remote" or keep session active shows one warning per fingerprint (file name + findings; `acceptedRedirections` in `settings.json`, newest 200). Saving a file accepts its fingerprint. Smart cards are left out (on by default in RDCMan).
- **Options dialog** (`RdcmX.UI.Options`, File > Opties...): app settings such as the number of recent servers, the theme and automatic saving.
- **Update check** (mvrCommon `mvr.Win.UpdateCheck`/`mvr.Core.UpdateCheck` with `cRdcGitHubRepo` in `RdcmX.UI.Main`, user request; settings `checkForUpdates` (default on), `lastUpdateCheck`, `announcedVersion`): at startup at most once a day, and via Help > "Controleren op updates...", first the release asset `github.com/mvanrijnen/RDCManagerX/releases/latest/download/version.json` (written by `make-release-zip.ps1`, uploaded with every release; its download count = number of update checks, recorded per day by `.github/workflows/stats.yml` in `downloads.csv` on the orphan branch `stats`; redirects https only, final URL must be github.com or *.githubusercontent.com, `TUpdateCheck.IsAllowedDownloadUrl`), falling back to the API `api.github.com/repos/mvanrijnen/RDCManagerX/releases/latest` (no redirects), in a background thread (result via `TThread.Queue` behind `FAdGuard`). WinHTTP imports declared `delayed` in `mvr.Win.Http` (Delphi's `Winapi.WinHTTP`/`THTTPClient` import winhttp.dll statically: DLL planting). Answer max 1 MB, the version must be numeric (`TAppVersion`; tag `v<yyyy.mm.dd.xxx>`), the page opened through `TShellHelper.OpenHttpsUrl`, the page opened is only this repo's release page (otherwise `/releases/latest`). Nothing is downloaded or run. At startup a newer version is announced once per version (dialog, default Yes = open page); the status bar shows it too.
- **Automatic saving** (setting `autoSave`, off by default):
  - `MarkModified` → `ScheduleAutoSave`. The modified files that have a file name are saved after 2 seconds of quiet.
  - A new file without a name is still asked about when closing.
  - Saving is postponed while the tree is in rename mode.
  - With the setting off, unsaved changes are asked about when closing, as before.
- **Never keep a `TTreeNode` reference across a message loop without the remap.** The VCL recreates the tree's window on every `WM_SYSCOLORCHANGE` (`TCustomTreeView.CMSysColorChange`; e.g. when the PC is taken over through mstsc, so the console session becomes an RDP session) and then frees every `TTreeNode` and builds new ones with the same `Data`. `RdcmX.UI.TreeView` (interposer, listed after `Vcl.ComCtrls`) fires `OnNodesRecreating`/`OnNodesRecreated`; `TfrmMain.TreeNodesRecreated` rebuilds `FTreeNodes` and the section headers from `Data` and sets the row height again. Without it the next state change wrote into freed nodes (access violations at "Verbinden", reproduced 2026-12-10 by sending `WM_SYSCOLORCHANGE`). A new `TTreeNode` field must be cleared and remapped there too.
- **Do not use `RightClickSelect` on the tree.** The VCL only marks the node temporarily, and the popup action then runs on the previous selection. `tvServersContextPopup` → `SelectNodeForContextMenu` really selects the clicked node.
- **Line endings must be CRLF.** RAD Studio warns about LF-only files. When patching files with scripts, write `\r\n`.
- **In `.pas` patches written from Python, escape backslashes in Delphi strings (or use raw strings).** `\100` or `\b` otherwise silently becomes another character.
- **Units: `initialization` comes after all method implementations.** Methods added after it produce misleading parse errors.
- **The UI cannot be driven fully through UI Automation.** VCL TTreeView items and TPageControl tabs are not exposed. Use focus plus type-ahead, Alt+Enter and Ctrl+Tab, and take screenshots with PrintWindow.
- **DLL planting:** `mvr.Win.DllSearch` (mvrCommon) must stay the first unit in the dpr uses clause (its initialization restricts DLL loading by name to System32). Declare new imports of non-KnownDLLs `delayed` (with `{$WARN SYMBOL_PLATFORM OFF}`); `version.dll`, `winspool.drv` and `wtsapi32.dll` are static RTL/VCL imports that cannot be delayed; therefore the app warns at startup when it runs from the Downloads folder (`WarnIfStartedFromDownloads`), and README/manual say to use a folder of its own.
- **Delphi `{ }` comments end at the first `}`.** Unit headers that contain JSON examples must use `(* *)`.

## Coding style (mandatory)

- Uses clauses grouped in this order: `Winapi.*`, `System.*`, `Xml.*` (right after System), `Data.*`, `FireDAC.*`, `Vcl.*`, `FMX.*`, third-party, own shared libraries, project units. Sort each group alphabetically (case-insensitive).
- Always use full namespaced unit names.
- Do not wrap lines at 80 chars; long lines are fine.
- Prefix locals with `l`, fields with `F` and parameters with `A`.
- Keep event handlers thin: click events, `OnExecute` of actions, form events and other handlers contain hardly any code. They only call a named procedure or function (for example `actDeleteExecute` → `DeleteSelectedNode`).
- Access ActiveX interfaces only through `Supports(...)`.
- No modal dialogs from RDP events.
- Never log passwords or other secrets.

## mvrCommon (shared code)

<!-- mvrCommon:begin (maintained by 3thParty\mvrCommon\tools\setup-consumer.ps1) -->
- Shared units, tools and rules come from **mvrCommon** (https://github.com/mvanrijnen/mvrCommon), a git submodule
  at `3thParty\mvrCommon` that tracks branch `stable`. Clone with `git clone --recurse-submodules`, or run
  `git submodule update --init` after a plain clone.
- Before writing a helper (log, atomic file write, version compare, update check, crypto, HTTPS GET, autostart,
  theme, worker thread, console host, URL checks, login throttle), look in `3thParty\mvrCommon\docs\units.md`
  and use the shared unit. Unit search path: `3thParty\mvrCommon\src\core` (cross-platform), `...\src\win`
  (Windows), `...\src\ui` (VCL).
- Changes to shared code are made in mvrCommon itself (its `CLAUDE.md` has the rules), never in a local copy.
  The `/mvrcommon` skill (`.claude\skills\mvrcommon`) has the steps for status, update and changes.
- **When to add something to mvrCommon:** when a second project needs it, or the same code already exists in two
  projects; and always for a fix in code that is general by nature. Keep it in the project when it carries app
  knowledge (names, schemas, settings, paths) or is tied to a third-party library that a project vendors itself
  (MARS, Indy, mORMot). In doubt: keep it local and add a candidate line under "Not (yet) shared" in
  mvrCommon's `docs\units.md`.
- Commit only submodule pointers that are on mvrCommon's `stable` branch, each in its own commit.
- UI texts of mvrCommon units: the .rc embeds `3thParty\mvrCommon\lang\en.po` as `MVR_LANG_EN RCDATA` next to the
  project's own `LANG_EN` (only when the project uses `mvr.Core.Lang`).
<!-- mvrCommon:end -->
