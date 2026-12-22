# RDCManagerX

[English](README.md) | **Nederlands**

<p>
  <a href="https://www.embarcadero.com/products/delphi"><img alt="Made with Delphi" src="https://img.shields.io/badge/Made_with-Delphi-EE1F35?style=for-the-badge&logo=delphi&logoColor=white"></a>
  <img alt="Windows 10 | 11 x64" src="https://img.shields.io/badge/Windows-10_%7C_11_x64-0078D4?style=for-the-badge&logo=windows&logoColor=white">
  <a href="LICENSE"><img alt="License MIT" src="https://img.shields.io/badge/license-MIT-green?style=for-the-badge"></a>
  <a href="https://mvanrijnen.github.io/RDCManagerX/nl/"><img alt="Manual EN | NL" src="https://img.shields.io/badge/manual-EN_%7C_NL-2f7fd8?style=for-the-badge"></a>
  <a href="#pakketbeheerders"><img alt="Scoop" src="https://img.shields.io/scoop/v/rdcmanagerx?bucket=https%3A%2F%2Fgithub.com%2Fmvanrijnen%2FRDCManagerX&style=for-the-badge&logo=windows-terminal&logoColor=white&label=scoop"></a>
  <a href="https://community.chocolatey.org/packages/rdcmanagerx"><img alt="Chocolatey" src="https://img.shields.io/chocolatey/v/rdcmanagerx?style=for-the-badge&logo=chocolatey&logoColor=white&label=chocolatey"></a>
  <a href="https://alternativeto.net/software/rdcmanagerx/about/?utm_source=badge&utm_medium=referral"><img alt="RDCManagerX | AlternativeTo" src="https://alternativeto.net/static/badges/badge-compact-color.svg" height="28"></a>
</p>

✨ **Alle functies in één overzicht: [FEATURES.nl.md](FEATURES.nl.md)**

📖 **Handleiding (Nederlands / Engels, HTML en PDF): [mvanrijnen.github.io/RDCManagerX](https://mvanrijnen.github.io/RDCManagerX/nl/)**

![RDCManagerX in de praktijk: twee vakken met live sessies naast een Active Directory-groep (namen geanonimiseerd)](Docs/images/work-splitview.jpg)

Een RDP-verbindingsbeheerder in de stijl van Microsoft Remote Desktop Connection Manager (RDCMan). Het programma
leest en schrijft `.rdg`-bestanden van RDCMan en heeft een eigen formaat, `.rdcx`.

Het belangrijkste verschil met RDCMan is **dynamische resolutie**: de sessie past zich aan de venstergrootte aan.
Daarnaast heeft RDCManagerX een **multi-view** (gesplitst scherm met meerdere sessies naast elkaar), een
wachtwoordkluis, Wake-on-LAN, een optionele **bereikbaarheidscontrole** in de boom, routes via **Tailscale**, een **WireGuard**-tunnel of een
**RD Gateway**, en **terminaltabbladen** voor SSH, PowerShell remoting en lokale shells naast de RDP-sessies.

![Illustratie: het venster wordt kleiner en groter gemaakt en de remote desktop volgt de nieuwe grootte zonder opnieuw te verbinden (demonamen)](Docs/images/dynamic-resolution.gif)

*Dynamische resolutie: de remote desktop volgt het venster, zonder opnieuw te verbinden en zonder smart sizing (illustratie).*

Windows, 64-bit. Gebouwd met Delphi 13.

## Een alternatief voor RDCMan, Extern bureaublad en Royal TS

RDCManagerX is gratis en open source (MIT): geen licentie, geen account, geen cloud. Eén portable exe, of een
setup.exe of MSI.

- **Overstappen van RDCMan:** open je bestaande `.rdg`-bestanden zoals ze zijn. Groepen, servers,
  credential-profielen en gateway-instellingen blijven behouden, instellingen die RDCManagerX niet kent blijven
  staan, en de eigen extra's gaan in een apart bestand, zodat RDCMan hetzelfde bestand kan blijven openen. Daarbij
  krijg je dynamische resolutie, een gesplitst scherm, een wachtwoordkluis, routes via Tailscale en WireGuard, en
  SSH- en PowerShell-tabbladen.
- **Overstappen van Extern bureaublad (mstsc):** dezelfde RDP-engine (het ActiveX-control van mstsc), en de sessie
  volgt de venstergrootte net als in mstsc. Maar alle servers staan in één boom, openen in tabbladen en een gesplitst
  scherm in plaats van één venster per verbinding, en instellingen erven per groep.
- **Overstappen van Royal TS, Remote Desktop Manager of mRemoteNG:** een klein, native Windows-programma dat zich
  richt op RDP goed doen: sessies die meeschalen zonder opnieuw te verbinden, compatibiliteit met `.rdg`, en
  Tailscale en WireGuard ingebouwd zonder een VPN-client te installeren.

**Trefwoorden:** Delphi, Delphi 13, VCL, Object Pascal, RDP, Remote Desktop, Remote Desktop Protocol, RDP client,
RDP manager, RDCMan, Remote Desktop Connection Manager, RDCMan alternative, mstsc alternative, Royal TS alternative,
Remote Desktop Manager alternative, mRemoteNG alternative, mstsc, mstscax, RD Gateway,
RDP Gateway, Remote Desktop Gateway, Tailscale, tsnet, WireGuard, dynamic resolution, multi-view, split screen,
Wake-on-LAN, SSH, OpenSSH, PowerShell remoting, WinRM, PuTTY import, terminal, Windows.

---

## Multi-view (gesplitst scherm)

Werk met meerdere sessies tegelijk: het sessiegebied kan worden verdeeld in een raster van vakken, elk met eigen tabs.
Kies een indeling in het menu **Beeld**:

![Vier sessies in een raster van 2x2, donker thema (de demoservers zijn niet bereikbaar, dus elk vak toont de reden)](Docs/images/splitview-nl.png)

- snelle keuzes: 1 vak, 2/3/4 naast elkaar, 2 boven elkaar, 2×2, 3×2 en 4×2;
- **Aangepast…**: elk raster tot 6 kolommen × 3 rijen;
- **Gelijk verdelen** zet de splitters terug.

Zo werkt het:

- **Elk vak heeft een eigen tabbalk.** Sleep een tab naar een ander vak (of kies in het tabmenu *Naar het volgende
  vak verplaatsen*) om die sessie daar te tonen; sleep binnen een tabbalk om de volgorde te wijzigen.
- **Splitters** tussen de vakken zijn versleepbaar; de maten worden onthouden.
- **Dynamische resolutie per vak:** elke sessie volgt de grootte van haar eigen vak, ook tijdens het slepen van een
  splitter.
- **Een hele groep verbinden** (*Server > Alle servers verbinden*): de sessies worden over de vakken verdeeld en de
  aanmeldgegevens worden één keer gevraagd.
- Klik op een sessie of een leeg vak om het actief te maken (accentlijn onder de tabbalk); nieuwe verbindingen openen
  daar.
- Een sessie kan ook naar een **eigen venster** of **volledig scherm** (tabmenu) en terug, zonder opnieuw te verbinden.

De indeling (raster en splitterposities) staat in de app-instellingen, niet in het verbindingsbestand.

---

## Gebruikerservaring

Het tabblad *Gebruikerservaring* (per server of groep, erft zoals alle instellingen) heeft de opties van het tabblad
Ervaring in mstsc: verbindingssnelheid (een keuze zet de vinkjes zoals mstsc dat doet), bureaubladachtergrond,
vloeiende lettertypen, bureaubladsamenstelling, vensterinhoud tijdens slepen, animaties, visuele stijlen,
bitmapcache en automatisch opnieuw verbinden. Daarnaast stuurt **Sessie actief houden** af en toe een kleine
muisbeweging naar de sessie zolang je er niet in werkt, zodat de server niet vergrendelt of de schermbeveiliging start.

<img src="Docs/images/settings-experience-nl.png" width="480" alt="Eigenschappen, tabblad Gebruikerservaring">

## Snelkoppeling per omgeving

Start RDCManagerX met bestanden op de opdrachtregel om alleen die te openen, bijvoorbeeld een snelkoppeling per klant:
`RDCManagerX.exe "D:\Beheer\Klant A.rdcx" /title:"Klant A"`. De bestanden van een gewone start blijven zoals ze zijn,
en `/title:` zet een achtervoegsel in de titelbalk en op de taakbalk (*RDCManagerX - Klant A*); zonder `/title:` is dat de bestandsnaam.

## Terminaltabbladen

Naast RDP kan een server ook een **SSH**-server zijn (OpenSSH-client van Windows), een doel voor **PowerShell
remoting** (`Enter-PSSession`, standaard via HTTPS) of een **lokale shell** (cmd, Windows PowerShell of PowerShell 7,
optioneel met startmap en opdracht). Kies dat op de tab **Type** van Eigenschappen; het opent in een terminaltabblad naast
je RDP-sessies. Een lokale shell kan **als administrator** draaien: Windows vraagt toestemming (UAC) en de shell opent in
een apart verhoogd venster, zodat RDCManagerX zelf en je RDP-sessies gewoon zonder verhoogde rechten blijven draaien.
**Server > PuTTY-sessies importeren** zet opgeslagen PuTTY-SSH-sessies om in servers. SSH werkt ook via de Tailscale- en
WireGuard-route (`ssh.exe` controleert dan nog steeds de hostsleutel van de echte server). Sleutels komen uit een
sleutelbestand, de OpenSSH-agent van Windows of **Pageant** (kies de agent per server of groep op de tab SSH); een
PuTTY-sleutel (`.ppk`) werkt via Pageant. Meer in de handleiding.

## Active Directory

Een groep kun je koppelen aan een AD-OU (**Eigenschappen > Active Directory**, bijvoorbeeld
`OU=Computers,DC=contoso,DC=com`). **Server > Verversen vanuit Active Directory** vult de groep dan met de computers in
die OU, met sub-OU's als subgroepen (alleen OU's met computers erin; of plat), met je eigen Windows-account (ondertekende en versleutelde LDAP, alleen
lezen). De computers worden gewone servers in het bestand: de instellingen van de groep gelden voor hen, en hun eigen
instellingen en favorieten blijven bij verversen bewaard. Computers die uit AD verdwenen zijn worden verwijderd (niet
zolang er een sessie open is); zelf toegevoegde servers blijven staan. Optioneel ververst de groep bij het openen van
het bestand. De koppeling zelf erft niet over. De eerste keer dat een domeincontroller + OU bevraagd wordt, vraagt de
app per pc om bevestiging, omdat een bestand van iemand anders naar een vreemde LDAP-server kan wijzen.

