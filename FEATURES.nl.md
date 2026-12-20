# Functies van RDCManagerX

[English](FEATURES.md) | **Nederlands** · Terug naar de [README](README.nl.md) · Volledige handleiding: [mvanrijnen.github.io/RDCManagerX](https://mvanrijnen.github.io/RDCManagerX/nl/)

Een kort overzicht van alles wat RDCManagerX doet. De README en de handleiding leggen elk onderdeel uitgebreid uit.

## RDP-sessies

- **Dynamische resolutie:** de remote desktop volgt de grootte van het vak of venster, zonder opnieuw te verbinden en
  zonder smart sizing. Andere weergavemodi per server of groep: venstergrootte bij verbinden, een vaste grootte, of
  volledig scherm.
- **Bureaubladschaal** per server of groep (automatisch volgt de DPI van de monitor), en per open sessie via het
  tabbladmenu.
- **Tabbladen** voor elke sessie: slepen om te ordenen of naar een ander vak. Een server kiezen in de boom toont zijn
  tabblad.
- **[Multi-view](README.nl.md#multi-view-gesplitst-scherm):** twee vakken naast of onder elkaar, of een raster van 4
  of 8.
- Een sessie **losmaken** in een eigen venster, of **volledig scherm**; het venster sluiten zet hem terug.
- **Groep verbinden:** alle servers van een groep (en subgroepen) met één aanmeldvraag, verdeeld over de vakken.
- Instellingen voor **[gebruikerservaring](README.nl.md#gebruikerservaring)** zoals in mstsc (verbindingssnelheid,
  achtergrond, lettertypevloeiing, ...), automatisch opnieuw verbinden en *sessie actief houden*.
- Lokale bronnen (klembord, stations, printers, smartcards, geluid, ...), console-/adminsessie, startprogramma,
  load-balance-info.

## Bestanden en indeling

- **Compatibel met RDCMan:** leest en schrijft `.rdg`-bestanden; een ongewijzigd bestand wordt byte voor byte
  teruggeschreven, en RDCMan kan het blijven openen. Eigen formaat `.rdcx` (JSON) als alternatief.
- Meerdere bestanden tegelijk open, elk als hoofdknooppunt in de boom; groepen en servers met **overerfde
  instellingen**.
- **Zoeken** (Ctrl+F) filtert de boom op naam of host.
- De lijsten **Verbonden**, **Recent** en **Favorieten** bovenaan de boom.
- Credential-profielen, server dupliceren (Ctrl+Shift+D), slepen en neerzetten, optioneel automatisch opslaan, een
  eenmalige `.bak` en herkenning van wijzigingen door een ander programma.
- **[Snelkoppeling per omgeving](README.nl.md#snelkoppeling-per-omgeving):** open bepaalde bestanden vanaf de
  opdrachtregel, met `/title:` voor de titelbalk.

## Verbindingsroutes

Per server of groep ([details](README.nl.md#verbindingsroutes)):

- **Direct**, met de gateway-instellingen van RDCMan.
- **[RD Gateway](README.nl.md#rd-gateway)**-definities per bestand, wachtwoord in de kluis.
- **[Tailscale](README.nl.md#tailscale)** ingebouwd: geen Tailscale-client nodig, alleen het eigen verkeer van
  RDCManagerX gaat door het tailnet. **Beveiliging controleren** meldt een beleid dat alles toestaat, een ontbrekende
  tag, Tailnet Lock, gedeelde apparaten, routes en (desgewenst) open poorten op je doel-pc's.
- **WireGuard**-tunnel in user space: geen driver, geen beheerdersrechten, geen WireGuard-app; importeer een
  `.conf`-bestand.
- **SSH-jumphost** (bastion): RDP en SSH via een SSH-tunnel naar de jumphost, met wachtwoord, sleutelbestand (ook
  PuTTY `.ppk`), de OpenSSH-agent of Pageant; de sleutel van de jumphost wordt gecontroleerd tegen je known_hosts, en geen ander programma kan de
  tunnel gebruiken.

## Terminaltabbladen

- **[SSH](README.nl.md#terminaltabbladen)** met de OpenSSH-client van Windows, ook via Tailscale of WireGuard;
  de controle via known_hosts blijft aan. Sleutels uit een bestand, de OpenSSH-agent van Windows of Pageant (ook
  PuTTY-sleutels `.ppk`).
- **Kopiëren en plakken** zoals in Windows Terminal, optioneel **kopiëren bij selecteren** zoals in PuTTY.
- **PowerShell remoting** (Enter-PSSession via HTTPS of HTTP, Kerberos/Negotiate).
- **Lokale shells** (cmd, Windows PowerShell, PowerShell 7) met een startmap en startcommando, optioneel als
  administrator in een apart venster met verhoogde rechten.
- **Openen in Windows Terminal** in plaats van een tabblad, voor shells, SSH (route Direct) en PowerShell remoting.
- **PuTTY-sessies importeren.**

## Active Directory

- Koppel een groep aan een **OU**: computers worden servers, sub-OU's worden groepen, vernieuwd op verzoek of bij
  het openen van het bestand ([details](README.nl.md#active-directory)).
- **Windows LAPS**: haal het wachtwoord van de lokale beheerder pas bij het verbinden uit AD (Windows LAPS, ook
  versleuteld, en Legacy LAPS); wordt nooit opgeslagen.

## Bereikbaarheid

- Optionele **ping** op de achtergrond (ICMP, met TCP als terugval) met gekleurde serverpictogrammen: bereikbaar,
  niet bereikbaar, of **verkeerde host** (een verouderd DNS-record dat naar een andere computer wijst, gevonden via
  NetBIOS).
- Tooltips met sessiestatus, laatst gezien en de opmerking; **Wake-on-LAN** per server.

## Beveiliging

- **[Wachtwoordkluis](README.nl.md#hoe-wachtwoorden-worden-opgeslagen)** (standaard uit): een hoofdwachtwoord dat
  nooit wordt opgeslagen, AES-256-GCM per wachtwoord, Windows Referentiebeheer met DPAPI, automatisch vergrendelen.
- Een onthouden wachtwoord gaat **alleen naar hosts die je hebt goedgekeurd**; met een wachtwoord uit de kluis wordt
  het servercertificaat streng gecontroleerd bij directe en gateway-routes.
- Wachtwoorden komen nooit in bestanden, instellingen of het logboek; wachtwoorden in een RDCMan-bestand worden bij
  het openen verwijderd.
- Een **waarschuwing** als een bestand stations, poorten of apparaten deelt, of een startprogramma of startcommando
  uitvoert.
- DLL's worden alleen uit System32 geladen of gecontroleerd op SHA-256; een waarschuwing bij starten vanuit de map
  Downloads.

## Interface

- **Engels en Nederlands**, volgens de weergavetaal van Windows of gekozen in Opties.
- **Licht, donker** of volgens Windows.
- Vensterindeling onthouden per monitorconfiguratie.
- Uitleg (hints) bij elk veld; de **online handleiding** opent met F1.
- **Controle op updates** eens per dag (uit te zetten): leest alleen de nieuwste versie van GitHub en downloadt of
  installeert nooit iets.
- **Debuglog** voor het oplossen van problemen (Help > Debuglog, of `/debuglog`).

## Installeren

- **setup.exe** (alle gebruikers of alleen jij), **MSI** (Intune, GPO, SCCM) of een **portable zip**.
- **[Pakketbeheerders](README.nl.md#pakketbeheerders):** Scoop nu; winget en Chocolatey volgen.
- Windows 10/11, 64-bit. Gratis en open source (MIT).
