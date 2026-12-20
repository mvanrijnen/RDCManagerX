# Handmatig testplan: routes, terminaltabbladen en installers

**Voorbereiding:**
- Alleen `RDCManagerX.exe` is nodig: `tsbridge.dll` zit erin en wordt uitgepakt naar
  `%LOCALAPPDATA%\RDCManagerX\bin\`.
- Start de app met `/debuglog`, zodat je bij problemen de logs hebt (`%LOCALAPPDATA%\RDCManagerX\`).
- Zet *Wachtwoorden onthouden* aan (Bestand > Opties) en stel een hoofdwachtwoord in. Dat is nodig voor
  opgeslagen auth keys en wachtwoorden, en voor niet-ephemeral netwerken.

**Op de doel-pc(s):**
- Tailscale draait;
- RDP staat aan;
- de firewall staat TCP 3389 toe vanaf `100.64.0.0/10`.

Noteer bij elke test: **OK / NIET OK**, en bij een fout de melding en het tijdstip.

---

## 1. Direct verbinden (regressie)

1. Open een bestaand `.rdg` met servers die je nu ook gebruikt.
2. Verbind met een paar servers, waaronder één met de gateway-instellingen uit RDCMan (tab *Gateway*), als je die
   hebt.
3. Controleer:
   - verbinden werkt zoals voorheen, inclusief dynamische resolutie;
   - Eigenschappen > Route staat op *Direct*;
   - sla het bestand op en vergelijk het `.rdg` met het origineel: het is ongewijzigd (de nieuwe gegevens staan
     alleen in de sidecar).

## 2. Tailscale met auth key

1. Maak in de Tailscale-adminconsole een auth key: reusable, ephemeral, pre-approved, met tag.
2. Bestand > Tailscale-netwerken > Nieuw: naam "Thuis", auth key plakken, Ephemeral aan.
3. Klik op **Test verbinding**. Verwacht: "Verbonden. Adres in het tailnet: 100.x…", en in de adminconsole verschijnt
   `rdpclient-<pc>` (na de test verdwijnt die weer).
4. Klik op OK. Verwacht: vraag om het hoofdwachtwoord als de kluis vergrendeld is. De lijst toont "in de kluis".
5. Bij een server: Eigenschappen > Route > *Via Tailscale-netwerk*, kies "Thuis". Vul eventueel *Adres in het
   tailnet* in, bijv. `thuis-pc` of `100.x.y.z`.
6. Verbind. Verwacht:
   - de tab toont "Verbinden met Tailscale-netwerk "Thuis"…" en daarna de normale aanmelding;
   - er volgt een certificaatwaarschuwing (naam `127.0.0.2`); accepteer die;
   - de sessie werkt, inclusief formaat wijzigen;
   - de tab en de titel tonen de echte servernaam, niet 127.0.0.2.
7. Sluit de tab. Verwacht: de node verdwijnt na korte tijd uit de adminconsole.
8. Controleer dat de auth key in geen enkel bestand staat: sidecar/`.rdcx`, `settings.json`, `debug.log` en
   `tsbridge-*.log`.

## 3. Tailscale met interactieve login

1. Nieuw netwerk zonder auth key, Ephemeral **uit**.
2. Klik op **Test verbinding**. Verwacht: de login-pagina van Tailscale opent in de browser. Na het inloggen (en zo
   nodig goedkeuren in de console) toont het venster het tailnet-adres.
3. Sluit RDCManagerX, start opnieuw en klik weer op Test verbinding. Verwacht: verbonden **zonder** opnieuw in te
   loggen.
4. Controleer dat `%LOCALAPPDATA%\RDCManagerX\tailscale\<id>\state\state.dpapi` bestaat en geen leesbare tekst bevat.
5. Verbind een server met deze route. Verwacht: dit werkt, zonder browser.

## 4. Twee Tailscale-netwerken tegelijk

1. Twee netwerken met verschillende tailnets (bijv. "Thuis" en "Klant X"), elk met een server.
2. Verbind met beide servers tegelijk. Verwacht: beide sessies werken. In beide tailnets staat een RDCManagerX-node.
3. Verbind een tweede server via hetzelfde netwerk. Verwacht: er start geen tweede node (één `rdpclient-…` in de
   console).
4. Sluit de tabs één voor één. Verwacht: een netwerk sluit pas na de laatste tab die het gebruikt.
5. Twee open bestanden (bijv. Werk en Prive), elk met een eigen netwerk. Verwacht: hetzelfde gedrag.

## 5. RD Gateway met eigen aanmeldgegevens

1. Bestand > RDP-gateways > Nieuw: server en poort, *Gebruiken: Altijd*, *Aanmeldgegevens: Eigen*, gebruiker,
   domein, wachtwoord.
2. Klik op OK. Verwacht: het wachtwoord gaat in de kluis (eventueel vraag om het hoofdwachtwoord). Het staat niet in
   het bestand.
3. Bij een server: Route > *Via RDP-gateway*, kies de gateway. Verbind. Verwacht: verbinding via de gateway, zonder
   vraag om het gateway-wachtwoord.
4. Wis het gateway-wachtwoord (knop *Wissen*, OK) en verbind opnieuw. Verwacht: Windows vraagt het
   gateway-wachtwoord.
5. Herhaal met poort 4443 (als de gateway dat ondersteunt) en met *Altijd behalve voor lokale adressen*.
6. Foutmeldingen (issue #50): verkeerde gatewaynaam, een gatewaynaam die niet in het certificaat staat, en een
   account zonder recht in het CAP/RAP-beleid. Verwacht: "Probleem met de RD Gateway ..., niet met de server" met
   passend advies, de beschrijving van Windows en de code. Noteer de codes in `debug.log` (`OnDisconnected: reden`)
   als ze niet herkend worden.
7. *Eigenschappen > Gebruikerservaring > Time-out verbinden* op 15 met een onbereikbare gateway. Verwacht: na ongeveer
   15 seconden een melding.
8. Een gateway die vroeger op *Automatisch detecteren* stond: toont *Altijd gebruiken* en verbindt via de gateway.
9. Groep met route *Via RDP-gateway*, één server met eigen route *Direct*: die server gaat niet via de gateway
   (behalve als het `.rdg` een gateway voor hem heeft).

## 6. RD Gateway met aanmeldgegevens gedeeld met de sessie

1. Gateway met *Aanmeldgegevens: Dezelfde als voor de sessie*.
2. Verbind. Verwacht: één keer aanmelden (sessie-wachtwoord), dat ook voor de gateway geldt.
3. Probeer ook *Vragen bij verbinden* (verwacht: een aparte vraag voor de gateway) en, als je een smartcard hebt,
   *Smartcard*.

## 7. Ingebouwde tsbridge.dll

1. Kopieer alleen `RDCManagerX.exe` naar een lege map (of laat de launcher dat doen) en start hem.
2. Gebruik Tailscale (Test verbinding). Verwacht: dit werkt, en in `%LOCALAPPDATA%\RDCManagerX\bin\` staat
   `tsbridge-<code>.dll`.
3. Sluit RDCManagerX, wijzig of vervang dat bestand (bijv. door een ander bestand met dezelfde naam), en start opnieuw.
   Verwacht: Tailscale werkt gewoon; het bestand is vervangen door de juiste versie.
4. Maak `%LOCALAPPDATA%\RDCManagerX\bin` alleen-lezen of blokkeer het (bijv. een map met die naam als bestand). Verwacht:
   een melding dat de ingebouwde tsbridge.dll niet kon worden uitgepakt; de rest van de app werkt, zonder crash.

## 8. Ongeldige of verlopen auth key

1. Netwerk met een ingetrokken of verlopen auth key (of `tskey-auth-ongeldig`), Ephemeral aan.
2. Klik op **Test verbinding**. Verwacht: binnen redelijke tijd "Niet gelukt: …" met de fout van Tailscale (bijv.
   invalid key). Er komt geen browservenster en er hangt niets.
3. Verbind een server via dit netwerk. Verwacht: de tab blijft open met de foutmelding. *Opnieuw verbinden* (na een
   geldige key) werkt.
4. Klik tijdens "Verbinden met Tailscale-netwerk…" op *Test stoppen* of sluit de tab. Verwacht: het starten wordt
   afgebroken, zonder hangen.

## 9. App afsluiten met open sessies

1. Open sessies via Direct, via Tailscale (twee netwerken) en via de gateway.
2. Sluit RDCManagerX. Verwacht: de vraag "zeker afsluiten (open sessies)". Na Ja sluit de app binnen een paar
   seconden.
3. Verwacht: ephemeral nodes verdwijnen uit de adminconsole. Er blijft geen `RDCManagerX.exe` actief in
   Taakbeheer.
4. Start opnieuw. Verwacht: niet-ephemeral netwerken verbinden zonder opnieuw in te loggen.

## 10. Beveiliging

1. **Tunnel alleen voor RDCManagerX:** zoek tijdens een Tailscale-sessie de lokale poort op (`debug.log`: "forward
   127.0.0.2:<poort>") en probeer vanuit PowerShell `Test-NetConnection 127.0.0.2 -Port <poort>`. Verwacht: de
   verbinding wordt meteen gesloten, en `tsbridge-*.log` toont "geweigerd (niet van RDCManagerX)". De RDP-sessie zelf
   blijft werken.
2. **Doel buiten het tailnet:** zet bij een server *Adres in het tailnet* op `www.example.com` of `8.8.8.8` en
   verbind. Verwacht: de verbinding mislukt, en `tsbridge-*.log` toont "geen apparaat in dit tailnet" of "niet
   bereikbaar via dit tailnet". Het verkeer gaat niet buiten Tailscale om.
3. **Gemanipuleerd bestand:** wijzig in de sidecar of `.rdcx` met de hand `localAddress` naar `0.0.0.0` en
   `controlUrl` naar `http://example.com`. Verwacht: het lokale adres wordt 127.0.0.2, en verbinden geeft een melding
   over de control URL.