### Windows LAPS

Op de tab **LAPS** (per server of groep, erft over) kan RDCManagerX bij het verbinden het wachtwoord van de lokale
beheerder uit Active Directory halen: Windows LAPS (`msLAPS-EncryptedPassword`, ontsleuteld als je account dat mag,
of `msLAPS-Password`) of Legacy LAPS (`ms-Mcs-AdmPwd`, met de accountnaam uit de instellingen, standaard
`Administrator`). AD wordt gelezen met je eigen Windows-account of met een ander account waarvan het wachtwoord bij
elke verbinding wordt gevraagd. Het LAPS-wachtwoord wordt nergens opgeslagen (niet in de kluis, het bestand of de log)
en gaat alleen naar de computer zelf, via route Direct of RDP-gateway met verplichte serverauthenticatie. Mag je
account het wachtwoord niet lezen of ontsleutelen, dan meldt het tabblad dat. ⚠️ **Nog niet getest** met een echt
domein.

## Aanmelden

Het wachtwoord wordt bij elke verbinding gevraagd, tenzij het onthouden is in de wachtwoordkluis (*Wachtwoorden
onthouden* in Opties, standaard uit; het vinkje in de aanmeldvraag staat nooit vanzelf aan). **Gebruikersnaam en domein**
onthouden staat daar los van, nooit het wachtwoord: **op deze pc** (alleen voor jou, het bestand verandert niet en jouw
waarde gaat voor wat het bestand zegt) of **in het bestand** (zoals op het tabblad *Aanmelden*). Bij een groep verbinden
geldt het voor de groep. Op het tabblad *Aanmelden* zet of wis je het per server of groep onder *Alleen op deze pc*.

<img src="Docs/images/logon-nl.png" width="400" alt="Aanmeldvraag">

### Hoe wachtwoorden worden opgeslagen

Er wordt niets opgeslagen tenzij je *Wachtwoorden onthouden* aanzet (**Bestand > Opties**) en in de aanmeldvraag
*Wachtwoord onthouden* aanvinkt. Dan geldt:

