# Building RDCManagerX

**English** | [Nederlands](BUILDING.nl.md)

This page explains how to build RDCManagerX from source: the app itself, the tests, the Tailscale bridge DLL, the
English translation and the manual. Back to the [README](README.md).

## What ends up in the exe

RDCManagerX is a Delphi VCL application for Windows x64. Everything it needs is embedded in one exe:

| Resource | Source | Built by |
|---|---|---|
| Tailscale bridge (`TSBRIDGE`) | `Bridge\bin\Win64\tsbridge.dll.gz` via `Source\TsBridge.rc` | `Tools\build-tsbridge.cmd` |
| English UI texts (`LANG_EN`) | `Source\Lang\en.po` via `Source\Lang.rc` | `Tools\i18n.cmd` (mvrCommon `i18n.py`; you translate) |
| mvrCommon UI texts (`MVR_LANG_EN`) | `3thParty\mvrCommon\lang\en.po` via `Source\Lang.rc` | mvrCommon |
| Light and dark theme (`VCLSTYLE`) | `3thParty\mvrCommon\styles\*.vsf` via `Source\Styles.rc` | mvrCommon |
| Version info | `Source\Version.rc` | mvrCommon `NextVersion.ps1` (`version.config.json`), on every build |

The generated files (`tsbridge.dll.gz`, the hash include, `en.po`, the manual PDFs) are committed. **A fresh clone builds
with Delphi alone**; the other tools are only needed when you change the part they build.

## Requirements

| Part | Tool | Needed |
|---|---|---|
| App and tests | Delphi 13 Florence (RAD Studio 37.0), Win64 platform; DUnitX comes with it | always |
| UI texts | Python 3 | when you change user-visible texts |
| `tsbridge.dll` | Go `go1.27.4` and WinLibs GCC 16.2.0 (MinGW-w64 14.0.0 UCRT, POSIX threads, r3) | only when you change `Bridge\tsbridge` |
| Manual PDFs | Microsoft Edge | only when you change the manual |

Tested with Delphi 13 Florence. Other Delphi versions and editions have not been tried.

## App and tests

From a command prompt in the project folder:

```
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild RDCManagerX.dproj /t:Build /p:Config=Release /p:Platform=Win64 /nologo /v:minimal
msbuild Tests\RDCManagerXTests.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /nologo /v:minimal
Tests\Win64\Debug\RDCManagerXTests.exe --exitbehavior:Continue
```

Or open `RDCManagerX.dproj` (and `Tests\RDCManagerXTests.dproj`) in the IDE.

- The exe goes to `Win64\Release\RDCManagerX.exe` (or `Win64\Debug`). The build must give **no warnings and no hints**.
- The tests are DUnitX console tests and never touch Windows Credential Manager. Run one test with
  `--run:RdcmX.Tests.Storage.TStorageTests.RoundTripIsByteIdentical`. RDP behaviour itself has no automated tests;
  see `TESTPLAN.md` for the manual test plan. Start the app with `/debuglog` to write
  `%LOCALAPPDATA%\RDCManagerX\debug.log`.
- **Crashes:** with `/debuglog` every unhandled exception goes into the log with its address
  (`RDCManagerX.exe+$offset`) and stack. The Release build also writes `Win64\Release\RDCManagerX.map`; keep it
  with that build (it stays local and is never part of a release) and resolve the log with
  `python Tools\map-lookup.py Win64\Release\RDCManagerX.map debug.log`.
- **Version number** `yyyy.mm.dd.xxx` (xxx = build of the day). mvrCommon's `tools\Version.targets` runs its
  `NextVersion.ps1` before the resource compiler, with the settings in `version.config.json` (scheme `date`, counter
  `daily`): it increments `BuildNumber.json` and writes `Source\Version.rc`. Leave "Include
  version information" off in the project options, otherwise the exe gets two version resources.
- **DCU folder:** `3thParty\mvrCommon\tools\DcuOutput.props` puts the `.dcu` files in `$(DCUFolder)\<version>\<project>\<platform>\<config>`
  when the IDE variable `DCUFolder` is set, otherwise in `.\Win64\<config>\dcu`.
- **After the build** `Tools\afterbuild.cmd <config> <exe>` runs, if present. In the repository it is empty. Use it
  for a local copy (for example the Release exe to a share) and keep it out of git with
  `git update-index --skip-worktree Tools/afterbuild.cmd`. If the copy fails, the build does not fail.
- Do not save *Project Options > Appearance* in the IDE: the styles come from `Source\Styles.rc`, and the IDE would add its own style list to the dproj.
- Source files are UTF-8 with BOM and CRLF line endings (except the Go sources, see below).

## The Tailscale bridge (tsbridge.dll)

### Why a DLL in Go

