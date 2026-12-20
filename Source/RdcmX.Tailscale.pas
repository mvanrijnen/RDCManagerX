unit RdcmX.Tailscale;

{
  Tailscale-route: RDCManagerX wordt zelf een node in een tailnet via tsbridge.dll (Go, tailscale.com/tsnet, volledig
  in userspace; geen installatie, driver of beheerrechten). Per RDP-sessie een lokale TCP-forward
  (127.0.0.2:<poort>) naar het doel in het tailnet; de RDP-control verbindt met die forward.

  - TRdcTsBridge: laadt de DLL dynamisch bij het eerste gebruik en ontlaadt hem NOOIT (een Go-DLL kan niet veilig
    ontladen worden). De DLL zit gecomprimeerd (gzip) als resource TSBRIDGE in de exe (de launcher kopieert alleen de
    exe) en wordt uitgepakt naar %LOCALAPPDATA%\RDCManagerX\bin\tsbridge-<hash>.dll; laden vanuit geheugen kan niet
    betrouwbaar met een Go-DLL en lijkt op malware-gedrag. Zonder resource (testproject): naast de exe. In beide gevallen
    alleen met de vastgelegde controlesom. Ontbreekt de DLL, dan is Available False met een uitleg in LoadError.
  - TRdcTailnet: één node (handle in de DLL). Up blokkeert: alleen vanuit een achtergrondthread aanroepen.
  - TRdcTailnetManager: nodes per netwerk-id met reference counting. Acquire start de node (op de achtergrond) bij
    de eerste gebruiker; Release sluit hem na de laatste. Een Release tijdens het starten breekt het starten af.

  Geheimen (auth key, state-sleutel) gaan alleen als JSON naar TsNetCreate; die tekst wordt daarna overschreven.
  Ze komen nooit in de log (de DLL filtert ze ook uit zijn eigen debuglog).
}

interface

uses
  Winapi.Windows,
  System.Classes,
  System.Generics.Collections,
  System.SysUtils,
  RdcmX.Credentials,
  RdcmX.Model;

const
  cTsBridgeDll = 'tsbridge.dll';
  cTsDefaultUpTimeoutMs = 120000; // ruim: interactieve login in de browser
  cWgUpTimeoutMs = 20000;
  cTsDefaultLocalAddress = '127.0.0.2';
  cRdcTunnelWireGuard = 'wireguard';
  cRdcTunnelSsh = 'ssh';
  cSshUpTimeoutMs = 30000;

  // Returncodes van tsbridge.dll
  cTsOk = 0;
  cTsInvalidHandle = -1;
  cTsInvalidArgs = -2;
  cTsTimeout = -3;
  cTsClosed = -4;
  cTsFailed = -5;
  cTsNotFound = -6;
  cTsOffline = -7;