4. **Geheim aan server gebonden:** wijzig bij een gateway met opgeslagen wachtwoord de server. Verwacht: de vraag
   "het opgeslagen wachtwoord wordt gewist". Na Ja vraagt verbinden om het wachtwoord.
5. **Andere DLL:** zie test 7.3: een gewijzigde uitgepakte DLL wordt nooit geladen, maar opnieuw uitgepakt. Verwacht
   (als dat niet lukt): melding
   "controlesom klopt niet", Tailscale uitgeschakeld, de rest werkt.

## 11. Terminaltabbladen

1. **Lokale shell:** server met type *Lokale shell* (cmd, PowerShell, pwsh), met startmap en startopdracht. Verwacht:
   de shell start in die map en voert de opdracht uit; `exit` sluit het tabblad.
2. **Startopdracht uit een ander bestand:** open een bestand van iemand anders met een startopdracht. Verwacht: eerst
   een vraag (standaard Nee); na Ja onthouden op deze pc.
3. **Als administrator:** vink het aan en verbind. Verwacht: UAC-vraag, een apart venster "Administrator: …", RDP-
   sessies lopen door; `exit` sluit het venster; Nee bij UAC doet niets.
4. **SSH zonder gebruikersnaam:** verwacht de vraag "Aanmelden als", "onthouden" standaard uit. Met een sleutel in
   ssh-agent of `~\.ssh` direct ingelogd; anders vraagt ssh het wachtwoord in het tabblad.