- **Hoofdwachtwoord:** bij het aanzetten van de optie kies je een hoofdwachtwoord (minstens 16 tekens, geen voor de
  hand liggende patronen). Dat wordt **nooit opgeslagen**: PBKDF2-HMAC-SHA256 met 600.000 iteraties en een
  willekeurige salt maakt er een AES-256-sleutel van. De kluis bewaart alleen de salt, het aantal iteraties en een
  versleutelde controlewaarde.
- **Elk wachtwoord** wordt versleuteld met **AES-256-GCM** (Windows CNG) en gebonden aan de accountnaam, zodat een item
  niet naar een ander account kan worden verplaatst.
- **Opslag:** de versleutelde items gaan naar **Windows Referentiebeheer** (Credential Manager), dat ze nog een keer
  versleutelt met **DPAPI** onder je Windows-account. Er gaat niets in het `.rdg`/`.rdcx`-bestand, `settings.json` of
  het logboek. Wachtwoorden in een RDCMan-bestand worden bij het openen verwijderd.
- **Gebonden aan hosts:** een onthouden wachtwoord gaat alleen naar de hosts die je ervoor hebt goedgekeurd. Een
  bestand dat een server naar een andere host laat wijzen, krijgt eerst een vraag (standaard *Nee*), nooit het
  wachtwoord.
- **Tijdens gebruik:** de sleutel staat in het geheugen, beschermd met `CryptProtectMemory`, en de kluis **vergrendelt
  zichzelf** na 15 minuten (instelbaar, 0 = nooit), of meteen met **Bestand > Wachtwoordkluis vergrendelen**.
  **Bestand > Hoofdwachtwoord wijzigen...** versleutelt alles opnieuw. Een wachtwoord dat de server weigert, wordt
  automatisch vergeten.
- **De optie uitzetten** verwijdert alle onthouden wachtwoorden (na bevestiging). Een vergeten hoofdwachtwoord is niet
  te herstellen: je kunt de kluis alleen leegmaken.

Waar het niet tegen beschermt: malware die als jouw Windows-gebruiker draait terwijl de kluis open is.

## Verbindingsroutes

Per server of groep stel je in hoe RDCManagerX de server bereikt: **Eigenschappen > Route**. Net als de andere
instellingen erft de route van de bovenliggende groep.