type
  /// <summary>Configuratie van één node, zoals TsNetCreate die verwacht. Bevat geheimen: na gebruik Wipe.</summary>
  TRdcTailnetConfig = record
    Id: string;
    HostName: string;
    AuthKey: string;
    Ephemeral: Boolean;
    ControlUrl: string;
    Dir: string;
    StateKey: string; // base64, 32 bytes; verplicht bij niet-ephemeral
    LogFile: string;
    /// <summary>Opt-ins for resolving targets (from the app settings, never from the file): also match the host name a
    /// device chose itself; also devices shared in from another tailnet. Off = MagicDNS names of our own tailnet.</summary>
    MatchHostName: Boolean;
    AllowShared: Boolean;
    /// <summary>'' = a Tailscale node; cRdcTunnelWireGuard = a plain WireGuard tunnel (the Wg* fields; issue #8).</summary>
    Kind: string;
    WgPrivateKey: string;   // base64; secret
    WgPresharedKey: string; // base64; secret, optional
    WgPeerPublicKey: string;
    WgEndpoint: string;
    WgAddresses: TArray<string>;
    WgAllowedIPs: TArray<string>;
    WgDns: TArray<string>;
    WgKeepAlive: Integer;
    WgMtu: Integer;
    /// <summary>Kind cRdcTunnelSsh: an SSH jump host (issue #49). SshPassword and SshPassphrase are secrets.</summary>
    SshHost: string;
    SshPort: Integer;
    SshUser: string;
    SshAuth: string; // password, key or agent
    SshPassword: string;
    SshKeyFile: string;
    SshPassphrase: string;
    /// <summary>SHA256 fingerprint of an unknown host key the user approved for this connection.</summary>
    SshApprovedHostKey: string;
    function ToJson: string;
    procedure Wipe;
    /// <summary>"Tailscale" or "WireGuard", for messages.</summary>
    function KindCaption: string;
  end;

  /// <summary>What a target in the tailnet resolved to, plus the MagicDNS suffix of the tailnet (from this node's own
  /// name after login): together a stable identity for the vault's host approval.</summary>
  TRdcResolvedTarget = record
    Name: string;          // MagicDNS FQDN of the device (or the subnet router), without trailing dot
    Ip: string;
    TailnetSuffix: string; // e.g. tail1234.ts.net
    function Text: string;
  end;

  TRdcTailnetStatus = record
    State: string; // NoState, Starting, NeedsLogin, NeedsMachineAuth, Running, Stopped, Closed
    IPs: TArray<string>;
    DnsName: string;
    AuthUrl: string;
    LastError: string;
    function IsRunning: Boolean;
    class function FromJson(const AJson: string): TRdcTailnetStatus; static;
  end;

  TRdcTsBridge = class
  private
    class var FLoaded: Boolean;
    class var FAvailable: Boolean;
    class var FLoadError: string;
    class var FLock: TObject;
    class procedure EnsureLoaded; static;
  public
    class constructor Create;
    class destructor Destroy;
    /// <summary>True als tsbridge.dll geladen kon worden (laadt bij de eerste aanroep).</summary>
    class function Available: Boolean; static;
    /// <summary>Uitleg waarom de DLL niet beschikbaar is.</summary>
    class function LoadError: string; static;
    class function Version: string; static;
    /// <summary>Tekst bij een returncode van de DLL.</summary>
    class function CodeText(ACode: Integer): string; static;
    /// <summary>The bridge supports WireGuard tunnels (version 2 or newer).</summary>
    class function HasWireGuard: Boolean; static;
    /// <summary>The bridge can check a tailnet's security (version 3 or newer, issue #47).</summary>
    class function HasSecurityCheck: Boolean; static;
    /// <summary>The bridge supports SSH jump hosts (version 4 or newer, issue #49).</summary>
    class function HasSshJump: Boolean; static;
    /// <summary>Connects to the jump host in AConfig (host, port, user) just far enough to see its host key; JSON
    /// {status known|unknown|changed|error, fingerprint, keyType, error}. Blocks up to 30 s: background thread only.</summary>
    class function SshProbeHostKey(const AConfig: TRdcTailnetConfig): string; static;
    /// <summary>The bridge reads .ppk keys and finds Pageant (version 5 or newer, issue #54).</summary>
    class function HasPageant: Boolean; static;
    /// <summary>Pageant's OpenSSH pipe of this Windows user (served by a process of this user), in the form ssh.exe
    /// takes for IdentityAgent; False with AError when Pageant is not found or the bridge is too old.</summary>
    class function SshPageantPipe(out APipe, AError: string): Boolean; static;
    /// <summary>A new WireGuard private key (base64); raises ETsBridge when the bridge is not available.</summary>
    class function WgGenerateKey: string; static;
    /// <summary>The public key (base64) of a private key; '' for an invalid key.</summary>
    class function WgPublicKey(const APrivateKey: string): string; static;
  end;

  ETsBridge = class(Exception);

  /// <summary>Eén node in een tailnet. Thread-safe voor zover de DLL dat is (alle functies zijn thread-safe).</summary>
  TRdcTailnet = class
  private
    FHandle: Integer;
    FKindCaption: string;
    function LastErrorText: string;
  public
    /// <summary>Maakt de node aan (nog niet verbonden). AConfig wordt niet gewist; doe dat zelf.</summary>
    constructor Create(const AConfig: TRdcTailnetConfig);
    destructor Destroy; override;
    /// <summary>Blokkeert tot de node in het tailnet zit, tot de time-out of tot Close. Alleen vanuit een
    /// achtergrondthread. Geeft een returncode (cTsOk bij succes); AError met uitleg.</summary>
    function Up(ATimeoutMs: Integer; out AError: string): Integer;
    function Status: TRdcTailnetStatus;
    /// <summary>Lokale forward naar ATarget (host:poort in het tailnet). Geeft de lokale poort.</summary>
    function AddForward(const ALocalAddress, ATarget: string): Integer;
    procedure RemoveForward(ALocalPort: Integer);
    /// <summary>Also accept connections from child process APid (ssh.exe in a terminal tab) on forward ALocalPort.</summary>
    function AllowPid(ALocalPort: Integer; APid: Cardinal; out AError: string): Boolean;
    /// <summary>Staat ATarget (host:poort) in het tailnet en is het apparaat online? False met uitleg (bijv.
    /// "thuis-pc is offline in het tailnet (laatst gezien ...)").</summary>
    function CheckTarget(const ATarget: string; out AError: string): Boolean;
    /// <summary>What the last successful CheckTarget of ATarget resolved to (Name/Ip; TailnetSuffix is filled by the
    /// manager).</summary>
    function ResolvedTarget(const ATarget: string): TRdcResolvedTarget;
    /// <summary>Sluit de node (breekt een lopende Up af). Mag vanuit elke thread.</summary>
    procedure Close;
    property Handle: Integer read FHandle;
  end;

  /// <summary>Resultaat van Acquire, op de hoofdthread.</summary>
  TRdcTailnetReadyProc = reference to procedure(ASuccess: Boolean; const AError: string);
  /// <summary>Result of SecurityCheck, on the main thread: the facts as JSON (see RdcmX.TailnetAudit).</summary>
  TRdcTailnetSecurityProc = reference to procedure(ASuccess: Boolean; const AFactsJson, AError: string);
  /// <summary>Result of CheckTargetAsync, on the main thread.</summary>
  TRdcTailnetCheckProc = reference to procedure(ASuccess: Boolean; const AError: string; const AResolved: TRdcResolvedTarget);

  TRdcTailnetManager = class
  private type
    TEntryState = (esStarting, esRunning, esFailed);
    TEntry = class
      Net: TRdcTailnet;
      RefCount: Integer;
      State: TEntryState;
      Error: string;
      Orphaned: Boolean; // laatste Release tijdens het starten: StartFinished ruimt op
      Waiters: TList<TRdcTailnetReadyProc>;
      constructor Create;
      destructor Destroy; override;
    end;
    /// <summary>Gedeeld met de achtergrondthreads: na Destroy van de manager doen nagekomen resultaten niets.</summary>
    IAlive = interface
      function GetAlive: Boolean;
      procedure SetAlive(AValue: Boolean);
      property Alive: Boolean read GetAlive write SetAlive;
    end;
    TAlive = class(TInterfacedObject, IAlive)
    private
      FAlive: Integer;
      function GetAlive: Boolean;
      procedure SetAlive(AValue: Boolean);
    end;
  private
    FEntries: TDictionary<string, TEntry>;
    FAlive: IAlive;
    FUpTimeoutMs: Integer;
    procedure StartFinished(AEntry: TEntry; ACode: Integer; const AError: string);
    procedure StartEntry(AEntry: TEntry; const AConfig: TRdcTailnetConfig; const AOnReady: TRdcTailnetReadyProc);
    procedure CloseInBackground(ANet: TRdcTailnet);
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Netwerk AConfig.Id in gebruik nemen (refcount + 1). Draait het nog niet, dan wordt het op de
    /// achtergrond gestart; AOnReady volgt via de message queue. Elke Acquire vraagt precies één Release, ook bij
    /// een fout. AConfig wordt na gebruik gewist.</summary>
    procedure Acquire(var AConfig: TRdcTailnetConfig; const AOnReady: TRdcTailnetReadyProc);
    /// <summary>Gebruik beëindigen; de laatste sluit het netwerk (ook als het nog aan het starten was).</summary>
    procedure Release(const AId: string);
    function IsRunning(const AId: string): Boolean;
    /// <summary>Running, or starting (a new Acquire then joins the start and needs no secret).</summary>
    function IsStartingOrRunning(const AId: string): Boolean;
    /// <summary>CheckTarget in a background thread, for networks where the check is a round trip (SSH: a channel
    /// through the jump host). The network stays in use until AOnDone has run.</summary>
    procedure CheckTargetAsync(const AId, ATarget: string; const AOnDone: TRdcTailnetCheckProc);
    function RefCount(const AId: string): Integer;
    /// <summary>Status voor de voortgang (login-URL). False als het netwerk niet in gebruik is.</summary>
    function TryStatus(const AId: string; out AStatus: TRdcTailnetStatus): Boolean;
    /// <summary>Forward op een draaiend netwerk; raises ETsBridge bij een fout.</summary>
    function AddForward(const AId, ALocalAddress, ATarget: string): Integer;
    procedure RemoveForward(const AId: string; ALocalPort: Integer);
    function AllowPid(const AId: string; ALocalPort: Integer; APid: Cardinal; out AError: string): Boolean;
    /// <summary>Zie TRdcTailnet.CheckTarget; False ook als het netwerk niet draait.</summary>
    function CheckTarget(const AId, ATarget: string; out AError: string): Boolean; overload;
    /// <summary>Also returns what the target resolved to (device, address, tailnet suffix).</summary>
    function CheckTarget(const AId, ATarget: string; out AError: string; out AResolved: TRdcResolvedTarget): Boolean; overload;
    /// <summary>Security check of running Tailscale network AId (issue #47) in a background thread: what the node
    /// sees of the tailnet, plus port probes to the targets in ARequestJson. The network stays in use until the
    /// result is delivered; AOnDone follows through the message queue (not after the manager is destroyed).</summary>
    procedure SecurityCheck(const AId, ARequestJson: string; const AOnDone: TRdcTailnetSecurityProc);
    /// <summary>Alles sluiten (afsluiten van de app); blokkeert kort.</summary>
    procedure CloseAll;
    property UpTimeoutMs: Integer read FUpTimeoutMs write FUpTimeoutMs;
  end;

/// <summary>Standaard node-hostname: rdpclient-&lt;computernaam&gt; (kleine letters).</summary>
function RdcDefaultTailnetHostName: string;

/// <summary>Werkmap van een netwerk: %LOCALAPPDATA%\RDCManagerX\tailscale\&lt;id&gt;.</summary>
function RdcTailnetDir(const ATailnetId: string): string;

/// <summary>Effectief lokaal adres voor forwards van dit netwerk (standaard 127.0.0.2).</summary>
function RdcTailnetLocalAddress(ADef: TRdcTailnetDef): string;