5. **SSH-tabblad sluiten:** verwacht dat het meteen dicht is (geen paar seconden wachten).
6. **PowerShell remoting:** HTTPS (5986) en HTTP (5985), met en zonder gebruikersnaam. Verwacht: een PowerShell-
   prompt `[server]: PS>`; een onbereikbare server geeft een rode melding en het tabblad blijft open.
7. **PuTTY-import:** Server > PuTTY-sessies importeren. Verwacht: SSH-sessies in de groep PuTTY; .ppk-sleutels en
   proxy's gemeld; een tweede import voegt niets dubbel toe.

## 12. Opdrachtregel

1. `RDCManagerX.exe "pad\Klant A.rdcx"`: alleen dat bestand open, titel "RDCManagerX - Klant A"; na afsluiten opent
   een gewone start weer de eigen bestanden.
2. Met `/title:"Productie"`: titel "RDCManagerX - Productie".

## 13. Installers

1. **setup.exe** voor alle gebruikers en voor alleen jou: start, bestandstypen, verwijderen via Instellingen > Apps.
2. **MSI:** `msiexec /i RDCManagerX-<versie>-win64.msi`, ook stil met `/qn`. Verwacht in Apps versie
   `yy.mm.(dd*1000+xxx)`.
3. **Niet allebei:** met de MSI geïnstalleerd weigert de setup.exe, en omgekeerd, met de melding welke eerst weg moet.

## 14. WireGuard-tunnel (issue #8)