> **Let op:** een tunnelroute verbindt deze pc met een ander netwerk. Gebruik hem alleen met toestemming van de
> eigenaar van dat netwerk en binnen diens beveiligingsbeleid; RDCManagerX komt zonder enige garantie (zie
> [Disclaimer](#disclaimer)).

| Route | Wat er gebeurt |
|---|---|
| **Direct** (standaard) | Hetzelfde gedrag als vroeger. Ook de instellingen op de tab *Gateway* (RDCMan-compatibel) blijven gelden. |
| **Via Tailscale-netwerk** | RDCManagerX wordt zelf, tijdelijk, een apparaat in je tailnet en stuurt alleen zijn eigen RDP-verkeer daarover. Tailscale hoeft op deze pc niet geïnstalleerd te zijn. ⚠️ **Alleen veilig met een ACL in je tailnet** (zie [Tailscale](#tailscale)). |
| **Via SSH-jumphost** | Verbinden via een SSH-jumphost (bastion) uit **Bestand > SSH-jumphosts**. RDCManagerX zet de SSH-verbinding zelf op en tunnelt alleen deze sessie naar de server (zijn eigen poort, standaard 3389), zoals de jumphost hem bereikt; de tunnel sluit met de sessie. Wachtwoord, sleutelbestand (OpenSSH, PEM of PuTTY `.ppk`), de OpenSSH-agent of Pageant; de hostsleutel van de jumphost wordt gecontroleerd tegen je `known_hosts`. ⚠️ **Nog niet getest** met een echte bastion. |
| **Via WireGuard-tunnel** | RDCManagerX bouwt zelf een WireGuard-tunnel naar een bestaande WireGuard-server, in user space: geen stuurprogramma, geen beheerdersrechten, geen WireGuard-app nodig, en de rest van deze pc gebruikt de tunnel niet. Importeer een `.conf`-bestand of maak een sleutel via **Bestand > WireGuard-tunnels**. Alleen doelen binnen de AllowedIPs van de tunnel; namen alleen via de DNS in de tunnel. |
| **Via RDP-gateway** | Verbinden via een Microsoft RD Gateway uit de lijst van het bestand. ⚠️ **Nog niet getest.** |

<img src="Docs/images/settings-route-nl.png" width="480" alt="Eigenschappen, tabblad Route met een Tailscale-netwerk">

**SSH-jumphost.** Anders dan `ssh -L` opent de tunnel geen poort die andere programma's op deze pc kunnen gebruiken:
de bridge neemt alleen verbindingen van RDCManagerX zelf aan, net als bij Tailscale en WireGuard. De eerste keer
wordt een onbekende hostsleutel getoond met zijn vingerafdruk (vergelijk die met de beheerder van de jumphost) en na
"Vertrouwen" aan `known_hosts` toegevoegd; een gewijzigde sleutel wordt altijd geweigerd. Aanmelden gebeurt pas na de
controle van de hostsleutel, dus een wachtwoord gaat nooit naar een onverwachte server. *Adres vanaf de jumphost* is
de naam of het IP-adres van de server zoals de jumphost hem bereikt (de jumphost zoekt namen op). SSH-tabbladen
kunnen dezelfde route gebruiken.

De **definities** van netwerken, tunnels en gateways horen bij het bestand. Bij een `.rdg` staan ze in de sidecar
`<bestand>.rdg.rdcx.json`, bij een `.rdcx` in het bestand zelf. Het `.rdg`-bestand blijft daardoor ongewijzigd en
RDCMan kan het gewoon blijven openen.

**Geheimen staan nooit in het bestand.** Een auth key, de sleutel van een tailnet-node, een WireGuard-privésleutel, een gateway-wachtwoord en een wachtwoord of wachtwoordzin van een jumphost
staan alleen in de **wachtwoordkluis van deze pc**. Die is versleuteld met je hoofdwachtwoord (AES-256-GCM,
PBKDF2 met 600.000 rondes) en daarbovenop met DPAPI in Windows Referentiebeheer. Daarvoor moet *Wachtwoorden
onthouden* aan staan (Bestand > Opties).

Neem je een bestand mee naar een andere pc, dan gaan de definities mee, maar de geheimen niet. Op die pc vul je de
auth key of het wachtwoord één keer opnieuw in, of je logt in via de browser.

---

## Bereikbaarheid en status

![Acht open sessies als tabs; in de boom groen = bereikbaar, rood = niet bereikbaar (geanonimiseerd)](Docs/images/work-tabs.png)

RDCManagerX kan op de achtergrond controleren of servers bereikbaar zijn. Dit staat standaard **uit**. Je zet het aan
op een bestand, groep of server: **Eigenschappen > Route > Bereikbaarheid tonen in de boom**. Zet daarvoor eerst het
overerf-vinkje uit. Groepen en servers eronder erven de instelling.

Zo werkt de controle:

1. RDCManagerX stuurt een ping (ICMP, er zijn geen beheerdersrechten nodig). Komt er geen antwoord, dan probeert het
   een korte TCP-verbinding met de RDP-poort, omdat Windows ping vaak blokkeert.
2. Is de server bereikbaar, dan vraagt RDCManagerX via NetBIOS (UDP 137, zoals `nbtstat -A`) de computernaam op dat
   adres op. Komt die niet overeen, dan wijst het DNS-record waarschijnlijk naar een ander apparaat. Antwoordt er
   niemand via NetBIOS, of is de server met een IP-adres ingevoerd, dan wordt deze stap overgeslagen.

Alle servers worden tegelijk gecontroleerd, zonder dat de app daar trager van wordt. Het interval is standaard 30
seconden en stel je in bij **Bestand > Opties** (5 tot 3600 seconden). Alleen servers met route **Direct** worden
gecontroleerd: servers achter Tailscale of een gateway zijn vanaf deze pc niet rechtstreeks te bereiken. Het gaat
alleen om IPv4.

### Wat je ziet

Een server zonder open sessie krijgt een gekleurd icoon in de boom:

| Kleur | Betekenis |
|---|---|
| Blauw | Bereikbaarheid wordt niet gecontroleerd, of de eerste controle loopt nog |
| Groen | Bereikbaar |
| Rood | Niet bereikbaar |
| Oranje | Bereikbaar, maar op dat adres antwoordt een andere computer: het DNS-record is waarschijnlijk verouderd |

Een server met een sessie houdt het gewone icoon met een gekleurde stip: oranje betekent verbinden, groen verbonden en
rood een fout.

- **Statusbalk:** bij een geselecteerde server staat bijvoorbeeld *"dc01 is online (3 ms)"* of *"dc01 is niet
  bereikbaar (sinds 14:05)"*.
- **Tooltip in de boom:** bij een server staan de sessiestatus, de bereikbaarheid (met adres en reactietijd), wanneer
  hij voor het laatst bereikbaar was, de laatste controle en de opmerking. Bij een groep staat hoeveel servers
  bereikbaar zijn.

Oranje komt meestal door een verouderd DNS-record: het adres is via DHCP aan een ander apparaat uitgedeeld, maar het
oude record staat nog in de DNS. Verwijder het oude record en zet DNS-scavenging aan.

---

## Tailscale

> [!CAUTION]
> **Stel eerst een ACL in je tailnet in voordat je RDP via Tailscale gebruikt.** RDCManagerX kan dat niet voor je
> controleren (de ACL staat in de adminconsole van Tailscale), maar zonder ACL is deze route niet veilig.
>
> Het standaardbeleid van Tailscale staat **álles toe**: elk apparaat in je tailnet mag elk ander apparaat bereiken,
> op elke poort. Zet je RDP open voor Tailscale zonder ACL, dan kan **elk** apparaat in je tailnet (een oude
> telefoon, een gedeelde laptop, een gehackt apparaat) RDP doen naar je pc. Alleen het Windows-wachtwoord houdt
> het dan nog tegen.
>
> Beperk RDP met een ACL tot de RDCManagerX-node(s) en de doel-pc's, haal de regel weg die alles toestaat, en
> controleer het met een `tests`-blok. Zie [Toegang beperken met een ACL](#toegang-beperken-met-een-acl).

> [!WARNING]
> **Je tailnet is je eigen verantwoordelijkheid.** RDCManagerX beveiligt alleen zijn eigen kant (lokale
> doorverbindingen alleen voor dit programma, doelen alleen binnen je eigen tailnet, geheimen in de kluis). Al het
> andere stel je zelf in, in de adminconsole van Tailscale, en een fout daar kan je pc's blootstellen. Weet wat je
> instelt, en **controleer de beveiliging van je tailnet regelmatig**, niet alleen één keer:
>
> - **Toegangsregels:** ACL/grants nog steeds minimaal, geen regel terug die alles toestaat, `tests`-blok slaagt nog.
> - **Apparaten:** verwijder apparaten die je niet meer gebruikt of niet herkent; controleer het verlopen van sleutels
>   en dat apparaatgoedkeuring (en Tailnet Lock, als je dat gebruikt) aanstaat.
> - **Auth keys:** korte geldigheid, met tag, trek sleutels in die je niet meer nodig hebt; liefst ephemeral of
>   eenmalig te gebruiken.
> - **Accounts:** MFA/SSO voor elke gebruiker, alleen de gebruikers en beheerders die toegang nodig hebben.
> - **Subnet routers, exit nodes en gedeelde apparaten:** alleen die je bewust wilt; ze vergroten wat bereikbaar is.
> - **Logs:** bekijk de configuratie- en netwerklogs op wijzigingen en verbindingen die je niet verwacht.
>
> Hetzelfde geldt voor een **WireGuard**-server: alleen de peers die nodig zijn, AllowedIPs zo smal mogelijk,
> sleutels regelmatig vervangen, en peers verwijderen van mensen of pc's die geen toegang meer nodig hebben. Zie ook
> de [Disclaimer](#disclaimer).

### Hoe het werkt

- **`tsbridge.dll`** zit ingebouwd in `RDCManagerX.exe` (gecomprimeerd); alleen de exe hoeft verspreid te worden.
  Bij het eerste gebruik pakt RDCManagerX hem uit naar `%LOCALAPPDATA%\RDCManagerX\bin\` en laadt hem daar, na
  controle van de controlesom. (Laden rechtstreeks uit het geheugen kan niet betrouwbaar met een Go-DLL, en
  beveiligingssoftware ziet dat als malware-gedrag.) Het is een Go-bibliotheek op basis van `tailscale.com/tsnet` en
  draait volledig in userspace. Er is geen TUN-driver, installatie of beheerrecht nodig.
- **Per netwerk start één node**, zodra de eerste sessie die het netwerk gebruikt verbindt. Het netwerk sluit weer
  als de laatste tab die het gebruikt dicht gaat, of als je de app afsluit.
- **Per sessie komt er een lokale doorverwijzing**, bijvoorbeeld `127.0.0.2:51234` → `thuis-pc:3389` in het
  tailnet. Daarmee verbindt de RDP-client. Tab, boom en meldingen tonen wel de echte servernaam.
  - Het lokale adres is bewust niet `127.0.0.1`, omdat de RDP-client verbindingen met de eigen loopback kan
    weigeren. Je stelt het per netwerk in.
  - De doorverwijzing blijft bestaan zolang de tab open is. Daardoor werken *Opnieuw verbinden* en het automatisch
    opnieuw verbinden van RDP gewoon.
- **Het doeladres** is de MagicDNS-naam of het 100.x-adres van de server. Standaard is dat de hostnaam van de server
  in RDCManagerX; afwijken kan via *Adres in het tailnet* op de tab Route. De poort komt van de tab *Verbinding*
  (standaard 3389).
- **Ephemeral** (standaard aan): de node verdwijnt uit je tailnet na het afsluiten en er wordt niets op schijf
  bewaard.
- **Niet-ephemeral:** de node-sleutels worden bewaard in
  `%LOCALAPPDATA%\RDCManagerX\tailscale\<netwerk-id>\state\state.dpapi`. Ze zijn versleuteld met een sleutel die
  alleen in de wachtwoordkluis staat (AES-256-GCM), met DPAPI daarbovenop. Inloggen hoeft dan maar één keer. Zet je
  *Wachtwoorden onthouden* uit of leeg je de kluis, dan is die sleutel weg en log je opnieuw in.
- **Zonder auth key** opent RDCManagerX de login-pagina van Tailscale in je browser.

### Netwerk toevoegen

**Bestand > Tailscale-netwerken… > Nieuw**:

| Veld | Betekenis |
|---|---|
| Naam | Bijv. "Thuis" of "Klant X". Je kiest het netwerk op deze naam bij de route. |
| Naam in het tailnet | De naam waaronder RDCManagerX als apparaat in je tailnet verschijnt. Leeg betekent `rdpclient-<computernaam>`. |
| Auth key | `tskey-auth-…`, optioneel. Leeg betekent inloggen via de browser. |
| Ephemeral | Zie hierboven. Zonder auth key zet je dit beter uit, anders log je bij elke start opnieuw in. |
| Control URL | Leeg is Tailscale zelf. Voor Headscale of een andere eigen control server vul je de URL in. |
| Lokaal adres | Standaard `127.0.0.2`. Moet een adres in 127.0.0.0/8 zijn. |

**Test verbinding** start het netwerk, toont het tailnet-adres en sluit het daarna weer.

**Beveiliging controleren** start het netwerk op dezelfde manier en meldt wat deze node van de beveiliging van je
tailnet kan zien:

- **Wie de RDCManagerX-node mag bereiken.** Die heeft helemaal geen inkomende verbindingen nodig. Mag elk apparaat
  hem op elke poort bereiken, dan staat het standaardbeleid "alles toestaan" vrijwel zeker nog aan: een waarschuwing.
- De **tag** van de node (zonder tag heeft hij de rechten van de gebruiker die hem aanmeldde), **Tailnet Lock**,
  apparaten die vanuit andere tailnets **gedeeld** zijn, **exit nodes** en **subnet routers**.
- Desgewenst, na een vraag (standaard Nee), **poorten op je doel-pc's**: korte TCP-verbindingen vanaf deze node naar
  SSH, RPC, SMB en WinRM op de servers in dit bestand die het netwerk gebruiken. Open poorten betekenen dat de ACL
  meer toestaat dan RDP. Er wordt niets verstuurd.

Het vindt alleen bekende fouten en is **geen garantie**: de ACL voor andere apparaten, MFA, auth keys en
apparaatgoedkeuring zie je alleen in de adminconsole. Blijf die zelf controleren (zie de controlelijst hierboven).

### Auth key maken

Ga in de Tailscale-adminconsole naar **Settings > Keys > Generate auth key**:

- **Reusable**, zodat dezelfde key op meerdere pc's en bij elke start werkt;
- **Ephemeral**, zodat de node verdwijnt als RDCManagerX stopt;
- **Pre-approved**, als device approval aan staat;
- **Tags**, bijvoorbeeld `tag:rdpclient`. Daarmee beperk je de toegang via de ACL hieronder.

**Auth keys verlopen**, standaard na 90 dagen. Daarna krijg je bij het verbinden een foutmelding over een ongeldige
of verlopen key. Maak dan een nieuwe aan en vul die in bij Tailscale-netwerken.

### Toegang beperken met een ACL

> [!WARNING]
> **Zonder ACL is RDP via Tailscale niet veilig.** Het standaardbeleid van Tailscale staat álles toe: elk apparaat
> mag elk ander apparaat bereiken. Een ACL zorgt dat alleen de RDCManagerX-node RDP naar de doel-pc's mag, en verder
> niemand.

Stel dit in onder **Access controls** in de adminconsole. Geef de doel-pc's de tag `tag:rdpserver` (adminconsole,
apparaat > *Edit ACL tags*) en gebruik voor RDCManagerX een auth key met de tag `tag:rdpclient`:

```json
{
  "tagOwners": {
    "tag:rdpclient": ["autogroup:admin"],
    "tag:rdpserver": ["autogroup:admin"]
  },
  "grants": [
    { "src": ["tag:rdpclient"], "dst": ["tag:rdpserver"], "ip": ["tcp:3389"] }
  ],
  "tests": [
    { "src": "tag:rdpclient", "accept": ["tag:rdpserver:3389"], "deny": ["tag:rdpserver:22", "tag:rdpserver:445"] }
  ]
}
```

Controleer daarna:

- **De regel die alles toestaat is weg.** Er mag geen grant of ACL meer staan met `"src": ["*"]` en `"dst": ["*"]`
  (of `"*:*"`). Zolang die er nog staat, voegt de regel hierboven niets toe.
- **Het `tests`-blok klopt.** De adminconsole weigert het opslaan als de regels iets anders doen dan de tests
  verwachten. Zo merk je een fout meteen.
- **Je eigen apparaten.** Een getagd apparaat hoort niet meer bij je gebruikersaccount. Wil je vanaf je eigen
  apparaten ook bij de doel-pc's, of bij elkaar, dan geef je die een eigen, zo klein mogelijke regel.

Liever een vast adres dan een tag? Dan kan het ook met `"hosts": { "thuis-pc": "100.x.y.z" }` en `"dst": ["thuis-pc"]`.

**Beveilig ook het tailnet zelf:**

- **MFA** op het account waarmee je bij Tailscale inlogt (Apple, Google, Microsoft, GitHub…). Dat account is de
  sleutel tot je hele tailnet.
- **Device approval** (*Settings > Device management*): een nieuw apparaat komt pas in het tailnet als jij het
  goedkeurt. Gebruik dan auth keys met *Pre-approved*.
- **Ephemeral auth keys met een tag** en een vervaldatum (zie hierboven).

### Op de doel-pc

- **Tailscale moet draaien**, gewoon geïnstalleerd, en Extern bureaublad moet aan staan.
- **Zet "Run unattended" aan** in het Tailscale-menu op de doel-pc. Anders verbindt Tailscale pas als er iemand
  lokaal is aangemeld, en is de pc na een herstart onbereikbaar tot je daar inlogt. Uitzetten kan nog steeds:
  *Disconnect* in het Tailscale-menu (of `tailscale down`) haalt de pc uit het tailnet tot je weer *Connect* kiest;
  *Exit* sluit alleen het pictogram en houdt de verbinding; de service *Tailscale* stoppen zet hem helemaal uit.
- **De Windows Firewall moet RDP toestaan vanaf de Tailscale-adapter, en alleen daar.** De standaardregel
  *Extern bureaublad* geldt vaak alleen voor het profiel *Privé/Domein*. Sta TCP 3389 toe vanaf `100.64.0.0/10` op
  de adapter `Tailscale` (PowerShell als beheerder):

  ```powershell
  New-NetFirewallRule -DisplayName "RDP via Tailscale" -Direction Inbound -Protocol TCP -LocalPort 3389 -RemoteAddress 100.64.0.0/10 -InterfaceAlias Tailscale -Action Allow
  ```

  - Zonder `-InterfaceAlias` geldt de regel op elke adapter. `100.64.0.0/10` is ook de CGNAT-reeks die sommige
    providers gebruiken.
  - Windows koppelt de regel aan die specifieke adapter. Installeer je Tailscale opnieuw, voer het commando dan
    opnieuw uit.
  - Controleer dat de standaardregels *Extern bureaublad* niet aan staan voor het profiel *Openbaar*:
    `Get-NetFirewallRule -Group '@FirewallAPI.dll,-28752' | Select-Object DisplayName, Enabled, Profile`
  - Test vanaf een apparaat buiten het tailnet: `Test-NetConnection <ip-van-doel-pc> -Port 3389` hoort
    `TcpTestSucceeded : False` te geven, tenzij je RDP binnen het LAN bewust toestaat.
- **NLA aan** (*Instellingen > Systeem > Extern bureaublad > Netwerkverificatie vereisen*), zodat er pas een
  aanmeldscherm komt na een geldige aanmelding.
- **Accountvergrendeling aan**, zodat wachtwoorden niet eindeloos geprobeerd kunnen worden. Controleer met
  `net accounts`. Staat de drempel op *Never*:
  `net accounts /lockoutthreshold:10 /lockoutduration:15 /lockoutwindow:15`.
- **Een sterk wachtwoord**, en alleen de nodige accounts in *Administrators* en *Extern bureaublad-gebruikers*.

### Certificaat en aanmelding

De RDP-client verbindt met `127.0.0.2` en niet met de echte servernaam. Dat heeft twee gevolgen:

- **Het servercertificaat** past niet bij `127.0.0.2`.
  - Bij *Serverauthenticatie: Waarschuwen* (tab Beveiliging) krijg je de bekende certificaatwaarschuwing, die je
    kunt accepteren.
  - Bij *Niet verbinden als verificatie mislukt* lukt de verbinding niet.
  - De ActiveX heeft geen eigenschap om de verwachte servernaam op te geven (`AuthenticationServiceClass` is alleen
    de SPN-serviceklasse).
- **Kerberos werkt niet**, dus NLA/CredSSP valt terug op **NTLM**. Met lokale accounts en Microsoft-accounts werkt
  dat. In een domein waar NTLM is geblokkeerd werkt de Tailscale-route niet.

### Netwerkgedrag

- **Rechtstreekse verbinding:** Tailscale probeert eerst een directe UDP-verbinding (WireGuard).
- **UDP geblokkeerd** (bijv. op een bedrijfsnetwerk): Tailscale valt automatisch terug op een **DERP-relay via
  HTTPS/443**. Dat werkt, maar is trager.
- **Een TLS-inspecterende bedrijfsproxy** kan de verbinding met de control server of DERP verstoren. Je ziet dan een
  time-out of een certificaatfout bij *Test verbinding*.

### Beveiliging

- **De tunnel is alleen voor RDCManagerX.**
  - De lokale poort luistert alleen op een loopback-adres (127.x), nooit op het netwerk. Een ander lokaal adres uit
    een bestand wordt genegeerd.
  - De poort wordt exclusief geclaimd, zodat een ander programma hem niet kan kapen.
  - Alleen verbindingen uit het RDCManagerX-proces zelf worden doorgestuurd; andere programma's op de pc worden
    geweigerd.
- **Alleen binnen het tailnet.** Het doel wordt opgezocht tussen de apparaten in het tailnet (MagicDNS-naam of
  100.x-adres, of een adres in een goedgekeurde subnet-route). Een naam of adres buiten het tailnet wordt geweigerd;
  RDCManagerX verbindt nooit stilletjes buiten Tailscale om. Een exit-node telt niet mee.
- **Alleen MagicDNS-namen van je eigen tailnet.** De naam die een apparaat zichzelf geeft telt standaard niet mee
  (anders kan een vreemd apparaat dat zich `srv` noemt het overnemen als de echte server weg of hernoemd is), en
  apparaten die vanuit een ander tailnet met je gedeeld zijn worden nooit gekozen. Beide kun je per netwerk toestaan
  in *Bestand > Tailscale-netwerken*; die keuze staat op deze pc, niet in het bestand. De verbindingsstatus toont welk
  apparaat gekozen is, bijv. `srv01.tail1234.ts.net (100.64.0.10)`.
- **Geheimen horen bij één server.** Een opgeslagen auth key en node-sleutel horen bij de control server waarvoor ze
  zijn ingevoerd, een gateway-wachtwoord bij die gateway (host en poort).
  - Een bestand dat een netwerk of gateway naar een andere server laat wijzen, krijgt het geheim dus niet.
  - Wijzig je de control URL of de gatewayserver, dan wordt het opgeslagen geheim gewist (met een vraag vooraf).
- **Control URL alleen via https** (http alleen naar localhost); anders kan de auth key onderweg worden onderschept.
- **Login-pagina alleen via https.** Alleen een https-adres wordt in de browser geopend; een ander "login-adres" van
  een control server wordt geweigerd.
- **Controlesom van de DLL.** RDCManagerX laadt alleen de `tsbridge.dll` waarvan de controlesom (SHA-256) in de exe
  is vastgelegd. Een vervangen of andere versie wordt geweigerd en verbinden via Tailscale is dan uitgeschakeld.

**Wat je zelf moet doen of weten:**
- **Open alleen bestanden die je vertrouwt.** Net als bij RDCMan kan een bestand een server, gateway of tailnet
  definiëren dat naar een vreemde server wijst. Jouw opgeslagen geheimen gaan daar niet heen, maar wat je bij het
  verbinden zelf invult wel.
- **Certificaatwaarschuwing via Tailscale:** de verbinding tot aan de server is door Tailscale versleuteld en
  geauthenticeerd (WireGuard, op apparaat-identiteit). De waarschuwing komt alleen doordat de naam `127.0.0.2` niet
  in het certificaat staat.
- **Geheimen in het geheugen:** tijdens het gebruik staan een auth key en wachtwoorden onvermijdelijk in het
  geheugen van het programma. RDCManagerX wist zijn eigen kopieën, maar de Go-runtime in `tsbridge.dll` kan dat niet
  garanderen. Bescherming tegen iemand die het geheugen van je lopende sessie kan lezen is er niet; dat geldt voor
  elk programma.

### Problemen oplossen

Zet **Help > Debuglog > Debuglog bijhouden** aan (blijft aan bij volgende starts tot je het uitzet) of start RDCManagerX
met `/debuglog` (alleen die keer). Dan komen er twee logs in `%LOCALAPPDATA%\RDCManagerX\`:

- `debug.log` (RDCManagerX);
- `tsbridge-<netwerk-id>.log` (Tailscale).

`debug.log` toont verbinden, verbreken met de reden, wijzigingen van de resolutie en onverwachte fouten met de plek in
het programma waar ze optraden; voeg het toe als je een probleem meldt. Wachtwoorden en auth keys komen nooit in de logs
(server- en gebruikersnamen wel, dus kijk het na voordat je het deelt). In hetzelfde menu open en leeg je `debug.log`:
leeg het vlak voordat je een probleem nabootst. Er worden nooit logs naar Tailscale gestuurd
(`TS_NO_LOGS_NO_SUPPORT`).

**Zwart beeld na een tijd niets doen, sessie nog verbonden** (opnieuw verbinden helpt): meestal ligt het aan de
doel-pc, aan de schermbeveiliging of het uitschakelen van het scherm samen met het WDDM-beeldstuurprogramma voor RDP.
Controleer op de doel-pc met [`Tools/rdp-check.ps1`](Tools/rdp-check.ps1) en los het op met
[`Tools/rdp-blackscreen-fix.ps1`](Tools/rdp-blackscreen-fix.ps1) (als administrator; eerst een back-up, `-Undo` zet terug;
daarna opnieuw opstarten). Starten met `powershell -NoProfile -ExecutionPolicy Bypass -File rdp-blackscreen-fix.ps1`.

---

## RD Gateway

> [!IMPORTANT]
> **De RD Gateway-route is nog niet getest** met een echte RD Gateway. Hij is gebouwd volgens de documentatie
> van de Remote Desktop-ActiveX, maar houd rekening met onvolkomenheden. Feedback en meldingen zijn welkom.

**Bestand > RDP-gateways… > Nieuw**:

| Veld | Betekenis |
|---|---|
| Gatewayserver / Poort | Bijv. `rdg.voorbeeld.nl`. Een lege poort betekent 443. |
| Gebruiken | *Altijd*, of *Altijd behalve voor lokale adressen*. (*Automatisch detecteren* wordt niet meer aangeboden: dat volgt het gatewaybeleid van de pc en kan direct verbinden; een oude waarde verbindt als *Altijd*.) |
| Aanmeldgegevens | *Dezelfde als voor de sessie*, *Eigen* (gebruiker, domein en wachtwoord; het wachtwoord in de kluis), *Vragen bij verbinden*, of *Smartcard*. |
| Aanmeldmethode | *Wachtwoord (NTLM)*, *Smartcard* of *Automatisch*. |

Kies daarna per server of groep **Eigenschappen > Route > Via RDP-gateway**.

- **Eigen aanmeldgegevens zonder opgeslagen wachtwoord:** Windows vraagt er dan bij het verbinden zelf om.
- **Client zonder gateway-ondersteuning:** ondersteunt de Remote Desktop-client op de pc geen gateway
  (`GatewayIsSupported`), dan krijg je een foutmelding en wordt er niet stilletjes direct verbonden.
- **Route Direct:** de gateway-instellingen in het `.rdg` (tab *Gateway*, RDCMan-compatibel) werken ongewijzigd.
  Route *Via RDP-gateway* negeert ze en gebruikt alleen de gekozen gateway.
- **Smartcard-gateway:** krijgt nooit de aanmeldgegevens van de server (niet gedeeld, geen wachtwoord).
- **Gatewayfouten:** ligt het aan de gateway (niet bereikbaar, certificaat, geweigerd door het CAP/RAP-beleid,
  verbroken door de gateway), dan zegt het tabblad dat en wat je kunt controleren, in plaats van een algemene melding.
- **Time-out:** *Eigenschappen > Gebruikerservaring > Time-out verbinden* (seconden, 0 = de standaard van Windows,
  ongeveer 2 minuten).

---

## Installeren

Elke release heeft drie downloads (Windows 10/11, 64-bit):

| Download | Voor |
|---|---|
| `RDCManagerX-<versie>-setup.exe` | Installatieprogramma: voor alle gebruikers (Program Files, beheerdersrechten nodig) of alleen voor jou (geen beheerdersrechten). Startmenu, optioneel een bureaubladpictogram en bestandstypen (`.rdcx`, optioneel `.rdg`), verwijderen via Windows-instellingen. |
| `RDCManagerX-<versie>-win64.msi` | Hetzelfde voor uitrol (Intune, GPO, SCCM): per machine, `msiexec /i RDCManagerX-<versie>-win64.msi /qn`. |
| `RDCManagerX-<versie>-win64.zip` | Portable: één exe, geen installatie. |

De exe (ook die in de zip), de setup.exe met zijn uninstaller en de MSI zijn vanaf versie 2026.12.21 ondertekend met een open-source code-signing-certificaat van Certum (uitgever "Open Source Developer"; rechtsklik > Eigenschappen > Digitale handtekeningen). Windows SmartScreen kan de eerste weken nog waarschuwen, tot het certificaat reputatie heeft opgebouwd. `tsbridge.dll` is bewust niet ondertekend: de exe controleert hem op SHA-256 (zie [BUILDING.nl.md](BUILDING.nl.md#code-signing)).

De geïnstalleerde versies zetten `tsbridge.dll` en `WebView2Loader.dll` naast de exe; de app gebruikt ze alleen als hun SHA-256 bij zijn eigen build hoort. De portable exe heeft ze ingebouwd en pakt ze bij het eerste gebruik uit naar `%LOCALAPPDATA%\RDCManagerX\bin`. Instellingen en de wachtwoordkluis zijn voor beide hetzelfde, en verwijderen laat ze staan.

Installeer óf de setup.exe óf de MSI, niet allebei: ze gebruiken dezelfde map in Program Files, dus elk weigert te installeren zolang de andere er staat. In Windows Instellingen > Apps toont de MSI het versienummer als `26.12.8002` in plaats van `2026.12.08.002`, omdat Windows Installer geen jaartal van vier cijfers toestaat; het is dezelfde build.

Voor de portable versie: pak de release uit in een eigen map, bijvoorbeeld `%LOCALAPPDATA%\Programs\RDCManagerX` of `C:\Program Files\RDCManagerX`, en start hem daar, niet vanuit de map Downloads: Windows zoekt sommige DLL's eerst naast de exe, en in Downloads kunnen bestanden staan die je niet bedoelde te starten. De app waarschuwt als hij vanuit Downloads gestart wordt.

### Pakketbeheerders

| Pakketbeheerder | Commando | Installeert |
|---|---|---|
| [Scoop](https://scoop.sh) | `scoop bucket add rdcmanagerx https://github.com/mvanrijnen/RDCManagerX`<br>`scoop install rdcmanagerx` | De portable versie; `scoop update` houdt hem bij. |
| [winget](https://learn.microsoft.com/windows/package-manager/) | `winget install mvanrijnen.RDCManagerX` | De setup.exe (alle gebruikers of `--scope user`), de MSI of de portable zip. *Wordt bij elke release automatisch aangemeld; tot de eerste aanmelding in de winget-repository is opgenomen: gebruik de download of Scoop.* |
| [Chocolatey](https://chocolatey.org) | `choco install rdcmanagerx` | De MSI (per machine). *Wordt bij elke release automatisch gepusht; nieuwe versies verschijnen na de moderatie van Chocolatey.* |

De manifests worden bij elke GitHub-release gemaakt door `Tools\make-packages.ps1` en staan in deze repository
(`Packaging\winget`, `Packaging\chocolatey`, `bucket`), zodat je kunt nakijken wat ze installeren. Ze verwijzen alleen
naar de release-bestanden (URL en SHA-256); de installers zelf bevatten ze niet. Bij het publiceren van een release maakt
de workflow `.github/workflows/packages.yml` ze opnieuw, opent de pull request bij `microsoft/winget-pkgs` en pusht het
Chocolatey-pakket (instellen voor de beheerder: [BUILDING.nl.md](BUILDING.nl.md)).

### Op de hoogte blijven

- De app kijkt bij het starten eens per dag of er een nieuwe versie is en meldt die één keer (Help > Controleren op
  updates... kijkt meteen; in Opties kun je de controle uitzetten). Hij opent alleen de releasepagina: er wordt niets
  gedownload of geïnstalleerd.
- Feedlezer: abonneer je op de feed met releases, [releases.atom](https://github.com/mvanrijnen/RDCManagerX/releases.atom).
- GitHub-account: **Watch > Custom > Releases** bovenaan deze pagina geeft een melding bij elke nieuwe release.

## Bouwen

Met Delphi 13 (Win64):

```
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
msbuild RDCManagerX.dproj /t:Build /p:Config=Release /p:Platform=Win64
```

Een verse clone bouwt met alleen Delphi: de Tailscale-bridge-DLL, de Engelse teksten en de handleiding staan in git
en zitten in de exe. **[BUILDING.nl.md](BUILDING.nl.md)** legt de tests uit, de Tailscale-bridge (`tsbridge.dll`, Go,
reproduceerbare build en hashcontrole), de vertaling, de handleiding en het releasepakket.

---

## Gemaakt met Delphi

RDCManagerX is geschreven in [Delphi](https://www.embarcadero.com/products/delphi) 13 Florence van Embarcadero (Object
Pascal, VCL): één native Win64-exe zonder aparte runtime, die portable draait of wordt geïnstalleerd met de setup.exe of
MSI. De routes via Tailscale, WireGuard en SSH-jumphost gebruiken een kleine Go-bibliotheek die in de exe is ingebed;
terminaltabbladen gebruiken de WebView2-runtime van Microsoft, die in Windows 11 zit. Zie [BUILDING.nl.md](BUILDING.nl.md)
om het zelf te bouwen.

---

## Totstandkoming

Het idee is afgeleid van [Remote Desktop Connection Manager (RDCMan)](https://learn.microsoft.com/sysinternals/downloads/rdcman)
van Microsoft Sysinternals: de opzet met een boom van groepen en servers, overerfbare instellingen en het
`.rdg`-bestandsformaat. Het is een eigen implementatie: er is geen code van RDCMan gebruikt. RDCManagerX is niet
verbonden aan Microsoft of Sysinternals.

Ontwikkeld door Maurits van Rijnen met hulp van [Claude](https://www.anthropic.com/claude) (Anthropic) via
[Claude Code](https://claude.com/claude-code). Claude staat als co-auteur in de commits.

## Disclaimer

RDCManagerX wordt geleverd **"as is"** (zoals het is), zonder enige garantie, onder de [MIT-licentie](LICENSE). Je
gebruikt het, ook de tunnelroutes (Tailscale, WireGuard, RD Gateway), op eigen risico: de auteur aanvaardt geen
aansprakelijkheid voor schade, gegevensverlies, beveiligingsincidenten of andere gevolgen van het gebruik. Je bent
zelf verantwoordelijk voor toestemming om verbinding te maken met de servers en netwerken waarmee je het gebruikt, en
voor het naleven van hun beveiligingsbeleid.