/// <summary>Configuratie voor TsNetCreate uit de definitie en de kluis. AAuthKey: net ingevoerde key (leeg = uit de
/// kluis, of geen: interactieve login). Niet-ephemeral: de state-sleutel komt uit de kluis en wordt de eerste keer
/// aangemaakt; zonder kluis False met uitleg in AError. AConfig bevat geheimen: na gebruik Wipe.</summary>
function RdcBuildTailnetConfig(ADef: TRdcTailnetDef; const ASecrets: IRdcSecretAccess; const AAuthKey: string; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;

/// <summary>Doel host:poort; IPv6-adressen tussen haken.</summary>
function RdcTailnetTarget(const AHost: string; APort: Integer): string;

/// <summary>Geldige naam in het tailnet: 1-63 tekens a-z, 0-9 en '-', niet beginnend of eindigend met '-'.</summary>
function RdcIsValidNodeHostName(const AName: string): Boolean;
/// <summary>Control URL: leeg (Tailscale), https://host..., of http:// alleen naar localhost/127.x (anders kan de
/// auth key onderweg worden onderschept).</summary>
function RdcIsValidControlUrl(const AUrl: string): Boolean;

implementation

uses
  System.IOUtils,
  System.JSON,
  System.NetEncoding,
  System.StrUtils,
  mvr.Core.Lang,
  mvr.Core.Url,
  mvr.Win.PinnedDll,
  RdcmX.Crypto,
  RdcmX.Log;

// cTsBridgeSha256: controlesom van de tsbridge.dll die bij deze build hoort (Tools\build-tsbridge.cmd schrijft dit).
{$I 'RdcmX.TsBridgeHash.inc'}

function RdcIsValidNodeHostName(const AName: string): Boolean;
var
  lChar: Char;
begin
  Result := (Length(AName) >= 1) and (Length(AName) <= 63) and (AName[1] <> '-') and (AName[Length(AName)] <> '-');
  if Result then
    for lChar in AName do
      if not CharInSet(lChar, ['a'..'z', '0'..'9', '-']) then
        Exit(False);
end;

function RdcIsValidControlUrl(const AUrl: string): Boolean;
var
  lHost: string;
  lUrl: string;
begin
  lUrl := Trim(AUrl);
  if lUrl = '' then
    Exit(True);
  if TUrl.HasUnsafeChars(lUrl) or (Pos('@', lUrl) > 0) then
    Exit(False);
  if lUrl.StartsWith('https://', True) then
    Exit(TUrl.Host(lUrl) <> '');
  if lUrl.StartsWith('http://', True) then
  begin
    lHost := TUrl.Host(lUrl);
    Exit((lHost = 'localhost') or TUrl.IsLoopbackIPv4(lHost));
  end;
  Result := False;
end;

function RdcTailnetDir(const ATailnetId: string): string;
var
  lId: string;
  lIndex: Integer;
begin
  // Alleen veilige tekens in de mapnaam (id is normaal een GUID).
  lId := LowerCase(ATailnetId);
  for lIndex := 1 to Length(lId) do
    if not CharInSet(lId[lIndex], ['a'..'z', '0'..'9', '-']) then
      lId[lIndex] := '_';
  Result := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'tailscale'), lId);
end;

function RdcTailnetLocalAddress(ADef: TRdcTailnetDef): string;
begin
  // Het bestand kan gemanipuleerd zijn: alleen een loopback-adres, anders zou de tunnel voor het hele netwerk
  // openstaan. (De bridge controleert dit ook.)
  Result := Trim(ADef.LocalAddress);
  if (Result <> '') and not TUrl.IsLoopbackIPv4(Result) then
  begin
    TRdcLog.Write(Format('Tailscale-netwerk "%s": lokaal adres "%s" is geen loopback-adres; %s gebruikt', [ADef.Name, Result, cTsDefaultLocalAddress]));
    Result := '';
  end;
  if Result = '' then
    Result := cTsDefaultLocalAddress;
end;