Nodig: een WireGuard-server (bijv. op een router of een Linux-VM) met een RDP- en een SSH-server erachter. Eerst
`Tools\build-tsbridge.cmd` en daarna de exe opnieuw bouwen (de dll-hash hoort bij de exe).

1. Bestand > WireGuard-tunnels > **Importeren...**: kies een `.conf` van de server. Verwacht: velden ingevuld, kolom
   Sleutel "aanwezig", de eigen publieke sleutel zichtbaar, en een melding om het `.conf`-bestand te verwijderen.
2. Of **Nieuw**: vul endpoint, publieke sleutel van de server, tunneladres en bereikbare netwerken in, klik
   **Nieuwe sleutel**, **Kopiëren**, en zet de sleutel als peer op de server.
3. OK. Verwacht: vraag om het hoofdwachtwoord als de kluis vergrendeld is. De sidecar/`.rdcx` bevat de tunnel, maar
   geen private sleutel of preshared key (ook niet in `settings.json` en `debug.log`).
4. Bij een RDP-server: Route > *Via WireGuard-tunnel*, adres in de tunnel = het IP-adres achter de server. Verbind.
   Verwacht: "Verbinden met WireGuard-tunnel ..."; certificaatwaarschuwing (127.0.0.2); de sessie werkt.
5. Adres buiten de bereikbare netwerken: verwacht een melding in het tabblad, geen verbinding buiten de tunnel om.
6. Een naam zonder DNS in de tunnel: verwacht de melding dat de tunnel geen DNS-server heeft.
7. Bij een SSH-server dezelfde route. Verwacht: hostsleutel gecontroleerd als die van de echte server (geen nieuwe
   vraag als de server al in `known_hosts` staat); in `known_hosts` komt geen `127.0.0.2`.
8. Met een jump host op dezelfde SSH-server: verwacht een duidelijke weigering in het tabblad.
9. Wijzig het endpoint in Bestand > WireGuard-tunnels en klik OK. Verwacht de vraag of de sleutel mee moet; Nee =
   kolom Sleutel "geen" en verbinden meldt dat er geen sleutel is.
10. Verkeerde publieke sleutel van de server: verwacht na ~20 s "geen handshake met de WireGuard-server".

## 15. SSH-jumphost (issue #49)

Nodig: een SSH-server als jumphost (bijv. een Linux-VM met `AllowTcpForwarding yes`) met een RDP- en een SSH-server
erachter. Eerst `Tools\build-tsbridge.cmd` en daarna de exe opnieuw bouwen.

1. Bestand > SSH-jumphosts > **Nieuw**: naam, jumphost, gebruiker, aanmelding *Wachtwoord*. OK. Verwacht: de
   sidecar/`.rdcx` bevat de jumphost (`sshJumps`), geen wachtwoord.
2. RDP-server: Route > *Via SSH-jumphost*, adres vanaf de jumphost leeg (servernaam) of een IP-adres. Verbind.
   Verwacht (jumphost nog niet in `known_hosts`): de vraag met type en SHA256-vingerafdruk, knop *Annuleren* standaard.
   Vergelijk met `ssh-keygen -lf` op de jumphost. *Vertrouwen*: daarna de wachtwoordvraag, "Onthouden" uit; de sessie
   werkt (certificaatwaarschuwing 127.0.0.2). In `known_hosts` staat een regel voor de jumphost.
3. Verbind opnieuw na het sluiten van de tab: geen vraag over de hostsleutel meer.
4. Annuleren bij de hostsleutel: verwacht "niet goedgekeurd" in het tabblad, niets verstuurd.
5. Verkeerd wachtwoord: verwacht een duidelijke weigering in het tabblad.
6. Wijzig de regel in `known_hosts` (andere sleutel van hetzelfde type): verwacht "GEWIJZIGD", geen wachtwoordvraag.
7. Aanmelding *Sleutelbestand* (OpenSSH-sleutel, met en zonder wachtwoordzin) en *OpenSSH-agent* (`ssh-add`): werkt.
8. SSH-server achter de jumphost met dezelfde route: verwacht een terminal; de hostsleutel van de doelserver wordt
   als die van de echte server gecontroleerd (geen `127.0.0.x` in `known_hosts`).