The Tailscale route needs no Tailscale client on the PC: RDCManagerX runs its own Tailscale node in the process with
[tsnet](https://pkg.go.dev/tailscale.com/tsnet). That library exists only in Go, so `Bridge\tsbridge` wraps it as a
C DLL (`-buildmode=c-shared`, amd64 only) with a small C API. It forwards a local port on `127.0.0.2` to a device in
the tailnet; the RDP control connects to that port.

### How it ships and loads

1. `Tools\build-tsbridge.cmd` builds `Bridge\bin\Win64\tsbridge.dll`, writes its SHA-256 to
   `Source\RdcmX.TsBridgeHash.inc` and compresses it to `tsbridge.dll.gz`.
2. The exe embeds the gz as RCDATA `TSBRIDGE` (the test project embeds it too, via `Tests\TsBridgeTest.rc`).
3. At first use the app extracts it to `%LOCALAPPDATA%\RDCManagerX\bin\tsbridge-<hash>.dll` (temp file, then rename;
   older versions are removed), opens it without write or delete sharing, checks the SHA-256 against the value in
   the exe and only then loads it, with its imports resolved from System32 only.
4. The DLL is never unloaded (the Go runtime does not support that). Without the DLL the app works normally; only the
   Tailscale route is unavailable.

### Toolchain

The build is reproducible, so the toolchain is pinned. The script refuses other versions.

- **Go** `go1.27.4`: extract the Windows zip to `%LOCALAPPDATA%\Programs\go` (no installation needed), or have `go`
  in `PATH`.
- **WinLibs** GCC 16.2.0, MinGW-w64 14.0.0 UCRT, POSIX threads, release 3:
  `winget install BrechtSanders.WinLibs.POSIX.UCRT --version 16.2.0-14.0.0-r3`, or `gcc` in `PATH`.

`TSBRIDGE_ALLOW_OTHER_TOOLCHAIN=1` builds with another version anyway, but the DLL hash will then differ from the CI
build.

### Building

```
Tools\build-tsbridge.cmd test
```

This checks the toolchain, runs the Go tests (forwarder with a local echo server, encrypted state, secret filtering),
builds the DLL, and writes the hash include and the gz. **Then rebuild RDCManagerX and the test project**: the exe
only loads the DLL whose hash it contains. Commit the Go changes, `tsbridge.dll.gz` and `RdcmX.TsBridgeHash.inc`
together.

### Reproducible build and CI

- Flags: `-trimpath -buildvcs=false`, empty build ID, no PE timestamp. Keep the output name `tsbridge.dll`: GNU ld
  derives the image base from it.
- The Go sources are checked out with LF (`.gitattributes`): cgo hashes the file contents into its export symbols,
  so CRLF would give another DLL.
- `.github/workflows/tsbridge.yml` rebuilds the DLL with the same toolchain and fails when its SHA-256 differs from
  `cTsBridgeSha256` or from the committed `tsbridge.dll.gz`. That proves the committed binary comes from the sources.
- When you upgrade Go or WinLibs, update `PIN_GO`/`PIN_GCC`/`PIN_LD` in the script and `WINLIBS_URL`/`WINLIBS_SHA256`
  in the workflow together.

### C API

cdecl, UTF-8 input, int32 return codes; text goes into a buffer of the caller (the return value is the number of
bytes needed).

```c
int TsNetCreate(const char* configJson);          // handle > 0, or error code < 0
int TsNetUp(int h, int timeoutMs);                // blocks; TsNetClose from another thread aborts it
int TsNetGetStatus(int h, char* buf, int buflen); // JSON: state, ips, dnsName, authUrl, lastError
int TsNetAddForward(int h, const char* localAddr, const char* target); // local port
int TsNetRemoveForward(int h, int localPort);
int TsNetClose(int h);
int TsLastError(int h, char* buf, int buflen);    // h = 0: last error of TsNetCreate
int TsBridgeVersion(char* buf, int buflen);
```

## UI texts (English)

The Dutch texts in the code and the DFMs are the source; English comes from `Source\Lang\en.po`. After changing
user-visible texts:

```
Tools\i18n.cmd update
rem translate the new entries (empty msgstr) in Source\Lang\en.po
Tools\i18n.cmd check
```

`Tools\i18n.cmd` runs mvrCommon's `tools\i18n.py` with `--code --dfm` for this project. `check` fails on missing
translations and on `_()` calls with a non-constant argument. Then rebuild the exe.

## Manual

The sources are `Docs\RDCManagerX-Manual.html` (English) and `Docs\RDCManagerX-Handleiding.html` (Dutch); keep them
in sync. The manual is not in the exe: Help > Online manual (F1) opens the website. Build the PDFs with:

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\build-help.ps1
```

The PDFs are printed with Microsoft Edge. The online manual (HTML and PDF) is published by
`.github/workflows/pages.yml` when `Docs` changes.

## Release package

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-release-zip.ps1
```

This packs the Release exe and `LICENSE` into `Win64\Release\RDCManagerX-<version>-win64.zip` and prints the SHA-256
of the zip and the exe for the release notes. Releases are always this zip, never the bare exe; the tag is
`v<version>`. It also writes `Win64\Release\version.json`; upload it with the zip. The update check in the app
downloads that file first, so its download count on GitHub is the number of update checks.
`.github/workflows/stats.yml` writes the counters per day to `downloads.csv` on the branch `stats`.

### Installers

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-installers.ps1
```

Builds `Win64\Release\RDCManagerX-<version>-setup.exe` (Inno Setup, `Installer\RDCManagerX.iss`) and
`Win64\Release\RDCManagerX-<version>-win64.msi` (WiX 5, `Installer\RDCManagerX.wxs`) from the same Release exe, with
`tsbridge.dll` (from `Bridge\bin\Win64\tsbridge.dll.gz`) and `WebView2Loader.dll` next to it. The script refuses DLLs
whose SHA-256 differs from the hashes the exe was built with, and prints the SHA-256 of both installers.

- Inno Setup 6: `winget install JRSoftware.InnoSetup` (per user is fine).
- WiX 5: `dotnet tool install --global wix --version 5.0.2`, then `wix extension add -g WixToolset.UI.wixext/5.0.2`.
  Stay on 5: WiX 6 and later need a separate license (Open Source Maintenance Fee EULA).
- The MSI version is `yy.mm.(dd*1000+xxx)` (MSI allows at most 255 for the first part), e.g. 2026.12.08.001 becomes
  26.12.8001; the full version is in the package description and the uninstall comments.
- Never change the `AppId` (setup.exe) or the `UpgradeCode` (MSI): they tie upgrades together.

### Code signing

Both scripts sign through mvrCommon's `3thParty\mvrCommon\tools\sign-certumcloud.ps1` when a certificate is configured, and do nothing extra otherwise:
`make-release-zip.ps1` signs the exe before zipping it, `make-installers.ps1` signs the exe (if not signed yet), the
setup.exe with its uninstaller (Inno Setup `SignTool`) and the MSI. Each file gets a SHA-256 signature with an RFC 3161
timestamp and is verified afterwards; both scripts print whether the files are signed.

- The certificate is a Certum "Open Source Code Signing in the Cloud" (SimplySign). Start SimplySign Desktop and log
  in with a code from the phone app before building; the certificate then appears in the Windows certificate store.
- Configure its SHA-1 thumbprint once per PC, for every project that uses mvrCommon: in
  `%APPDATA%\mvrCommon\signing.json` (`{"thumbprint": "<40 hex characters>", "timestampUrl": "http://time.certum.pl"}`,
  timestampUrl optional) or in the environment variable `MVR_SIGN_THUMBPRINT`. Nothing about the certificate goes into
  git.
- `signtool.exe` comes from the Windows SDK (newest `Windows Kits\10\bin\<version>\x64`).
- `tsbridge.dll` stays unsigned on purpose: the exe pins it by SHA-256 and the tsbridge workflow checks a reproducible
  build, which a signature would break. `WebView2Loader.dll` is already signed by Microsoft.

### Package managers (winget, Chocolatey, Scoop)

After a release is published on GitHub, generate the package manifests from it:

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-packages.ps1 -Validate
```

The script reads the asset URLs and SHA-256 digests of the latest release (or `-Tag v<version>`) from GitHub, never
from the local files, downloads the MSI once for its ProductCode, and writes:

- `Packaging\winget\`: the winget manifests (setup.exe for all users or only me, the MSI, the portable zip; locales
  en-US and nl-NL). Submit them as a pull request to `microsoft/winget-pkgs` under
  `manifests\m\mvanrijnen\RDCManagerX\<version>\` (or with `wingetcreate submit`).
- `Packaging\chocolatey\`: a package that installs the MSI from GitHub (`choco pack`, then
  `choco push --source https://push.chocolatey.org/` with the API key of the account).
- `bucket\rdcmanagerx.json`: the Scoop bucket in this repository (portable zip, with `checkver`/`autoupdate`).
  Users add it with `scoop bucket add rdcmanagerx https://github.com/mvanrijnen/RDCManagerX`.

`-Validate` runs `winget validate` and `choco pack` (the `.nupkg` goes to `Win64\Release`). Commit the generated files.

The installers (setup.exe, MSI) and the zip never contain these files: the manifests only point to the release assets.

#### Automatic publishing (maintainer)

`.github/workflows/packages.yml` runs when a release is published (pre-releases are skipped). On a Windows runner it
runs `make-packages.ps1` for that tag, packs the `.nupkg`, keeps everything as a workflow artifact, and then:

- **winget**: `wingetcreate submit` (pinned version, SHA-256 checked) opens the pull request at `microsoft/winget-pkgs`
  from a fork in the maintainer's account. The winget team reviews it; the first version takes longest.
- **Chocolatey**: `choco push` to community.chocolatey.org, where every version goes through moderation.

One-time setup under *Settings > Secrets and variables > Actions > Repository secrets*:

| Secret | What |
|---|---|
| `WINGET_TOKEN` | A **classic** personal access token of the maintainer with only the scope `public_repo` (fine-grained tokens cannot open pull requests on another owner's repository). Give it an expiry date and renew it. |
| `CHOCOLATEY_API_KEY` | The API key from your account on community.chocolatey.org (*Account > API Keys*). |

A step without its secret is skipped with a notice, so nothing is published until the secrets exist. To retry or test
a release by hand: *Actions > Publish to package managers > Run workflow* with the tag; leave *publish* off to only
generate and pack. Commit `Packaging\` and `bucket\` locally after the release as before (Scoop reads the bucket from
this repository).