function RdcBuildTailnetConfig(ADef: TRdcTailnetDef; const ASecrets: IRdcSecretAccess; const AAuthKey: string; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;
var
  lKey: TBytes;
  lReason: string;
  lStateKey: string;
  lTarget: string;
begin
  AConfig := Default(TRdcTailnetConfig);
  AError := '';
  AConfig.Id := ADef.Id;
  // Waarden uit het bestand niet blind vertrouwen (het kan gemanipuleerd zijn).
  AConfig.HostName := Trim(ADef.NodeHostName);
  if not RdcIsValidNodeHostName(AConfig.HostName) then
    AConfig.HostName := RdcDefaultTailnetHostName;
  AConfig.Ephemeral := ADef.Ephemeral;
  AConfig.ControlUrl := Trim(ADef.ControlUrl);
  if not RdcIsValidControlUrl(AConfig.ControlUrl) then
  begin
    AError := Format(_('De control URL "%s" is niet toegestaan: gebruik https:// (http:// alleen naar localhost).'), [AConfig.ControlUrl]);
    Exit(False);
  end;
  AConfig.Dir := RdcTailnetDir(ADef.Id);
  if TRdcLog.Enabled then
    AConfig.LogFile := TPath.Combine(ExtractFilePath(TRdcLog.FileName), Format('tsbridge-%s.log', [ExtractFileName(AConfig.Dir)]));
  lReason := Format(_('Tailscale-netwerk "%s" gebruikt geheimen uit de wachtwoordkluis.'), [ADef.Name]);

  if AAuthKey <> '' then
    AConfig.AuthKey := AAuthKey
  else if ASecrets.HasSecret(TRdcPasswordVault.TailnetAuthKeyTarget(ADef.Id, ADef.ControlUrl)) then
  begin
    if not ASecrets.LoadSecret(TRdcPasswordVault.TailnetAuthKeyTarget(ADef.Id, ADef.ControlUrl), lReason, AConfig.AuthKey) then
    begin
      AError := _('De auth key in de wachtwoordkluis kon niet worden gelezen: het hoofdwachtwoord is niet ingevoerd, of "Wachtwoorden onthouden" staat uit (Bestand > Opties).');
      Exit(False);
    end;
  end;

  if not ADef.Ephemeral then
  begin
    // De node-sleutels worden op schijf versleuteld met een sleutel die alleen in de kluis staat.
    lTarget := TRdcPasswordVault.TailnetStateKeyTarget(ADef.Id, ADef.ControlUrl);
    if ASecrets.HasSecret(lTarget) then
    begin
      if not ASecrets.LoadSecret(lTarget, lReason, lStateKey) then
      begin
        AConfig.Wipe;
        AError := _('De sleutel van dit netwerk staat in de wachtwoordkluis, maar kon niet worden gelezen: het hoofdwachtwoord is niet ingevoerd, of "Wachtwoorden onthouden" staat uit (Bestand > Opties).');
        Exit(False);
      end;
    end
    else
    begin
      if not ASecrets.CanStoreSecrets then
      begin
        AConfig.Wipe;
        AError := _('Een niet-ephemeral netwerk bewaart zijn sleutels versleuteld met een sleutel uit de wachtwoordkluis. Zet "Wachtwoorden onthouden" aan in Opties, of maak het netwerk ephemeral.');
        Exit(False);
      end;
      // Nieuwe sleutel: een oude state (sleutel uit een geleegde kluis) is onleesbaar geworden; weg ermee, anders
      // weigert de bridge te starten. De node logt daarna opnieuw in.
      try
        if TDirectory.Exists(TPath.Combine(AConfig.Dir, 'state')) then
          TDirectory.Delete(TPath.Combine(AConfig.Dir, 'state'), True);
      except
        on E: Exception do
        begin
          AConfig.Wipe;
          AError := Format(_('De oude (onleesbare) state van dit netwerk kon niet worden verwijderd: %s'), [E.Message]);
          Exit(False);
        end;
      end;
      lKey := TRdcCrypto.RandomBytes(32);
      lStateKey := TNetEncoding.Base64String.EncodeBytesToString(lKey);
      WipeBytes(lKey);
      if not ASecrets.SaveSecret(lTarget, 'Tailscale ' + ADef.Name, lStateKey, lReason) then
      begin
        WipeString(lStateKey);
        AConfig.Wipe;
        AError := _('De sleutel van dit netwerk kon niet in de wachtwoordkluis worden opgeslagen.');
        Exit(False);
      end;
    end;
    AConfig.StateKey := lStateKey;
    WipeString(lStateKey);
  end;
  Result := True;
end;

type
  TTsBridgeVersion = function(ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsNetCreate = function(AConfigJson: PAnsiChar): Integer; cdecl;
  TTsNetUp = function(AHandle, ATimeoutMs: Integer): Integer; cdecl;
  TTsNetGetStatus = function(AHandle: Integer; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsNetAddForward = function(AHandle: Integer; ALocalAddr, ATarget: PAnsiChar): Integer; cdecl;
  TTsNetRemoveForward = function(AHandle, ALocalPort: Integer): Integer; cdecl;
  TTsNetCheckTarget = function(AHandle: Integer; ATarget: PAnsiChar): Integer; cdecl;
  TTsNetResolvedTarget = function(AHandle: Integer; ATarget: PAnsiChar; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsNetClose = function(AHandle: Integer): Integer; cdecl;
  TTsLastError = function(AHandle: Integer; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsNetAllowPid = function(AHandle, ALocalPort: Integer; APid: Cardinal): Integer; cdecl;
  TTsWgGenerateKey = function(ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsWgPublicKey = function(APrivate: PAnsiChar; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsNetSecurityCheck = function(AHandle: Integer; ARequest: PAnsiChar): Integer; cdecl;
  TTsNetSecurityResult = function(AHandle: Integer; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsSshProbeHostKey = function(AConfig: PAnsiChar; ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;
  TTsSshPageantPipe = function(ABuf: PAnsiChar; ABufLen: Integer): Integer; cdecl;

var
  GTsBridgeVersion: TTsBridgeVersion;
  GTsNetCreate: TTsNetCreate;
  GTsNetUp: TTsNetUp;
  GTsNetGetStatus: TTsNetGetStatus;
  GTsNetAddForward: TTsNetAddForward;
  GTsNetRemoveForward: TTsNetRemoveForward;
  GTsNetCheckTarget: TTsNetCheckTarget;
  GTsNetResolvedTarget: TTsNetResolvedTarget;
  GTsNetClose: TTsNetClose;
  GTsLastError: TTsLastError;
  GTsNetAllowPid: TTsNetAllowPid;
  GTsWgGenerateKey: TTsWgGenerateKey;
  GTsWgPublicKey: TTsWgPublicKey;
  GTsNetSecurityCheck: TTsNetSecurityCheck;
  GTsNetSecurityResult: TTsNetSecurityResult;
  GTsSshProbeHostKey: TTsSshProbeHostKey;
  GTsSshPageantPipe: TTsSshPageantPipe;

type
  TTsTextFunc = reference to function(ABuf: PAnsiChar; ABufLen: Integer): Integer;

function ReadText(const AFunc: TTsTextFunc): string;
var
  lBuffer: TBytes;
  lNeeded: Integer;
begin
  // De DLL geeft het aantal benodigde bytes; bij afkappen opnieuw met een grotere buffer.
  SetLength(lBuffer, 1024);
  lNeeded := AFunc(PAnsiChar(@lBuffer[0]), Length(lBuffer));
  if lNeeded < 0 then
    Exit('');
  if lNeeded >= Length(lBuffer) then
  begin
    SetLength(lBuffer, lNeeded + 1);
    lNeeded := AFunc(PAnsiChar(@lBuffer[0]), Length(lBuffer));
    if (lNeeded < 0) or (lNeeded >= Length(lBuffer)) then
      Exit('');
  end;
  Result := TEncoding.UTF8.GetString(lBuffer, 0, lNeeded);
end;

function RdcDefaultTailnetHostName: string;
var
  lBuffer: array[0..MAX_COMPUTERNAME_LENGTH] of Char;
  lSize: DWORD;
begin
  lSize := Length(lBuffer);
  if GetComputerName(lBuffer, lSize) then
    Result := 'rdpclient-' + LowerCase(string(lBuffer))
  else
    Result := 'rdpclient';
end;

function RdcTailnetTarget(const AHost: string; APort: Integer): string;
begin
  if (Pos(':', AHost) > 0) and not AHost.StartsWith('[') then
    Result := Format('[%s]:%d', [AHost, APort])
  else
    Result := Format('%s:%d', [AHost, APort]);
end;

{ TRdcTailnetConfig }

function TRdcTailnetConfig.ToJson: string;

  function StringArray(const AValues: TArray<string>): TJSONArray;
  var
    lValue: string;
  begin
    Result := TJSONArray.Create;
    for lValue in AValues do
      if Trim(lValue) <> '' then
        Result.Add(Trim(lValue));
  end;

var
  lObject: TJSONObject;
begin
  lObject := TJSONObject.Create;
  try
    if Kind = cRdcTunnelSsh then
    begin
      lObject.AddPair('kind', Kind);
      lObject.AddPair('host', SshHost);
      lObject.AddPair('port', TJSONNumber.Create(SshPort));
      lObject.AddPair('user', SshUser);
      lObject.AddPair('auth', SshAuth);
      lObject.AddPair('password', SshPassword);
      lObject.AddPair('keyFile', SshKeyFile);
      lObject.AddPair('passphrase', SshPassphrase);
      lObject.AddPair('approvedHostKey', SshApprovedHostKey);
      lObject.AddPair('logFile', LogFile);
      Result := lObject.ToJSON;
      Exit;
    end;
    if Kind = cRdcTunnelWireGuard then
    begin
      lObject.AddPair('kind', Kind);
      lObject.AddPair('privateKey', WgPrivateKey);
      lObject.AddPair('peerPublicKey', WgPeerPublicKey);
      lObject.AddPair('presharedKey', WgPresharedKey);
      lObject.AddPair('endpoint', WgEndpoint);
      lObject.AddPair('addresses', StringArray(WgAddresses));
      lObject.AddPair('allowedIps', StringArray(WgAllowedIPs));
      lObject.AddPair('dns', StringArray(WgDns));
      lObject.AddPair('keepAlive', TJSONNumber.Create(WgKeepAlive));
      lObject.AddPair('mtu', TJSONNumber.Create(WgMtu));
      lObject.AddPair('logFile', LogFile);
      Result := lObject.ToJSON;
      Exit;
    end;
    lObject.AddPair('hostname', HostName);
    lObject.AddPair('authKey', AuthKey);
    lObject.AddPair('ephemeral', TJSONBool.Create(Ephemeral));
    lObject.AddPair('controlUrl', ControlUrl);
    lObject.AddPair('dir', Dir);
    lObject.AddPair('stateKey', StateKey);
    lObject.AddPair('logFile', LogFile);
    lObject.AddPair('matchHostName', TJSONBool.Create(MatchHostName));
    lObject.AddPair('allowShared', TJSONBool.Create(AllowShared));
    Result := lObject.ToJSON;
  finally
    lObject.Free;
  end;
end;

procedure TRdcTailnetConfig.Wipe;
begin
  WipeString(AuthKey);
  WipeString(StateKey);
  WipeString(WgPrivateKey);
  WipeString(WgPresharedKey);
  WipeString(SshPassword);
  WipeString(SshPassphrase);
end;

function TRdcTailnetConfig.KindCaption: string;
begin
  if Kind = cRdcTunnelWireGuard then
    Result := 'WireGuard'
  else if Kind = cRdcTunnelSsh then
    Result := 'SSH'
  else
    Result := 'Tailscale';
end;

{ TRdcTailnetStatus }

function TRdcTailnetStatus.IsRunning: Boolean;
begin
  Result := SameText(State, 'Running');
end;

class function TRdcTailnetStatus.FromJson(const AJson: string): TRdcTailnetStatus;
var
  lArray: TJSONArray;
  lIndex: Integer;
  lValue: TJSONValue;
begin
  Result := Default(TRdcTailnetStatus);
  lValue := TJSONObject.ParseJSONValue(AJson);
  try
    if not (lValue is TJSONObject) then
      Exit;
    Result.State := lValue.GetValue<string>('state', '');
    Result.DnsName := lValue.GetValue<string>('dnsName', '');
    Result.AuthUrl := lValue.GetValue<string>('authUrl', '');
    Result.LastError := lValue.GetValue<string>('lastError', '');
    if TJSONObject(lValue).TryGetValue<TJSONArray>('ips', lArray) then
      for lIndex := 0 to lArray.Count - 1 do
        Result.IPs := Result.IPs + [lArray.Items[lIndex].Value];
  finally
    lValue.Free;
  end;
end;

{ TRdcTsBridge }

class constructor TRdcTsBridge.Create;
begin
  FLock := TObject.Create;
end;

class destructor TRdcTsBridge.Destroy;
begin
  // De DLL zelf blijft geladen (geen FreeLibrary).
  FreeAndNil(FLock);
end;

const
  cTsBridgeResource = 'TSBRIDGE';

class procedure TRdcTsBridge.EnsureLoaded;
var
  lError: string;
  lModule: HMODULE;
  lPath: string;
  lSpec: TPinnedDllSpec;

  function Bind(const AName: string): Pointer;
  begin
    Result := GetProcAddress(lModule, PChar(AName));
    if Result = nil then
      raise ETsBridge.CreateFmt(_('%s mist de functie %s (verkeerde versie?).'), [cTsBridgeDll, AName]);
  end;

begin
  TMonitor.Enter(FLock);
  try
    if FLoaded then
      Exit;
    FLoaded := True;
    // mvr.Win.PinnedDll: the copy next to the exe when it belongs to this build (setup.exe/MSI, Program Files),
    // otherwise the embedded gzip resource extracted to %LOCALAPPDATA%\RDCManagerX\bin\tsbridge-<hash16>.dll. The
    // SHA-256 (cTsBridgeSha256, written by Tools\build-tsbridge.cmd) is checked while the file is held open, and its
    // imports (kernel32, the UCRT API sets) come from System32 only.
    lSpec := Default(TPinnedDllSpec);
    lSpec.Resource := cTsBridgeResource;
    lSpec.BaseName := 'tsbridge';
    lSpec.Sha256 := cTsBridgeSha256;
    lSpec.AppName := 'RDCManagerX';
    lSpec.Compression := TPinnedDllCompression.Gzip;
    lModule := TPinnedDll.Load(lSpec, lPath, lError);
    if lModule = 0 then
    begin
      FLoadError := Format(_('%s kon niet worden geladen; verbinden via Tailscale en WireGuard is niet beschikbaar: %s'), [cTsBridgeDll, lError]);
      TRdcLog.Write('tsbridge.dll niet geladen: ' + lError);
      Exit;
    end;
    try
      @GTsBridgeVersion := Bind('TsBridgeVersion');
      @GTsNetCreate := Bind('TsNetCreate');
      @GTsNetUp := Bind('TsNetUp');
      @GTsNetGetStatus := Bind('TsNetGetStatus');
      @GTsNetAddForward := Bind('TsNetAddForward');
      @GTsNetRemoveForward := Bind('TsNetRemoveForward');
      @GTsNetCheckTarget := Bind('TsNetCheckTarget');
      @GTsNetResolvedTarget := Bind('TsNetResolvedTarget');
      @GTsNetClose := Bind('TsNetClose');
      @GTsLastError := Bind('TsLastError');
      // Bridge version 2 (WireGuard, SSH through a route): optional, so an older DLL keeps serving Tailscale for RDP.
      @GTsNetAllowPid := GetProcAddress(lModule, 'TsNetAllowPid');
      @GTsWgGenerateKey := GetProcAddress(lModule, 'TsWgGenerateKey');
      @GTsWgPublicKey := GetProcAddress(lModule, 'TsWgPublicKey');
      // Bridge version 3 (security check): optional as well.
      @GTsNetSecurityCheck := GetProcAddress(lModule, 'TsNetSecurityCheck');
      @GTsNetSecurityResult := GetProcAddress(lModule, 'TsNetSecurityResult');
      // Bridge version 4 (SSH jump host): optional as well.
      @GTsSshProbeHostKey := GetProcAddress(lModule, 'TsSshProbeHostKey');
      // Bridge version 5 (.ppk, Pageant): optional as well.
      @GTsSshPageantPipe := GetProcAddress(lModule, 'TsSshPageantPipe');
      FAvailable := True;
      TRdcLog.Write('tsbridge.dll geladen: ' + lPath + ', versie ' + Version);
    except
      on E: ETsBridge do
        FLoadError := E.Message;
    end;
    // Nooit FreeLibrary: de Go-runtime kan niet veilig ontladen worden.
  finally
    TMonitor.Exit(FLock);
  end;
end;

class function TRdcTsBridge.Available: Boolean;
begin
  EnsureLoaded;
  Result := FAvailable;
end;

class function TRdcTsBridge.LoadError: string;
begin
  EnsureLoaded;
  Result := FLoadError;
end;

class function TRdcTsBridge.Version: string;
begin
  if not FAvailable then
    Exit('');
  Result := ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsBridgeVersion(ABuf, ABufLen);
    end);
end;

class function TRdcTsBridge.HasSecurityCheck: Boolean;
begin
  Result := Available and Assigned(GTsNetSecurityCheck) and Assigned(GTsNetSecurityResult);
end;

class function TRdcTsBridge.HasSshJump: Boolean;
begin
  Result := Available and Assigned(GTsSshProbeHostKey) and Assigned(GTsNetAllowPid);
end;

class function TRdcTsBridge.SshProbeHostKey(const AConfig: TRdcTailnetConfig): string;
var
  lObject: TJSONObject;
  lUtf8: UTF8String;
begin
  if not HasSshJump then
    raise ETsBridge.CreateFmt(_('Deze %s is te oud voor SSH-jumphosts; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
  // Only host, port and user are used: no secrets in this JSON.
  lObject := TJSONObject.Create;
  try
    lObject.AddPair('kind', cRdcTunnelSsh);
    lObject.AddPair('host', AConfig.SshHost);
    lObject.AddPair('port', TJSONNumber.Create(AConfig.SshPort));
    lObject.AddPair('user', AConfig.SshUser);
    lUtf8 := UTF8String(lObject.ToJSON);
  finally
    lObject.Free;
  end;
  Result := ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsSshProbeHostKey(PAnsiChar(lUtf8), ABuf, ABufLen);
    end);
end;

class function TRdcTsBridge.HasPageant: Boolean;
begin
  Result := HasSshJump and Assigned(GTsSshPageantPipe);
end;

class function TRdcTsBridge.SshPageantPipe(out APipe, AError: string): Boolean;
var
  lJson: TJSONValue;
begin
  APipe := '';
  AError := '';
  if not HasPageant then
  begin
    if not Available then
      AError := LoadError
    else
      AError := Format(_('deze %s is te oud voor Pageant; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
    Exit(False);
  end;
  lJson := TJSONObject.ParseJSONValue(ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsSshPageantPipe(ABuf, ABufLen);
    end));
  try
    if not (lJson is TJSONObject) then
      AError := _('onverwacht antwoord van de bridge')
    else
    begin
      APipe := TJSONObject(lJson).GetValue<string>('pipe', '');
      AError := TJSONObject(lJson).GetValue<string>('error', '');
    end;
  finally
    lJson.Free;
  end;
  Result := (APipe <> '') and (AError = '');
end;

class function TRdcTsBridge.HasWireGuard: Boolean;
begin
  Result := Available and Assigned(GTsWgGenerateKey) and Assigned(GTsWgPublicKey) and Assigned(GTsNetAllowPid);
end;

class function TRdcTsBridge.WgGenerateKey: string;
begin
  if not Available then
    raise ETsBridge.Create(LoadError);
  if not HasWireGuard then
    raise ETsBridge.CreateFmt(_('Deze %s is te oud voor WireGuard; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
  Result := ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsWgGenerateKey(ABuf, ABufLen);
    end);
  if Result = '' then
    raise ETsBridge.Create(_('Er kon geen WireGuard-sleutel worden gemaakt.'));
end;

class function TRdcTsBridge.WgPublicKey(const APrivateKey: string): string;
var
  lPrivate: UTF8String;
begin
  if not HasWireGuard or (Trim(APrivateKey) = '') then
    Exit('');
  lPrivate := UTF8String(Trim(APrivateKey));
  try
    Result := ReadText(
      function(ABuf: PAnsiChar; ABufLen: Integer): Integer
      begin
        Result := GTsWgPublicKey(PAnsiChar(lPrivate), ABuf, ABufLen);
      end);
  finally
    if Length(lPrivate) > 0 then
      FillChar(lPrivate[1], Length(lPrivate), 0);
  end;
end;

class function TRdcTsBridge.CodeText(ACode: Integer): string;
begin
  case ACode of
    cTsOk: Result := _('gelukt');
    cTsInvalidHandle: Result := _('onbekend netwerk');
    cTsInvalidArgs: Result := _('ongeldige instellingen');
    cTsTimeout: Result := _('time-out');
    cTsClosed: Result := _('geannuleerd of gesloten');
    cTsNotFound: Result := _('niet gevonden');
    cTsOffline: Result := _('apparaat is offline');
  else
    Result := Format(_('fout %d'), [ACode]);
  end;
end;

{ TRdcTailnet }

constructor TRdcTailnet.Create(const AConfig: TRdcTailnetConfig);
var
  lJson: string;
  lUtf8: TBytes;
  lError: string;
begin
  inherited Create;
  FKindCaption := AConfig.KindCaption;
  if not TRdcTsBridge.Available then
    raise ETsBridge.Create(TRdcTsBridge.LoadError);
  lJson := AConfig.ToJson;
  lUtf8 := TEncoding.UTF8.GetBytes(lJson + #0);
  try
    FHandle := GTsNetCreate(PAnsiChar(@lUtf8[0]));
  finally
    // De JSON bevat de auth key en state-sleutel: overschrijven.
    WipeString(lJson);
    FillChar(lUtf8[0], Length(lUtf8), 0);
  end;
  if FHandle <= 0 then
  begin
    lError := ReadText(
      function(ABuf: PAnsiChar; ABufLen: Integer): Integer
      begin
        Result := GTsLastError(0, ABuf, ABufLen);
      end);
    FHandle := 0;
    raise ETsBridge.CreateFmt(_('%s-netwerk kon niet worden aangemaakt: %s'), [FKindCaption, lError]);
  end;
end;

destructor TRdcTailnet.Destroy;
begin
  Close;
  inherited;
end;

function TRdcTailnet.LastErrorText: string;
var
  lHandle: Integer;
begin
  lHandle := FHandle;
  if lHandle <= 0 then
    Exit('');
  Result := ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsLastError(lHandle, ABuf, ABufLen);
    end);
end;

function TRdcTailnet.Up(ATimeoutMs: Integer; out AError: string): Integer;
begin
  AError := '';
  if FHandle <= 0 then
    Exit(cTsInvalidHandle);
  Result := GTsNetUp(FHandle, ATimeoutMs);
  if Result <> cTsOk then
  begin
    AError := LastErrorText;
    if AError = '' then
      AError := TRdcTsBridge.CodeText(Result);
  end;
end;

function TRdcTailnet.Status: TRdcTailnetStatus;
var
  lHandle: Integer;
begin
  lHandle := FHandle;
  if lHandle <= 0 then
  begin
    Result := Default(TRdcTailnetStatus);
    Result.State := 'Closed';
    Exit;
  end;
  Result := TRdcTailnetStatus.FromJson(ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsNetGetStatus(lHandle, ABuf, ABufLen);
    end));
end;

function TRdcTailnet.AddForward(const ALocalAddress, ATarget: string): Integer;
var
  lLocal: UTF8String;
  lTarget: UTF8String;
begin
  if FHandle <= 0 then
    raise ETsBridge.CreateFmt(_('%s-netwerk is gesloten.'), [FKindCaption]);
  lLocal := UTF8String(ALocalAddress);
  lTarget := UTF8String(ATarget);
  Result := GTsNetAddForward(FHandle, PAnsiChar(lLocal), PAnsiChar(lTarget));
  if Result <= 0 then
    raise ETsBridge.CreateFmt(_('Doorsturen naar %s via %s is mislukt: %s'), [ATarget, FKindCaption, IfThen(LastErrorText <> '', LastErrorText, TRdcTsBridge.CodeText(Result))]);
end;

procedure TRdcTailnet.RemoveForward(ALocalPort: Integer);
begin
  if FHandle > 0 then
    GTsNetRemoveForward(FHandle, ALocalPort);
end;

function TRdcTailnet.AllowPid(ALocalPort: Integer; APid: Cardinal; out AError: string): Boolean;
var
  lCode: Integer;
begin
  AError := '';
  if FHandle <= 0 then
  begin
    AError := Format(_('%s-netwerk is gesloten.'), [FKindCaption]);
    Exit(False);
  end;
  if not Assigned(GTsNetAllowPid) then
  begin
    AError := Format(_('Deze %s is te oud voor SSH via een route; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
    Exit(False);
  end;
  lCode := GTsNetAllowPid(FHandle, ALocalPort, APid);
  Result := lCode = cTsOk;
  if not Result then
  begin
    AError := LastErrorText;
    if AError = '' then
      AError := TRdcTsBridge.CodeText(lCode);
  end;
end;

function TRdcTailnet.CheckTarget(const ATarget: string; out AError: string): Boolean;
var
  lCode: Integer;
  lTarget: UTF8String;
begin
  AError := '';
  if FHandle <= 0 then
  begin
    AError := Format(_('%s-netwerk is gesloten.'), [FKindCaption]);
    Exit(False);
  end;
  lTarget := UTF8String(ATarget);
  lCode := GTsNetCheckTarget(FHandle, PAnsiChar(lTarget));
  Result := lCode = cTsOk;
  if not Result then
  begin
    AError := LastErrorText;
    if AError = '' then
      AError := TRdcTsBridge.CodeText(lCode);
  end;
end;

function TRdcResolvedTarget.Text: string;
begin
  if (Name <> '') and (Ip <> '') then
    Result := Format('%s (%s)', [Name, Ip])
  else
    Result := Ip;
end;

function TRdcTailnet.ResolvedTarget(const ATarget: string): TRdcResolvedTarget;
var
  lHandle: Integer;
  lJson: TJSONValue;
  lTarget: UTF8String;
begin
  Result := Default(TRdcResolvedTarget);
  lHandle := FHandle;
  if lHandle <= 0 then
    Exit;
  lTarget := UTF8String(ATarget);
  lJson := TJSONObject.ParseJSONValue(ReadText(
    function(ABuf: PAnsiChar; ABufLen: Integer): Integer
    begin
      Result := GTsNetResolvedTarget(lHandle, PAnsiChar(lTarget), ABuf, ABufLen);
    end));
  try
    if lJson is TJSONObject then
    begin
      Result.Name := TJSONObject(lJson).GetValue<string>('name', '');
      Result.Ip := TJSONObject(lJson).GetValue<string>('ip', '');
    end;
  finally
    lJson.Free;
  end;
end;

procedure TRdcTailnet.Close;
var
  lHandle: Integer;
begin
  lHandle := AtomicExchange(FHandle, 0);
  if lHandle > 0 then
    GTsNetClose(lHandle);
end;

{ TRdcTailnetManager.TEntry }

constructor TRdcTailnetManager.TEntry.Create;
begin
  inherited Create;
  Waiters := TList<TRdcTailnetReadyProc>.Create;
end;

destructor TRdcTailnetManager.TEntry.Destroy;
begin
  Waiters.Free;
  inherited;
end;

{ TRdcTailnetManager.TAlive }

function TRdcTailnetManager.TAlive.GetAlive: Boolean;
begin
  Result := AtomicCmpExchange(FAlive, 0, 0) <> 0;
end;

procedure TRdcTailnetManager.TAlive.SetAlive(AValue: Boolean);
begin
  AtomicExchange(FAlive, Ord(AValue));
end;

{ TRdcTailnetManager }

constructor TRdcTailnetManager.Create;
begin
  inherited Create;
  FEntries := TDictionary<string, TEntry>.Create;
  FAlive := TAlive.Create;
  FAlive.Alive := True;
  FUpTimeoutMs := cTsDefaultUpTimeoutMs;
end;

destructor TRdcTailnetManager.Destroy;
begin
  CloseAll;
  FAlive.Alive := False;
  FEntries.Free;
  inherited;
end;

procedure TRdcTailnetManager.Acquire(var AConfig: TRdcTailnetConfig; const AOnReady: TRdcTailnetReadyProc);
var
  lEntry: TEntry;
begin
  try
    if FEntries.TryGetValue(AConfig.Id, lEntry) then
    begin
      Inc(lEntry.RefCount);
      case lEntry.State of
        esStarting:
          lEntry.Waiters.Add(AOnReady);
        esRunning:
          TThread.ForceQueue(nil,
            procedure
            begin
              AOnReady(True, '');
            end);
        esFailed:
          begin
            // A new attempt (for example with a newly typed password): start again instead of replaying the old
            // error. Other holders keep their reference to this entry.
            if lEntry.Net <> nil then
              CloseInBackground(lEntry.Net);
            lEntry.Net := nil;
            lEntry.Error := '';
            StartEntry(lEntry, AConfig, AOnReady);
          end;
      end;
      Exit;
    end;

    lEntry := TEntry.Create;
    lEntry.RefCount := 1;
    FEntries.Add(AConfig.Id, lEntry);
    StartEntry(lEntry, AConfig, AOnReady);
  finally
    AConfig.Wipe;
  end;
end;

procedure TRdcTailnetManager.StartEntry(AEntry: TEntry; const AConfig: TRdcTailnetConfig; const AOnReady: TRdcTailnetReadyProc);
var
  lAlive: IAlive;
  lEntry: TEntry;
  lError: string;
  lNet: TRdcTailnet;
  lTimeout: Integer;
begin
  lEntry := AEntry;
  lAlive := FAlive;
  try
    lNet := TRdcTailnet.Create(AConfig);
  except
    on E: Exception do
    begin
      lEntry.State := esFailed;
      lEntry.Error := E.Message;
      lError := E.Message;
      TThread.ForceQueue(nil,
        procedure
        begin
          AOnReady(False, lError);
        end);
      Exit;
    end;
  end;
  lEntry.Net := lNet;
  lEntry.State := esStarting;
  lEntry.Waiters.Add(AOnReady);
  TRdcLog.Write(Format('%s-netwerk %s starten', [AConfig.KindCaption, AConfig.Id]));
  lTimeout := FUpTimeoutMs;
  // WireGuard has no browser login: a handshake comes within seconds or not at all.
  if SameText(AConfig.Kind, cRdcTunnelWireGuard) then
    lTimeout := cWgUpTimeoutMs
  else if SameText(AConfig.Kind, cRdcTunnelSsh) then
    lTimeout := cSshUpTimeoutMs;
  // Up blokkeert (tot de time-out, of tot Close bij annuleren): op de achtergrond.
  TThread.CreateAnonymousThread(
    procedure
    var
      lCode: Integer;
      lUpError: string;
    begin
      lCode := lNet.Up(lTimeout, lUpError);
      TThread.Queue(nil,
        procedure
        begin
          if lAlive.Alive then
            StartFinished(lEntry, lCode, lUpError);
        end);
    end).Start;
end;

procedure TRdcTailnetManager.StartFinished(AEntry: TEntry; ACode: Integer; const AError: string);
var
  lId: string;
  lPair: TPair<string, TEntry>;
  lWaiter: TRdcTailnetReadyProc;
  lWaiters: TArray<TRdcTailnetReadyProc>;
begin
  // Laatste Release kwam tijdens het starten: de Up-thread is nu klaar, dus nu pas vrijgeven.
  if AEntry.Orphaned then
  begin
    if AEntry.Net <> nil then
      CloseInBackground(AEntry.Net);
    AEntry.Free;
    Exit;
  end;
  lId := '';
  for lPair in FEntries do
    if lPair.Value = AEntry then
      lId := lPair.Key;
  if ACode = cTsOk then
    AEntry.State := esRunning
  else
  begin
    AEntry.State := esFailed;
    AEntry.Error := AError;
  end;
  TRdcLog.Write(Format('Tailscale-netwerk %s: %s', [lId, IfThen(ACode = cTsOk, 'verbonden', 'starten mislukt: ' + AError)]));
  lWaiters := AEntry.Waiters.ToArray;
  AEntry.Waiters.Clear;
  for lWaiter in lWaiters do
    lWaiter(ACode = cTsOk, AError);
end;

procedure TRdcTailnetManager.CloseInBackground(ANet: TRdcTailnet);
begin
  // Close kan even duren (afmelden bij de control server bij ephemeral): niet op de hoofdthread.
  TThread.CreateAnonymousThread(
    procedure
    begin
      ANet.Free;
    end).Start;
end;

procedure TRdcTailnetManager.SecurityCheck(const AId, ARequestJson: string; const AOnDone: TRdcTailnetSecurityProc);
var
  lAlive: IAlive;
  lEntry: TEntry;
  lHandle: Integer;
  lRequest: UTF8String;
begin
  if not TRdcTsBridge.HasSecurityCheck then
  begin
    AOnDone(False, '', _('Deze versie van tsbridge.dll kan de beveiliging niet controleren.'));
    Exit;
  end;
  if not FEntries.TryGetValue(AId, lEntry) or (lEntry.State <> esRunning) or (lEntry.Net = nil) then
  begin
    AOnDone(False, '', _('Het netwerk draait niet.'));
    Exit;
  end;
  // Keep the network in use until the result is delivered. The thread only uses the handle: the DLL refuses a closed
  // handle, so a node closed at app exit cannot be touched after it is freed.
  Inc(lEntry.RefCount);
  lHandle := lEntry.Net.Handle;
  lRequest := UTF8String(ARequestJson);
  lAlive := FAlive;
  TThread.CreateAnonymousThread(
    procedure
    var
      lCode: Integer;
      lError: string;
      lFacts: string;
    begin
      lFacts := '';
      lError := '';
      lCode := GTsNetSecurityCheck(lHandle, PAnsiChar(lRequest));
      if lCode = cTsOk then
        lFacts := ReadText(
          function(ABuf: PAnsiChar; ABufLen: Integer): Integer
          begin
            Result := GTsNetSecurityResult(lHandle, ABuf, ABufLen);
          end)
      else
      begin
        lError := ReadText(
          function(ABuf: PAnsiChar; ABufLen: Integer): Integer
          begin
            Result := GTsLastError(lHandle, ABuf, ABufLen);
          end);
        if lError = '' then
          lError := TRdcTsBridge.CodeText(lCode);
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not lAlive.Alive then
            Exit;
          Release(AId);
          AOnDone((lCode = cTsOk) and (lFacts <> ''), lFacts, lError);
        end);
    end).Start;
end;

procedure TRdcTailnetManager.Release(const AId: string);
var
  lEntry: TEntry;
  lNet: TRdcTailnet;
begin
  if not FEntries.TryGetValue(AId, lEntry) then
    Exit;
  Dec(lEntry.RefCount);
  if lEntry.RefCount > 0 then
    Exit;
  TRdcLog.Write(Format('Tailscale-netwerk %s sluiten', [AId]));
  FEntries.Remove(AId);
  if lEntry.State = esStarting then
  begin
    // De Up-thread gebruikt Net nog: alleen de handle sluiten (breekt Up af); StartFinished ruimt op.
    lEntry.Orphaned := True;
    lEntry.Net.Close;
    Exit;
  end;
  lNet := lEntry.Net;
  lEntry.Net := nil;
  lEntry.Free;
  if lNet <> nil then
    CloseInBackground(lNet);
end;

function TRdcTailnetManager.IsRunning(const AId: string): Boolean;
var
  lEntry: TEntry;
begin
  Result := FEntries.TryGetValue(AId, lEntry) and (lEntry.State = esRunning);
end;

function TRdcTailnetManager.IsStartingOrRunning(const AId: string): Boolean;
var
  lEntry: TEntry;
begin
  Result := FEntries.TryGetValue(AId, lEntry) and (lEntry.State in [esStarting, esRunning]);
end;

function TRdcTailnetManager.RefCount(const AId: string): Integer;
var
  lEntry: TEntry;
begin
  if FEntries.TryGetValue(AId, lEntry) then
    Result := lEntry.RefCount
  else
    Result := 0;
end;

function TRdcTailnetManager.TryStatus(const AId: string; out AStatus: TRdcTailnetStatus): Boolean;
var
  lEntry: TEntry;
begin
  Result := FEntries.TryGetValue(AId, lEntry) and (lEntry.Net <> nil);
  if Result then
    AStatus := lEntry.Net.Status
  else
    AStatus := Default(TRdcTailnetStatus);
end;

function TRdcTailnetManager.AddForward(const AId, ALocalAddress, ATarget: string): Integer;
var
  lEntry: TEntry;
begin
  if not FEntries.TryGetValue(AId, lEntry) or (lEntry.State <> esRunning) or (lEntry.Net = nil) then
    raise ETsBridge.Create(_('Tailscale-netwerk is niet verbonden.'));
  Result := lEntry.Net.AddForward(ALocalAddress, ATarget);
end;

function TRdcTailnetManager.AllowPid(const AId: string; ALocalPort: Integer; APid: Cardinal; out AError: string): Boolean;
var
  lEntry: TEntry;
begin
  if not FEntries.TryGetValue(AId, lEntry) or (lEntry.State <> esRunning) or (lEntry.Net = nil) then
  begin
    AError := _('Het netwerk is niet verbonden.');
    Exit(False);
  end;
  Result := lEntry.Net.AllowPid(ALocalPort, APid, AError);
end;

procedure TRdcTailnetManager.RemoveForward(const AId: string; ALocalPort: Integer);
var
  lEntry: TEntry;
begin
  if FEntries.TryGetValue(AId, lEntry) and (lEntry.Net <> nil) then
    lEntry.Net.RemoveForward(ALocalPort);
end;

function NotConnectedText(const AId: string): string;
begin
  if AId.StartsWith('ssh:') then
    Result := _('De SSH-jumphost is niet verbonden.')
  else if AId.StartsWith('wg:') then
    Result := _('De WireGuard-tunnel is niet verbonden.')
  else
    Result := _('Tailscale-netwerk is niet verbonden.');
end;

function TRdcTailnetManager.CheckTarget(const AId, ATarget: string; out AError: string): Boolean;
var
  lEntry: TEntry;
begin
  if not FEntries.TryGetValue(AId, lEntry) or (lEntry.State <> esRunning) or (lEntry.Net = nil) then
  begin
    AError := NotConnectedText(AId);
    Exit(False);
  end;
  Result := lEntry.Net.CheckTarget(ATarget, AError);
end;

function TRdcTailnetManager.CheckTarget(const AId, ATarget: string; out AError: string; out AResolved: TRdcResolvedTarget): Boolean;
var
  lEntry: TEntry;
  lSelf: string;
  lStatus: TRdcTailnetStatus;
begin
  AResolved := Default(TRdcResolvedTarget);
  Result := CheckTarget(AId, ATarget, AError);
  if Result and FEntries.TryGetValue(AId, lEntry) and (lEntry.Net <> nil) then
  begin
    AResolved := lEntry.Net.ResolvedTarget(ATarget);
    // The tailnet's MagicDNS suffix: this node's own name without its first label.
    lStatus := lEntry.Net.Status;
    lSelf := LowerCase(lStatus.DnsName).TrimRight(['.']);
    if Pos('.', lSelf) > 0 then
      AResolved.TailnetSuffix := Copy(lSelf, Pos('.', lSelf) + 1, MaxInt);
  end;
end;

procedure TRdcTailnetManager.CheckTargetAsync(const AId, ATarget: string; const AOnDone: TRdcTailnetCheckProc);
var
  lAlive: IAlive;
  lEntry: TEntry;
  lHandle: Integer;
  lTarget: UTF8String;
begin
  if not FEntries.TryGetValue(AId, lEntry) or (lEntry.State <> esRunning) or (lEntry.Net = nil) then
  begin
    AOnDone(False, NotConnectedText(AId), Default(TRdcResolvedTarget));
    Exit;
  end;
  // Like SecurityCheck: an extra reference until the result is delivered; the thread only uses the handle (the DLL
  // refuses a closed one).
  Inc(lEntry.RefCount);
  lHandle := lEntry.Net.Handle;
  lTarget := UTF8String(ATarget);
  lAlive := FAlive;
  TThread.CreateAnonymousThread(
    procedure
    var
      lCode: Integer;
      lError: string;
    begin
      lError := '';
      lCode := GTsNetCheckTarget(lHandle, PAnsiChar(lTarget));
      if lCode <> cTsOk then
      begin
        lError := ReadText(
          function(ABuf: PAnsiChar; ABufLen: Integer): Integer
          begin
            Result := GTsLastError(lHandle, ABuf, ABufLen);
          end);
        if lError = '' then
          lError := TRdcTsBridge.CodeText(lCode);
      end;
      TThread.Queue(nil,
        procedure
        var
          lCurrent: TEntry;
          lResolved: TRdcResolvedTarget;
        begin
          if not lAlive.Alive then
            Exit;
          lResolved := Default(TRdcResolvedTarget);
          if (lCode = cTsOk) and FEntries.TryGetValue(AId, lCurrent) and (lCurrent.Net <> nil) then
            lResolved := lCurrent.Net.ResolvedTarget(ATarget);
          try
            AOnDone(lCode = cTsOk, lError, lResolved);
          finally
            Release(AId);
          end;
        end);
    end).Start;
end;

procedure TRdcTailnetManager.CloseAll;
var
  lEntry: TEntry;
begin
  // Bij afsluiten: synchroon sluiten (ephemeral nodes melden zich dan netjes af). Een node die nog aan het
  // starten is wordt alleen gesloten (Up breekt af); het object blijft dan achter, want de Up-thread gebruikt het nog.
  for lEntry in FEntries.Values do
    if lEntry.State = esStarting then
    begin
      lEntry.Orphaned := True;
      lEntry.Net.Close;
    end
    else
    begin
      lEntry.Net.Free;
      lEntry.Free;
    end;
  FEntries.Clear;
end;

end.