9. Twee servers via dezelfde jumphost tegelijk: één SSH-verbinding (één hostsleutelvraag), beide sessies werken.
10. Verbreek het netwerk kort en kies *Opnieuw verbinden*: de tunnel bouwt zich opnieuw op.
11. `netstat -ano`: de doorverbinding luistert alleen op `127.0.0.x`; een ander programma (bijv. `mstsc` naar die
    poort) wordt geweigerd.
12. `debug.log`: geen wachtwoord of wachtwoordzin.

## 16. PuTTY-sleutels en Pageant (issue #54)

1. Jumphost met aanmelding *Sleutelbestand* en een `.ppk` (PuTTYgen, versie 3, met wachtwoordzin; en een oude v2).
   Verwacht: wachtwoordzinvraag, daarna werkt de verbinding. Verkeerde wachtwoordzin: duidelijke melding.
2. Jumphost met aanmelding *Pageant (PuTTY)*, Pageant gestart met de sleutel erin: werkt zonder vraag. Pageant
   gesloten: melding "Pageant is niet gevonden".
3. SSH-server, tab SSH: *Agent: Pageant*, sleutelbestand een `.ppk`. Verwacht: ssh logt in met de sleutel uit
   Pageant; de `.ppk` staat niet op de opdrachtregel. Zonder Pageant: duidelijke melding in het tabblad.
4. *Agent: Pageant* op een groep: servers in de groep erven het.
5. *Agent: Geen* met een sleutel in de Windows-agent: ssh gebruikt die sleutel niet meer.
6. PuTTY-import van een sessie met een `.ppk`: de server krijgt sleutelbestand plus *Agent: Pageant*, met de melding.

## 17. Windows LAPS (issue #55)

Nodig: een domein met Windows LAPS (en liefst een computer met Legacy LAPS), een account met leesrecht en een zonder.

1. Server, tab LAPS: aanzetten, route Direct. Verbind. Verwacht: "LAPS-wachtwoord ophalen uit Active Directory..."
   in het tabblad, daarna aanmelding als de lokale beheerder zonder wachtwoordvraag. `debug.log` noemt het attribuut
   en `COMPUTER\account`, nooit het wachtwoord.
2. Versleuteld wachtwoord (`ADPasswordEncryptionEnabled`) met een account dat mag ontsleutelen: werkt. Met een account
   dat het niet mag: melding over ontsleutelen in het tabblad.
3. Account zonder leesrecht: melding "LAPS beheert deze computer, maar je account mag het wachtwoord niet lezen".
4. Legacy LAPS: aanmelding als het account uit *Accountnaam bij Legacy LAPS*.
5. *AD-account om mee te lezen* ingevuld: wachtwoordvraag met het domein erbij; Annuleren = niet verbonden.
6. Route Tailscale/WireGuard/SSH-jumphost met LAPS aan: duidelijke weigering in het tabblad.
7. Servernaam als IP-adres: melding dat LAPS de computernaam nodig heeft.
8. LAPS op een groep: servers erven het; het `.rdg` blijft ongewijzigd (`rdcmxLaps` alleen in sidecar/`.rdcx`).
9. Server met een ongeldig certificaat: de verbinding wordt geweigerd (verplichte serverauthenticatie).

## Extra controles
- **Doel offline:** sluit Tailscale op de doel-pc en verbind. Verwacht direct de melding "<naam> is offline in het tailnet (laatst gezien: …)", geen algemene RDP-fout. Start Tailscale daar weer en kies *Opnieuw verbinden*: werkt.

- **Kluis vergrendeld:** vergrendel de kluis (Bestand > Wachtwoordkluis vergrendelen) en verbind via Tailscale met
  een opgeslagen auth key, of via een gateway met een opgeslagen wachtwoord. Verwacht: vraag om het hoofdwachtwoord.
  Annuleren geeft bij Tailscale een melding in de tab, bij de gateway vraagt Windows het wachtwoord.
- **Opties > Wachtwoorden onthouden uit:** verwacht een vraag. Daarna zijn opgeslagen auth keys en
  gateway-wachtwoorden weg, en moet een niet-ephemeral netwerk opnieuw inloggen.
- **Netwerk of gateway verwijderen** terwijl een route ernaar verwijst: verwacht een weigering met het aantal
  routes.
- **Bestand meenemen naar een andere pc:** de definities zijn er, de geheimen niet. Verwacht: een vraag om de auth
  key, of de browser-login.
