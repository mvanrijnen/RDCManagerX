# RDCManagerX bouwen

[English](BUILDING.md) | **Nederlands**

Deze pagina legt uit hoe je RDCManagerX vanaf de broncode bouwt: de app zelf, de tests, de Tailscale-bridge-DLL, de
Engelse vertaling en de handleiding. Terug naar de [README](README.nl.md).

## Wat er in de exe terechtkomt

RDCManagerX is een Delphi VCL-applicatie voor Windows x64. Alles wat hij nodig heeft, zit in één exe:

| Resource | Bron | Gebouwd door |
|---|---|---|
| Tailscale-bridge (`TSBRIDGE`) | `Bridge\bin\Win64\tsbridge.dll.gz` via `Source\TsBridge.rc` | `Tools\build-tsbridge.cmd` |
| Engelse teksten (`LANG_EN`) | `Source\Lang\en.po` via `Source\Lang.rc` | `Tools\i18n.cmd` (`i18n.py` van mvrCommon; vertalen doe je zelf) |
| Teksten van mvrCommon (`MVR_LANG_EN`) | `3thParty\mvrCommon\lang\en.po` via `Source\Lang.rc` | mvrCommon |
| Licht en donker thema (`VCLSTYLE`) | `3thParty\mvrCommon\styles\*.vsf` via `Source\Styles.rc` | mvrCommon |
| Versie-informatie | `Source\Version.rc` | `NextVersion.ps1` van mvrCommon (`version.config.json`), bij elke build |

De gegenereerde bestanden (`tsbridge.dll.gz`, de hash-include, `en.po`, de PDF's van de handleiding) staan in git. **Een verse clone
bouwt met alleen Delphi**; de andere tools heb je pas nodig als je het onderdeel wijzigt dat ze bouwen.

## Benodigdheden

| Onderdeel | Tool | Nodig |
|---|---|---|
| App en tests | Delphi 13 Florence (RAD Studio 37.0), platform Win64; DUnitX zit erbij | altijd |
| Teksten in de UI | Python 3 | als je zichtbare teksten wijzigt |
| `tsbridge.dll` | Go `go1.27.4` en WinLibs GCC 16.2.0 (MinGW-w64 14.0.0 UCRT, POSIX threads, r3) | alleen als je `Bridge\tsbridge` wijzigt |
| PDF's van de handleiding | Microsoft Edge | alleen als je de handleiding wijzigt |

Getest met Delphi 13 Florence. Andere Delphi-versies en -edities zijn niet geprobeerd.

## App en tests

Vanaf een opdrachtprompt in de projectmap:

```
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild RDCManagerX.dproj /t:Build /p:Config=Release /p:Platform=Win64 /nologo /v:minimal
msbuild Tests\RDCManagerXTests.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /nologo /v:minimal
Tests\Win64\Debug\RDCManagerXTests.exe --exitbehavior:Continue
```

Of open `RDCManagerX.dproj` (en `Tests\RDCManagerXTests.dproj`) in de IDE.

- De exe komt in `Win64\Release\RDCManagerX.exe` (of `Win64\Debug`). De build moet **zonder warnings en hints**.
- De tests zijn DUnitX-consoletests en komen nooit aan Windows Referentiebeheer. Eén test draaien:
  `--run:RdcmX.Tests.Storage.TStorageTests.RoundTripIsByteIdentical`. Het RDP-gedrag zelf heeft geen automatische
  tests; zie `TESTPLAN.md` voor het handmatige testplan. Start de app met `/debuglog` voor
  `%LOCALAPPDATA%\RDCManagerX\debug.log`.
- **Crashes:** met `/debuglog` komt elke onafgevangen fout in het log, met adres (`RDCManagerX.exe+$offset`) en
  stack. De Release-build schrijft ook `Win64\Release\RDCManagerX.map`; bewaar die bij die build (hij blijft lokaal
  en hoort nooit bij een release) en vertaal het log met
  `python Tools\map-lookup.py Win64\Release\RDCManagerX.map debug.log`.
- **Versienummer** `jjjj.mm.dd.xxx` (xxx = build van de dag). `tools\Version.targets` van mvrCommon draait zijn
  `NextVersion.ps1` vóór de resource-compiler, met de instellingen uit `version.config.json` (scheme `date`, counter
  `daily`): die verhoogt `BuildNumber.json` en schrijft `Source\Version.rc`. Laat "Include version
  information" uit in de projectopties, anders krijgt de exe twee versie-resources.
- **DCU-map:** `3thParty\mvrCommon\tools\DcuOutput.props` zet de `.dcu`-bestanden in `$(DCUFolder)\<versie>\<project>\<platform>\<config>`
  als de IDE-variabele `DCUFolder` bestaat, anders in `.\Win64\<config>\dcu`.
- **Na de build** draait `Tools\afterbuild.cmd <config> <exe>`, als dat bestaat. In de repository is het leeg.
  Gebruik het voor een lokale kopie (bijvoorbeeld de Release-exe naar een share) en houd het buiten git met
  `git update-index --skip-worktree Tools/afterbuild.cmd`. Mislukt de kopie, dan faalt de build niet.
- Sla *Project Options > Appearance* in de IDE niet op: de stijlen komen uit `Source\Styles.rc`, en de IDE zou er
  een eigen lijst met stijlen in de dproj bij zetten.
- Bronbestanden zijn UTF-8 met BOM en CRLF-regeleinden (behalve de Go-bronnen, zie hieronder).

## De Tailscale-bridge (tsbridge.dll)

### Waarom een DLL in Go

Voor de Tailscale-route is geen Tailscale-client op de pc nodig: RDCManagerX draait zelf een Tailscale-node in het
proces met [tsnet](https://pkg.go.dev/tailscale.com/tsnet). Die bibliotheek bestaat alleen in Go, dus
`Bridge\tsbridge` verpakt hem als C-DLL (`-buildmode=c-shared`, alleen amd64) met een kleine C-API. Hij stuurt een
lokale poort op `127.0.0.2` door naar een apparaat in het tailnet; de RDP-control verbindt met die poort.

### Hoe hij meegaat en geladen wordt

1. `Tools\build-tsbridge.cmd` bouwt `Bridge\bin\Win64\tsbridge.dll`, schrijft de SHA-256 naar
   `Source\RdcmX.TsBridgeHash.inc` en comprimeert hem tot `tsbridge.dll.gz`.
2. De exe bevat de gz als RCDATA `TSBRIDGE` (het testproject ook, via `Tests\TsBridgeTest.rc`).
3. Bij het eerste gebruik pakt de app hem uit naar `%LOCALAPPDATA%\RDCManagerX\bin\tsbridge-<hash>.dll` (tijdelijk
   bestand, dan hernoemen; oudere versies worden opgeruimd), opent hem zonder schrijf- of verwijderdeling,
   controleert de SHA-256 tegen de waarde in de exe en laadt hem pas daarna, met zijn imports alleen uit System32.
4. De DLL wordt nooit ontladen (de Go-runtime ondersteunt dat niet). Zonder DLL werkt de app gewoon; alleen de
   Tailscale-route is dan niet beschikbaar.

### Toolchain

De build is reproduceerbaar, dus de toolchain ligt vast. Het script weigert andere versies.

- **Go** `go1.27.4`: pak de Windows-zip uit naar `%LOCALAPPDATA%\Programs\go` (geen installatie nodig), of zorg dat
  `go` in `PATH` staat.
- **WinLibs** GCC 16.2.0, MinGW-w64 14.0.0 UCRT, POSIX threads, release 3:
  `winget install BrechtSanders.WinLibs.POSIX.UCRT --version 16.2.0-14.0.0-r3`, of `gcc` in `PATH`.

Met `TSBRIDGE_ALLOW_OTHER_TOOLCHAIN=1` bouwt hij toch met een andere versie, maar dan wijkt de hash van de DLL af van
de CI-build.

### Bouwen

```
Tools\build-tsbridge.cmd test
```

Dit controleert de toolchain, draait de Go-tests (forwarder met een lokale echo-server, versleutelde state, filteren
van secrets), bouwt de DLL en schrijft de hash-include en de gz. **Bouw daarna RDCManagerX en het testproject
opnieuw**: de exe laadt alleen de DLL waarvan hij de hash bevat. Commit de Go-wijzigingen, `tsbridge.dll.gz` en
`RdcmX.TsBridgeHash.inc` samen.

### Reproduceerbare build en CI

- Vlaggen: `-trimpath -buildvcs=false`, lege build-ID, geen PE-tijdstempel. Houd de uitvoernaam `tsbridge.dll`:
  GNU ld leidt de image base daarvan af.
- De Go-bronnen worden met LF uitgecheckt (`.gitattributes`): cgo verwerkt een hash van de bestandsinhoud in zijn
  exportsymbolen, dus CRLF zou een andere DLL geven.
- `.github/workflows/tsbridge.yml` bouwt de DLL opnieuw met dezelfde toolchain en faalt als de SHA-256 afwijkt van
  `cTsBridgeSha256` of van de gecommitte `tsbridge.dll.gz`. Zo is aangetoond dat de binary uit de broncode komt.
- Werk je Go of WinLibs bij, pas dan `PIN_GO`/`PIN_GCC`/`PIN_LD` in het script en `WINLIBS_URL`/`WINLIBS_SHA256` in
  de workflow samen aan.

### C-API

cdecl, UTF-8 invoer, int32-returncodes; tekst gaat naar een buffer van de aanroeper (de returnwaarde is het aantal
benodigde bytes).

```c
int TsNetCreate(const char* configJson);          // handle > 0, of foutcode < 0
int TsNetUp(int h, int timeoutMs);                // blokkeert; TsNetClose vanuit een andere thread breekt af
int TsNetGetStatus(int h, char* buf, int buflen); // JSON: state, ips, dnsName, authUrl, lastError
int TsNetAddForward(int h, const char* localAddr, const char* target); // lokale poort
int TsNetRemoveForward(int h, int localPort);
int TsNetClose(int h);
int TsLastError(int h, char* buf, int buflen);    // h = 0: laatste fout van TsNetCreate
int TsBridgeVersion(char* buf, int buflen);
```

## Teksten in de UI (Engels)

De Nederlandse teksten in de code en de DFM's zijn de bron; het Engels komt uit `Source\Lang\en.po`. Na het wijzigen
van zichtbare teksten:

```
Tools\i18n.cmd update
rem vertaal de nieuwe regels (lege msgstr) in Source\Lang\en.po
Tools\i18n.cmd check
```

`Tools\i18n.cmd` draait `tools\i18n.py` van mvrCommon met `--code --dfm` voor dit project. `check` faalt bij
ontbrekende vertalingen en bij `_()`-aanroepen met een niet-constant argument. Bouw daarna de exe
opnieuw.

## Handleiding

De bronnen zijn `Docs\RDCManagerX-Handleiding.html` (Nederlands) en `Docs\RDCManagerX-Manual.html` (Engels); houd ze
gelijk. De handleiding zit niet in de exe: Help > Online handleiding (F1) opent de website. Bouw de PDF's met:

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\build-help.ps1
```

De PDF's worden met Microsoft Edge afgedrukt. De online handleiding (HTML en PDF) wordt door
`.github/workflows/pages.yml` gepubliceerd als `Docs` verandert.

## Releasepakket

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-release-zip.ps1
```

Dit pakt de Release-exe en `LICENSE` in `Win64\Release\RDCManagerX-<versie>-win64.zip` en toont de SHA-256 van de zip
en de exe voor de release notes. Een release is altijd deze zip, nooit de losse exe; de tag is `v<versie>`. Het script
schrijft ook `Win64\Release\version.json`; upload dat samen met de zip. De update check in de app downloadt dat
bestand eerst, dus het aantal downloads ervan op GitHub is het aantal update checks.
`.github/workflows/stats.yml` schrijft de tellers per dag naar `downloads.csv` op de branch `stats`.

### Installatieprogramma's

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-installers.ps1
```

Bouwt `Win64\Release\RDCManagerX-<versie>-setup.exe` (Inno Setup, `Installer\RDCManagerX.iss`) en
`Win64\Release\RDCManagerX-<versie>-win64.msi` (WiX 5, `Installer\RDCManagerX.wxs`) van dezelfde Release-exe, met
`tsbridge.dll` (uit `Bridge\bin\Win64\tsbridge.dll.gz`) en `WebView2Loader.dll` ernaast. Het script weigert DLL's
waarvan de SHA-256 afwijkt van de hashes waarmee de exe gebouwd is, en toont de SHA-256 van beide installatieprogramma's.

- Inno Setup 6: `winget install JRSoftware.InnoSetup` (per gebruiker is goed).
- WiX 5: `dotnet tool install --global wix --version 5.0.2`, daarna `wix extension add -g WixToolset.UI.wixext/5.0.2`.
  Blijf op 5: WiX 6 en later vragen een aparte licentie (Open Source Maintenance Fee EULA).
- De MSI-versie is `jj.mm.(dd*1000+xxx)` (MSI staat voor het eerste deel maximaal 255 toe), dus 2026.12.08.001 wordt
  26.12.8001; de volledige versie staat in de pakketbeschrijving en bij de opmerkingen in "Programma's verwijderen".
- Wijzig nooit de `AppId` (setup.exe) of de `UpgradeCode` (MSI): die verbinden de upgrades met elkaar.

### Code signing

Beide scripts ondertekenen via `3thParty\mvrCommon\tools\sign-certumcloud.ps1` (mvrCommon) als er een certificaat is ingesteld, en doen anders niets extra:
`make-release-zip.ps1` ondertekent de exe voor het zippen, `make-installers.ps1` ondertekent de exe (als die nog niet
ondertekend is), de setup.exe met zijn uninstaller (Inno Setup `SignTool`) en de MSI. Elk bestand krijgt een
SHA-256-handtekening met een RFC 3161-tijdstempel en wordt daarna gecontroleerd; beide scripts tonen of de bestanden
ondertekend zijn.

- Het certificaat is een Certum "Open Source Code Signing in the Cloud" (SimplySign). Start voor het bouwen SimplySign
  Desktop en log in met een code uit de telefoon-app; het certificaat staat dan in het Windows-certificaatarchief.
- Stel de SHA-1-vingerafdruk één keer per pc in, voor elk project dat mvrCommon gebruikt: in
  `%APPDATA%\mvrCommon\signing.json` (`{"thumbprint": "<40 hextekens>", "timestampUrl": "http://time.certum.pl"}`,
  timestampUrl optioneel) of via de omgevingsvariabele `MVR_SIGN_THUMBPRINT`. Niets van het certificaat komt in git.
- `signtool.exe` komt uit de Windows SDK (nieuwste `Windows Kits\10\bin\<versie>\x64`).
- `tsbridge.dll` blijft bewust ongetekend: de exe controleert hem op SHA-256 en de tsbridge-workflow controleert een
  reproduceerbare build, wat een handtekening zou breken. `WebView2Loader.dll` is al door Microsoft ondertekend.

### Pakketbeheerders (winget, Chocolatey, Scoop)

Maak na het publiceren van een release op GitHub de pakketmanifesten daaruit:

```
powershell -NoProfile -ExecutionPolicy Bypass -File Tools\make-packages.ps1 -Validate
```

Het script haalt de download-URL's en SHA-256-digests van de laatste release (of `-Tag v<versie>`) van GitHub, nooit
van de lokale bestanden, downloadt de MSI eenmalig voor zijn ProductCode, en schrijft:

- `Packaging\winget\`: de winget-manifesten (setup.exe voor alle gebruikers of alleen mij, de MSI, de portable zip;
  talen en-US en nl-NL). Dien ze in als pull request op `microsoft/winget-pkgs` onder
  `manifests\m\mvanrijnen\RDCManagerX\<versie>\` (of met `wingetcreate submit`).
- `Packaging\chocolatey\`: een pakket dat de MSI van GitHub installeert (`choco pack`, daarna
  `choco push --source https://push.chocolatey.org/` met de API-sleutel van het account).
- `bucket\rdcmanagerx.json`: de Scoop-bucket in deze repository (portable zip, met `checkver`/`autoupdate`).
  Gebruikers voegen hem toe met `scoop bucket add rdcmanagerx https://github.com/mvanrijnen/RDCManagerX`.

`-Validate` voert `winget validate` en `choco pack` uit (de `.nupkg` komt in `Win64\Release`). Commit de gemaakte bestanden.

De installers (setup.exe, MSI) en de zip bevatten deze bestanden nooit: de manifesten verwijzen alleen naar de release-bestanden.

#### Automatisch publiceren (beheerder)

`.github/workflows/packages.yml` draait als een release gepubliceerd wordt (pre-releases worden overgeslagen). Op een
Windows-runner draait hij `make-packages.ps1` voor die tag, pakt de `.nupkg` in, bewaart alles als workflow-artifact, en:

- **winget**: `wingetcreate submit` (vastgepinde versie, SHA-256 gecontroleerd) opent de pull request bij
  `microsoft/winget-pkgs` vanuit een fork in het account van de beheerder. Het winget-team beoordeelt hem; de eerste
  versie duurt het langst.
- **Chocolatey**: `choco push` naar community.chocolatey.org, waar elke versie door moderatie gaat.

Eenmalig instellen onder *Settings > Secrets and variables > Actions > Repository secrets*:

| Secret | Wat |
|---|---|
| `WINGET_TOKEN` | Een **classic** personal access token van de beheerder met alleen de scope `public_repo` (fine-grained tokens kunnen geen pull request openen op een repository van een andere eigenaar). Geef hem een vervaldatum en vernieuw hem. |
| `CHOCOLATEY_API_KEY` | De API-sleutel van je account op community.chocolatey.org (*Account > API Keys*). |

Een stap zonder zijn secret wordt met een melding overgeslagen, dus er wordt niets gepubliceerd zolang de secrets
ontbreken. Opnieuw proberen of testen: *Actions > Publish to package managers > Run workflow* met de tag; laat
*publish* uit om alleen te maken en in te pakken. Commit `Packaging\` en `bucket\` zoals voorheen lokaal na de release
(Scoop leest de bucket uit deze repository).
