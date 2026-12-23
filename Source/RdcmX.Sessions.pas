unit RdcmX.Sessions;

{
  TRdcSessionManager: koppelt servers uit het model aan RDP-sessies.

  - One TRdcSession (RdcmX.SessionBase; now always a TRdpSession) per server, created at the first Connect. Alle hosts staan permanent in dezelfde
    container (het sessiegebied). ShowServers toont per vak de actieve sessie op de opgegeven positie en verbergt
    de rest. Verbergen/tonen/verplaatsen wijzigt geen Parent en recreëert dus geen handles, zodat sessies op de
    achtergrond doorlopen.
  - OnPlaceHost: een nieuwe host krijgt zijn positie (het vak) vóór het verbinden, want de beginresolutie volgt
    de afmeting van de host.
  - Losmaken (eigen venster / volledig scherm): de host verhuist met Winapi.Windows.SetParent naar een ander
    venster; de VCL-Parent blijft pnlSession (een VCL-Parent-wissel zou de handle en dus de sessie vernietigen).
    ShowServers laat losgemaakte hosts met rust; PlaceDetached zet ze op hun plek in het andere venster.
    Terugzetten (Reattach) gebeurt vóór vrijgeven, zodat de host nooit met een ander venster mee verdwijnt.
  - Bij verbinden worden de effectieve instellingen uit het model omgezet naar TRdpConnectionSettings.
    Het wachtwoord wordt via OnCredentialRequest gevraagd en nooit bewaard.
  - Een sessie wordt nooit vrijgegeven vanuit haar eigen events (dat zou de ActiveX-control vrijgeven terwijl
    die nog in een callback zit); vrijgeven na verbreken gaat via een geposte message.

  Waarom een aparte unit (niet in de opdracht-indeling): zo blijft het model vrij van RDP-kennis en het
  hoofdvenster vrij van sessiebeheer.
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.Generics.Collections, System.SysUtils, System.Types,
  Vcl.Controls, Vcl.ExtCtrls,
  RdcmX.AdminShell, RdcmX.Credentials, RdcmX.Laps, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes, RdcmX.SessionBase, RdcmX.Terminal.Commands, RdcmX.Terminal.Session;

type
  TRdcSessionEvent = procedure(ASender: TObject; AServer: TRdcServer) of object;
  /// <summary>AFromVault: the password came from the vault (then AuthenticationLevel is never 0).</summary>
  TRdcCredentialRequest = function(AServer: TRdcServer; const AContext: TRdcCredentialContext; var AUserName, ADomain: string; out APassword: string; out AFromVault: Boolean): Boolean of object;
  TRdcPlaceHostEvent = procedure(AServer: TRdcServer; AHost: TControl) of object;
  /// <summary>A local shell with a start command: may it run? False = do not connect.</summary>
  TRdcApproveStartCommand = function(AServer: TRdcServer): Boolean of object;
  /// <summary>User name for an SSH server that has none anywhere (like PuTTY's "login as:"); False = cancelled.</summary>
  TRdcAskSshUser = function(AServer: TRdcServer; out AUserName: string): Boolean of object;
  /// <summary>Password of the account LAPS reads Active Directory with (issue #55), never stored; False = cancelled.</summary>
  TRdcAskLapsPassword = function(AServer: TRdcServer; const AUserName, ATarget: string; out APassword: string): Boolean of object;
  /// <summary>Route of one session with a local endpoint (UsesLocalEndpoint): lives as long as the session (also
  /// after a disconnect: "Opnieuw verbinden" and auto-reconnect reuse the endpoint); freed when the session is
  /// released (tab closed).</summary>
  TRdcSessionRoute = class
  public
    Endpoint: TRdcRouteEndpoint;
    /// <summary>Credentials are asked once the endpoint is ready (DefersCredentials).</summary>
    AskCredentials: Boolean;
    /// <summary>SSH through the route: the options of the tab (user name as typed at connect), host and port follow
    /// from the endpoint.</summary>
    SshOptions: TRdcSshOptions;
    destructor Destroy; override;
  end;

  TRdcSessionManager = class
  private
    FContainer: TWinControl;
    FSessions: TDictionary<TRdcServer, TRdcSession>;
    FRoutes: TObjectDictionary<TRdcSession, TRdcSessionRoute>;
    FLoginTimer: TTimer;
    FKeepAliveTimer: TTimer;
    FSecrets: IRdcSecretAccess;
    FPendingFree: TList<TRdcSession>;
    FDetached: TList<TRdcServer>;
    FMsgWnd: HWND;
    FOnActivated: TRdcSessionEvent;
    FOnCredentialRequest: TRdcCredentialRequest;
    FOnApproveStartCommand: TRdcApproveStartCommand;
    FOnAskSshUser: TRdcAskSshUser;
    FOnAskLapsPassword: TRdcAskLapsPassword;
    /// <summary>LAPS fetches in progress: server -> sequence number; a result for another number is dropped.</summary>
    FLapsPending: TDictionary<TRdcServer, Integer>;
    FLapsSeq: Integer;
    /// <summary>Cleared in Destroy, so a LAPS result arriving afterwards is dropped.</summary>
    FAlive: IInterface;
    /// <summary>The user name typed for this connect when the settings have none.</summary>
    FSshUserName: string;
    FDeferRouteCredentials: Boolean;
    FOnPlaceHost: TRdcPlaceHostEvent;
    FOnDisplayChanged: TRdcSessionEvent;
    FOnStateChanged: TRdcSessionEvent;
    FOnPendingFreed: TNotifyEvent;
    function BuildSettings(AServer: TRdcServer; out ASettings: TRdpConnectionSettings; out AError: string): Boolean;
    procedure AddSession(AServer: TRdcServer; ASession: TRdcSession);
    function ConnectRdp(AServer: TRdcServer): Boolean;
    /// <summary>LAPS (issue #55): fetch the password in the background, then continue with FinishLapsConnect.</summary>
    procedure StartLapsConnect(AServer: TRdcServer; ASession: TRdpSession; const AOptions: TRdcLapsOptions);
    procedure FinishLapsConnect(AServer: TRdcServer; ASession: TRdpSession; ASuccess: Boolean; var AResult: TRdcLapsResult; const AError: string);
    function ConnectTerminal(AServer: TRdcServer): Boolean;
    function StartAdminShell(AServer: TRdcServer; out AError: string): Boolean;
    /// <summary>Asks what a terminal connect asks first: approval of a start command or administrator shell from the
    /// file, and an SSH user name. False = cancelled.</summary>
    function ApproveTerminalStart(AServer: TRdcServer): Boolean;
    function TerminalLaunchFor(AServer: TRdcServer; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
    procedure ConnectViaEndpoint(AServer: TRdcServer; ASession: TRdcSession; APort: Integer; AProvider: TRdcRouteProvider; AAskCredentials: Boolean; const ASshOptions: TRdcSshOptions);
    procedure EndpointOpened(ASession: TRdcSession; ASuccess: Boolean; const AError: string);
    procedure FinishRoute(ASession: TRdcSession; ARoute: TRdcSessionRoute);
    procedure FinishEndpointConnect(ASession: TRdpSession; ARoute: TRdcSessionRoute);
    procedure FinishTerminalEndpoint(ASession: TRdcTerminalSession; ARoute: TRdcSessionRoute);
    function SshOptionsFor(AServer: TRdcServer): TRdcSshOptions;
    function TerminalRouteOf(AServer: TRdcServer): TRdcRouteProvider;
    procedure KeepAliveTimerFired(ASender: TObject);
    procedure PulseIdleSessions;
    procedure ReleaseEndpoint(ASession: TRdcSession);
    procedure ReleaseUnopenedEndpoint(ASession: TRdcSession);
    procedure LoginTimerFired(ASender: TObject);
    procedure OpenPendingLogins;
    procedure FreePendingSessions;
    procedure HostActivated(ASender: TObject);
    procedure MsgWndProc(var AMessage: TMessage);
    procedure PendingSessionStateChanged(ASender: TObject);
    procedure SessionDisplayChanged(ASender: TObject);
    procedure SessionLog(ASender: TObject; const AMessage: string);
    procedure SessionStateChanged(ASender: TObject);
  public
    constructor Create(AContainer: TWinControl);
    destructor Destroy; override;
    /// <summary>Vraagt (via OnCredentialRequest) het wachtwoord en verbindt. False als de gebruiker annuleert.</summary>
    function Connect(AServer: TRdcServer): Boolean;
    /// <summary>Opens a terminal server (shell, SSH with route Direct, PowerShell remoting) in Windows Terminal
    /// instead of a tab, after the same approvals. False with an empty AError = cancelled.</summary>
    function OpenInWindowsTerminal(AServer: TRdcServer; out AError: string): Boolean;
    /// <summary>The hosts the server's password goes to on its effective route (RDP server, plus a gateway in the
    /// path; empty for a route that resolves its target later, such as Tailscale). From the model only: no vault
    /// access, no prompts.</summary>
    function CredentialContextFor(AServer: TRdcServer): TRdcCredentialContext;
    procedure Disconnect(AServer: TRdcServer);
    procedure DisconnectAll;
    function Find(AServer: TRdcServer): TRdcSession;
    function HasError(AServer: TRdcServer): Boolean;
    procedure NotifyDpiChanged;
    /// <summary>Server wordt verwijderd: verbreken en de sessie (uitgesteld) vrijgeven.</summary>
    procedure Release(AServer: TRdcServer);
    /// <summary>Toont de hosts van AServers op de bijbehorende ARects (client-coördinaten van de container) en
    /// verbergt alle andere. nil-items worden overgeslagen.</summary>
    procedure ShowServers(const AServers: array of TRdcServer; const ARects: array of TRect);
    function ActiveCount: Integer;
    /// <summary>Servers met een sessie die niet verbroken is.</summary>
    function ActiveServers: TArray<TRdcServer>;
    function StateOf(AServer: TRdcServer): TRdcSessionState;
    /// <summary>Servers with a session that is connecting or connected (the "Connected" section of the tree).</summary>
    function ConnectedServers: TArray<TRdcServer>;
    /// <summary>Host van AServer naar een ander venster verplaatsen (op Win32-niveau; VCL-Parent blijft gelijk).</summary>
    procedure Detach(AServer: TRdcServer; AParentWnd: HWND);
    /// <summary>Host terug in het sessiegebied (wordt daarna door ShowServers weer geplaatst).</summary>
    procedure Reattach(AServer: TRdcServer);
    function IsDetached(AServer: TRdcServer): Boolean;
    /// <summary>Positie van een losgemaakte host, in client-coördinaten van zijn venster.</summary>
    procedure PlaceDetached(AServer: TRdcServer; const ARect: TRect);
    /// <summary>Venster van het RDP-control binnen de host (voor de toetsenbordfocus), of 0.</summary>
    function ControlHandle(AServer: TRdcServer): HWND;
    /// <summary>Schaal van de open sessie wijzigen (0 = automatisch); geldt tot die sessie wordt gesloten.</summary>
    procedure SetDesktopScale(AServer: TRdcServer; APercent: Cardinal);
    /// <summary>Reden van de laatste verbreking van de sessie van AServer (0 = geen/onbekend).</summary>
    function LastDisconnectReasonOf(AServer: TRdcServer): Integer;
    /// <summary>True als de sessie van AServer zonder fout verbroken is (door de gebruiker, afgemeld of door de
    /// server) en er geen fallback-reconnect volgt.</summary>
    function EndedNormally(AServer: TRdcServer): Boolean;
    function LastDisconnectTextOf(AServer: TRdcServer): string;
    /// <summary>Ingestelde schaal van de sessie (0 = automatisch), of -1 zonder sessie.</summary>
    function DesktopScaleOf(AServer: TRdcServer): Integer;
    /// <summary>Muisklik in de sessie van AServer.</summary>
    property OnActivated: TRdcSessionEvent read FOnActivated write FOnActivated;
    property OnPlaceHost: TRdcPlaceHostEvent read FOnPlaceHost write FOnPlaceHost;
    property OnCredentialRequest: TRdcCredentialRequest read FOnCredentialRequest write FOnCredentialRequest;
    /// <summary>Asked before a local shell with a start command connects (approval per PC).</summary>
    property OnApproveStartCommand: TRdcApproveStartCommand read FOnApproveStartCommand write FOnApproveStartCommand;
    property OnAskSshUser: TRdcAskSshUser read FOnAskSshUser write FOnAskSshUser;
    property OnAskLapsPassword: TRdcAskLapsPassword read FOnAskLapsPassword write FOnAskLapsPassword;
    /// <summary>Routes with DefersCredentials (Tailscale): ask the credentials after the endpoint is ready (default
    /// True). Off during a group connect with one typed password, which has to be handed over at once.</summary>
    property DeferRouteCredentials: Boolean read FDeferRouteCredentials write FDeferRouteCredentials;
    property OnDisplayChanged: TRdcSessionEvent read FOnDisplayChanged write FOnDisplayChanged;
    property OnStateChanged: TRdcSessionEvent read FOnStateChanged write FOnStateChanged;
    /// <summary>Released sessions (tab closed) were disconnected and freed. Release keeps a session that still has to
    /// disconnect in the pending list, where ActiveCount still counts it; listeners refresh what depends on that count
    /// (issue #59). Fired from a posted message, never inside an RDP event.</summary>
    property OnPendingFreed: TNotifyEvent read FOnPendingFreed write FOnPendingFreed;
    /// <summary>Vault for the routes' secrets (auth key / state key of a tailnet, password of a gateway).</summary>
    property Secrets: IRdcSecretAccess read FSecrets write FSecrets;
  end;

implementation

uses
  Winapi.ShellAPI,
  System.StrUtils,
  mvr.Core.Lang,
  mvr.Core.Url,
  mvr.Win.Shell,
  RdcmX.AdLdap, RdcmX.Log, RdcmX.Tailscale;

type
  /// <summary>Lives as long as the manager; a background result checks it before touching the manager.</summary>
  IRdcAlive = interface
    ['{6B1D3A5E-2F47-4C8B-9E31-7A0C5D2B9F14}']
    function IsAlive: Boolean;
    procedure Kill;
  end;

  TRdcAlive = class(TInterfacedObject, IRdcAlive)
  private
    FAlive: Boolean;
  public
    constructor Create;
    function IsAlive: Boolean;
    procedure Kill;
  end;

constructor TRdcAlive.Create;
begin
  inherited Create;
  FAlive := True;
end;

function TRdcAlive.IsAlive: Boolean;
begin
  Result := FAlive;
end;

procedure TRdcAlive.Kill;
begin
  FAlive := False;
end;

const
  WM_RDCX_FREE_PENDING = WM_USER + 10;

{ TRdcSessionRoute }

destructor TRdcSessionRoute.Destroy;
begin
  Endpoint.Free;
  inherited Destroy;
end;

{ TRdcSessionManager }

constructor TRdcSessionManager.Create(AContainer: TWinControl);
begin
  inherited Create;
  FContainer := AContainer;
  FSessions := TDictionary<TRdcServer, TRdcSession>.Create;
  FPendingFree := TList<TRdcSession>.Create;
  FDetached := TList<TRdcServer>.Create;
  FRoutes := TObjectDictionary<TRdcSession, TRdcSessionRoute>.Create([doOwnsValues]);
  FLapsPending := TDictionary<TRdcServer, Integer>.Create;
  FAlive := TRdcAlive.Create;
  FLoginTimer := TTimer.Create(nil);
  FLoginTimer.Enabled := False;
  FLoginTimer.Interval := 1000;
  FLoginTimer.OnTimer := LoginTimerFired;
  // "Keep session active": every 2 minutes, well within the usual screen saver/lock times (5 minutes and up).
  FKeepAliveTimer := TTimer.Create(nil);
  FKeepAliveTimer.Interval := 2 * 60 * 1000;
  FKeepAliveTimer.OnTimer := KeepAliveTimerFired;
  FMsgWnd := System.Classes.AllocateHWnd(MsgWndProc);
  FDeferRouteCredentials := True;
end;

destructor TRdcSessionManager.Destroy;
var
  lSession: TRdcSession;
begin
  (FAlive as IRdcAlive).Kill;
  FreeAndNil(FLapsPending);
  FOnStateChanged := nil;
  FOnDisplayChanged := nil;
  FOnPendingFreed := nil;
  FreeAndNil(FLoginTimer);
  FreeAndNil(FKeepAliveTimer);
  for lSession in FRoutes.Keys.ToArray do
    ReleaseEndpoint(lSession);
  FRoutes.Free;
  for lSession in FSessions.Values do
  begin
    lSession.OnStateChanged := nil;
    lSession.OnDisplayChanged := nil;
    lSession.Free;
  end;
  FSessions.Free;
  for lSession in FPendingFree do
  begin
    lSession.OnStateChanged := nil;
    lSession.Free;
  end;
  FPendingFree.Free;
  FDetached.Free;
  if FMsgWnd <> 0 then
    System.Classes.DeallocateHWnd(FMsgWnd);
  inherited Destroy;
end;

function TRdcSessionManager.BuildSettings(AServer: TRdcServer; out ASettings: TRdpConnectionSettings; out AError: string): Boolean;
const
  cSizeModes: array[TRdcDisplayMode] of TRdpSizeMode = (rsmDynamic, rsmClientArea, rsmFixed, rsmFullScreen);
var
  lConnection: TRdcConnectionSettings;
  lDomain: string;
  lExperience: TRdcxExperienceSettings;
  lExtras: TRdcxSettings;
  lLocal: TRdcLocalResources;
  lProvider: TRdcRouteProvider;
  lRemoteDesktop: TRdcRemoteDesktopSettings;
  lUserName: string;
begin
  AError := '';
  ASettings := TRdpConnectionSettings.Default;
  ASettings.Server := AServer.Name;
  ASettings.DisplayName := AServer.Name;
  lConnection := AServer.EffectiveConnection;
  ASettings.Port := lConnection.Port;
  ASettings.ConnectToConsole := lConnection.ConnectToConsole;
  ASettings.StartProgram := lConnection.StartProgram;
  ASettings.WorkingDir := lConnection.WorkingDir;
  ASettings.LoadBalanceInfo := lConnection.LoadBalanceInfo;

  // Extern RDCMan-profiel (buiten het bestand) is niet beschikbaar: dan vraagt de prompt de gebruikersnaam.
  if AServer.ResolveLogon(lDomain, lUserName) then
  begin
    ASettings.UserName := lUserName;
    ASettings.Domain := lDomain;
  end;
  ASettings.AuthenticationLevel := Cardinal(Ord(AServer.EffectiveSecurity.Authentication));

  lRemoteDesktop := AServer.EffectiveRemoteDesktop;
  ASettings.ColorDepth := lRemoteDesktop.ColorDepth;
  ASettings.FixedWidth := lRemoteDesktop.Width;
  ASettings.FixedHeight := lRemoteDesktop.Height;
  ASettings.SmartSizing := AServer.EffectiveDisplay.SmartSizeDockedWindows = ssScale;

  // Lokale bronnen (RDCMan localResources). Enum-volgorde = waarde voor de RDP-control.
  lLocal := AServer.EffectiveLocalResources;
  ASettings.RedirectClipboard := lLocal.RedirectClipboard;
  ASettings.RedirectDrives := lLocal.RedirectDrives;
  ASettings.RedirectPrinters := lLocal.RedirectPrinters;
  ASettings.RedirectPorts := lLocal.RedirectPorts;
  ASettings.RedirectSmartCards := lLocal.RedirectSmartCards;
  ASettings.RedirectDevices := lLocal.RedirectPnpDevices;
  ASettings.AudioRedirectionMode := Ord(lLocal.AudioRedirection);
  ASettings.AudioQualityMode := Ord(lLocal.AudioQuality);
  ASettings.AudioCaptureRedirection := lLocal.AudioCapture = acRecord;
  ASettings.KeyboardHookMode := Ord(lLocal.KeyboardHook);

  lExperience := AServer.EffectiveExperience;
  ASettings.PerformanceFlags := lExperience.PerformanceFlags;
  ASettings.NetworkConnectionType := lExperience.NetworkConnectionType;
  ASettings.BitmapCaching := lExperience.BitmapCaching;
  ASettings.AutoReconnect := lExperience.AutoReconnect;
  ASettings.ConnectTimeout := lExperience.ConnectTimeout;
  ASettings.KeepAlive := lExperience.KeepAlive;

  lExtras := AServer.EffectiveExtras;
  ASettings.SizeMode := cSizeModes[lExtras.DisplayMode];
  ASettings.ResizeDebounceMs := lExtras.ResizeDebounceMs;
  ASettings.ReconnectOnResizeFallback := lExtras.ReconnectOnResizeFallback;
  ASettings.DesktopScale := Cardinal(lExtras.DesktopScale);

  // The route sets the gateway (Direct: the .rdg gatewaySettings; Gateway: one from the file's list).
  lProvider := RdcRouteProviderOf(AServer, AError);
  if lProvider = nil then
    Exit(False);
  Result := lProvider.ApplyRdpSettings(AServer, ASettings, FSecrets, AError);
end;

procedure TRdcSessionManager.ConnectViaEndpoint(AServer: TRdcServer; ASession: TRdcSession; APort: Integer; AProvider: TRdcRouteProvider; AAskCredentials: Boolean; const ASshOptions: TRdcSshOptions);
var
  lEndpoint: TRdcRouteEndpoint;
  lError: string;
  lKey: string;
  lRoute: TRdcSessionRoute;
  lSession: TRdcSession;
begin
  ASession.BeginPrepare(_('Route voorbereiden...'));
  if not AProvider.EndpointKey(AServer, APort, lKey, lError) then
  begin
    ASession.PrepareFailed(lError);
    Exit;
  end;

  // Existing endpoint of this session (reconnect): reuse it when it leads to the same target and still runs.
  if FRoutes.TryGetValue(ASession, lRoute) then
  begin
    if SameText(lRoute.Endpoint.Key, lKey) and (lRoute.Endpoint.Port > 0) and lRoute.Endpoint.IsAlive then
    begin
      if not lRoute.Endpoint.Revalidate(lError) then
      begin
        ASession.PrepareFailed(lError);
        Exit;
      end;
      lRoute.AskCredentials := AAskCredentials;
      lRoute.SshOptions := ASshOptions;
      FinishRoute(ASession, lRoute);
      Exit;
    end;
    ReleaseEndpoint(ASession);
  end;

  lEndpoint := AProvider.CreateEndpoint(AServer, APort, FSecrets, lError);
  if lEndpoint = nil then
  begin
    ASession.PrepareFailed(lError);
    Exit;
  end;
  lRoute := TRdcSessionRoute.Create;
  lRoute.Endpoint := lEndpoint;
  lRoute.AskCredentials := AAskCredentials;
  lRoute.SshOptions := ASshOptions;
  FRoutes.Add(ASession, lRoute);
  ASession.BeginPrepare(lEndpoint.OpeningText);
  lSession := ASession;
  // The endpoint calls back on the main thread, and never after it was freed (ReleaseEndpoint).
  lEndpoint.Open(
    procedure(ASuccess: Boolean; const AOpenError: string)
    begin
      EndpointOpened(lSession, ASuccess, AOpenError);
    end);
  FLoginTimer.Enabled := True;
end;

procedure TRdcSessionManager.KeepAliveTimerFired(ASender: TObject);
begin
  PulseIdleSessions;
end;

procedure TRdcSessionManager.PulseIdleSessions;
const
  cIdleMs = 60 * 1000;
var
  lFocus: HWND;
  lInfo: TLastInputInfo;
  lLocalIdle: Boolean;
  lSession: TRdcSession;
begin
  // A session the user is working in needs no help (and must not get a stray mouse move): only sessions without
  // the keyboard focus, or all of them when nobody has touched this PC for a minute.
  lInfo.cbSize := SizeOf(lInfo);
  lLocalIdle := GetLastInputInfo(lInfo) and (GetTickCount - lInfo.dwTime >= cIdleMs);
  lFocus := GetFocus;
  for lSession in FSessions.Values do
    if lSession.KeepAliveEnabled and (lSession.State = rssLoggedIn) then
      if lLocalIdle or (lFocus = 0) or not lSession.Host.HandleAllocated or ((lFocus <> lSession.Host.Handle) and not IsChild(lSession.Host.Handle, lFocus)) then
        lSession.KeepAlivePulse;
end;

procedure TRdcSessionManager.FinishEndpointConnect(ASession: TRdpSession; ARoute: TRdcSessionRoute);
var
  lContext: TRdcCredentialContext;
  lDomain: string;
  lEndpoint: TRdcRouteEndpoint;
  lFromVault: Boolean;
  lLevel: Cardinal;
  lPassword: string;
  lServer: TRdcServer;
  lUserName: string;
begin
  lEndpoint := ARoute.Endpoint;
  // Whatever the route says: the session only connects to a loopback forward on this PC.
  if not TUrl.IsLoopbackIPv4(lEndpoint.LocalAddress) or (lEndpoint.Port <= 0) or (lEndpoint.Port > 65535) then
  begin
    TRdcLog.Write(Format('Route-eindpunt geweigerd: %s:%d is geen loopback-adres', [lEndpoint.LocalAddress, lEndpoint.Port]));
    ASession.PrepareFailed(Format(_('De route gaf geen geldig lokaal adres (%s:%d); alleen een loopback-adres (127.x) is toegestaan.'), [lEndpoint.LocalAddress, lEndpoint.Port]));
    ReleaseEndpoint(ASession);
    Exit;
  end;
  lServer := TRdcServer(ASession.Data);
  if ARoute.AskCredentials and Assigned(FOnCredentialRequest) and (lServer <> nil) then
  begin
    // Now the route resolved the target: the vault approval is bound to what it resolved (for Tailscale the tailnet
    // and the device's MagicDNS name), not to the host string from the file (second security review).
    ARoute.AskCredentials := False;
    lContext := lEndpoint.CredentialContext;
    if lContext.HostText = '' then
      lContext.HostText := lServer.Name;
    lUserName := ASession.Settings.UserName;
    lDomain := ASession.Settings.Domain;
    lPassword := '';
    lFromVault := False;
    if not FOnCredentialRequest(lServer, lContext, lUserName, lDomain, lPassword, lFromVault) then
    begin
      ASession.PrepareFailed(_('Verbinden geannuleerd.'));
      Exit;
    end;
    lLevel := TRdcPasswordVault.AuthenticationLevelFor(ASession.Settings.AuthenticationLevel, lFromVault, True);
    ASession.SetCredentials(lUserName, lDomain, lPassword, lLevel);
    WipeString(lPassword);
  end;
  // The control connects to the local forward; tab and tree keep the real server name, the status adds what the
  // route resolved.
  ASession.SetEndpoint(lEndpoint.LocalAddress, lEndpoint.Port, lEndpoint.StatusName(ASession.Settings.DisplayName));
  ASession.Connect;
end;

procedure TRdcSessionManager.FinishRoute(ASession: TRdcSession; ARoute: TRdcSessionRoute);
begin
  if ASession is TRdpSession then
    FinishEndpointConnect(TRdpSession(ASession), ARoute)
  else if ASession is TRdcTerminalSession then
    FinishTerminalEndpoint(TRdcTerminalSession(ASession), ARoute);
end;

procedure TRdcSessionManager.FinishTerminalEndpoint(ASession: TRdcTerminalSession; ARoute: TRdcSessionRoute);
var
  lEndpoint: TRdcRouteEndpoint;
  lError: string;
  lLaunch: TRdcTerminalLaunch;
  lManager: TRdcSessionManager;
  lOptions: TRdcSshOptions;
  lSession: TRdcTerminalSession;
begin
  lEndpoint := ARoute.Endpoint;
  if not TUrl.IsLoopbackIPv4(lEndpoint.LocalAddress) or (lEndpoint.Port <= 0) or (lEndpoint.Port > 65535) then
  begin
    TRdcLog.Write(Format('Route-eindpunt geweigerd: %s:%d is geen loopback-adres', [lEndpoint.LocalAddress, lEndpoint.Port]));
    ASession.PrepareFailed(Format(_('De route gaf geen geldig lokaal adres (%s:%d); alleen een loopback-adres (127.x) is toegestaan.'), [lEndpoint.LocalAddress, lEndpoint.Port]));
    ReleaseEndpoint(ASession);
    Exit;
  end;
  // ssh.exe connects to the forward; known_hosts keeps checking the real server's key (HostKeyAlias).
  lOptions := ARoute.SshOptions;
  lOptions.HostKeyAlias := RdcSshHostKeyAlias(lOptions.Host, lOptions.Port);
  // No other process may use the tunnel through a port forwarding of ssh.exe (#44).
  lOptions.NoForwardings := True;
  lOptions.Host := lEndpoint.LocalAddress;
  lOptions.Port := lEndpoint.Port;
  if not RdcSshLaunch(lOptions, lLaunch, lError) then
  begin
    ASession.PrepareFailed(lError);
    Exit;
  end;
  // Same key and caption as before (tab reuse, real server name in the status texts).
  lLaunch.Key := ASession.LaunchKey;
  lLaunch.Caption := ARoute.SshOptions.Host;
  if ARoute.SshOptions.UserName <> '' then
    lLaunch.Caption := Format('SSH %s@%s', [ARoute.SshOptions.UserName, ARoute.SshOptions.Host])
  else
    lLaunch.Caption := 'SSH ' + ARoute.SshOptions.Host;
  ASession.SetLaunch(lLaunch);
  // Only this ssh.exe (our child, still suspended) may use the forward besides RDCManagerX itself.
  lManager := Self;
  lSession := ASession;
  ASession.OnProcessCreated :=
    function(APid: Cardinal; out AAllowError: string): Boolean
    var
      lRoute: TRdcSessionRoute;
    begin
      AAllowError := _('De route van dit tabblad is gesloten.');
      Result := lManager.FRoutes.TryGetValue(lSession, lRoute) and lRoute.Endpoint.AllowProcess(APid, AAllowError);
    end;
  TRdcLog.Write(Format('SSH via route: %s:%d (sleutel gecontroleerd als %s)', [lOptions.Host, lOptions.Port, lOptions.HostKeyAlias]));
  ASession.Connect;
end;

procedure TRdcSessionManager.EndpointOpened(ASession: TRdcSession; ASuccess: Boolean; const AError: string);
var
  lRoute: TRdcSessionRoute;
begin
  if not FRoutes.TryGetValue(ASession, lRoute) then
    Exit;
  // Disconnected while the route was opening: nothing to connect any more.
  if ASession.State <> rssConnecting then
  begin
    ReleaseEndpoint(ASession);
    Exit;
  end;
  if not ASuccess then
  begin
    // AError may live in the endpoint: show it before the endpoint is freed.
    ASession.PrepareFailed(AError);
    ReleaseEndpoint(ASession);
    Exit;
  end;
  FinishRoute(ASession, lRoute);
end;

procedure TRdcSessionManager.ReleaseEndpoint(ASession: TRdcSession);
begin
  // Frees the endpoint: it removes its forward and releases what the route started.
  FRoutes.Remove(ASession);
end;

procedure TRdcSessionManager.ReleaseUnopenedEndpoint(ASession: TRdcSession);
var
  lRoute: TRdcSessionRoute;
begin
  // Disconnect while the route is still opening: without this it would connect later with the old options, for
  // example behind the user name question of a reconnect (#77). An open forward stays, for the next connect.
  if FRoutes.TryGetValue(ASession, lRoute) and (lRoute.Endpoint.Port = 0) then
    ReleaseEndpoint(ASession);
end;

procedure TRdcSessionManager.LoginTimerFired(ASender: TObject);
begin
  OpenPendingLogins;
end;

procedure TRdcSessionManager.OpenPendingLogins;
var
  lPair: TPair<TRdcSession, TRdcSessionRoute>;
  lPending: Boolean;
  lUrl: string;
begin
  // Routes that are still opening: for an interactive login open the login page in the browser, once per URL.
  lPending := False;
  for lPair in FRoutes do
    if lPair.Value.Endpoint.Port = 0 then
    begin
      lPending := True;
      lUrl := lPair.Value.Endpoint.PendingLoginUrl;
      if (lUrl = '') or (lUrl = lPair.Value.Endpoint.LoginUrlOpened) then
        Continue;
      lPair.Value.Endpoint.LoginUrlOpened := lUrl;
      if TShellHelper.OpenHttpsUrl(lUrl) then
        lPair.Key.Host.StatusText := lPair.Value.Endpoint.LoginStatusText(lUrl)
      else
        TRdcLog.Write('Login-URL geweigerd (geen https-adres).');
    end;
  if not lPending then
    FLoginTimer.Enabled := False;
end;

function TRdcSessionManager.CredentialContextFor(AServer: TRdcServer): TRdcCredentialContext;
var
  lError: string;
  lProvider: TRdcRouteProvider;
begin
  lProvider := RdcRouteProviderOf(AServer, lError);
  if lProvider <> nil then
    Result := lProvider.CredentialContext(AServer)
  else
  begin
    // Unknown route: the connect fails anyway; nothing to approve.
    Result.HostText := AServer.Name;
    Result.Hosts := [];
  end;
end;

function TRdcSessionManager.ConnectedServers: TArray<TRdcServer>;
var
  lPair: TPair<TRdcServer, TRdcSession>;
begin
  Result := [];
  for lPair in FSessions do
    if lPair.Value.State in [rssConnecting, rssConnected, rssLoggedIn] then
      Result := Result + [lPair.Key];
end;

function TRdcSessionManager.Connect(AServer: TRdcServer): Boolean;
begin
  // The server's own protocol section decides the session type (it does not inherit).
  if AServer.Settings.Protocol.IsTerminal then
    Result := ConnectTerminal(AServer)
  else
    Result := ConnectRdp(AServer);
end;

function TRdcSessionManager.TerminalLaunchFor(AServer: TRdcServer; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
var
  lOptions: TRdcSshOptions;
  lProvider: TRdcRouteProvider;
  lPs: TRdcxPsRemotingSettings;
  lPsOptions: TRdcPsRemotingOptions;
begin
  if AServer.Settings.Protocol.IsShell then
    Exit(RdcShellLaunch(AServer.Settings.Protocol.Shell, AServer.Settings.Protocol.StartCommand, AServer.Settings.Protocol.StartFolder, ALaunch, AError));
  if AServer.Settings.Protocol.IsPsRemoting then
  begin
    lPs := AServer.EffectivePsRemoting;
    lPsOptions := Default(TRdcPsRemotingOptions);
    lPsOptions.Host := AServer.Name;
    lPsOptions.UseSsl := lPs.UseSsl;
    lPsOptions.Port := lPs.Port;
    lPsOptions.Authentication := lPs.Authentication;
    lPsOptions.UserName := RdcExpandUserVariables(lPs.UserName);
    lPsOptions.ConfigurationName := lPs.ConfigurationName;
    lPsOptions.Client := lPs.Client;
    Result := RdcPsRemotingLaunch(lPsOptions, ALaunch, AError);
  end
  else
  begin
    lOptions := SshOptionsFor(AServer);
    Result := RdcSshLaunch(lOptions, ALaunch, AError);
  end;
  if not Result then
    Exit;
  lProvider := RdcRouteProviderOf(AServer, AError);
  if lProvider = nil then
    Exit(False);
  if not SameText(lProvider.Id, cRdcRouteDirect) then
  begin
    // PowerShell remoting stays Direct (Kerberos/NTLM and the HTTPS certificate name do not work through 127.0.0.x
    // without loosening checks; issue #8). SSH goes through a route with a local forward.
    if AServer.Settings.Protocol.IsPsRemoting then
    begin
      AError := Format(_('PowerShell remoting via de route "%s" wordt niet ondersteund: aanmelden en de controle van het servercertificaat werken niet via een lokale doorverbinding. Kies de route Direct.'), [lProvider.Caption]);
      Exit(False);
    end;
    if not lProvider.UsesLocalEndpoint then
    begin
      AError := Format(_('SSH via de route "%s" wordt niet ondersteund; kies Direct of een tunnelroute.'), [lProvider.Caption]);
      Exit(False);
    end;
    if lOptions.JumpHost <> '' then
    begin
      AError := _('Een jump host gaat niet samen met een tunnelroute (ssh zou de jump host buiten de tunnel om benaderen). Haal de jump host weg of kies de route Direct.');
      Exit(False);
    end;
    // The tab starts once the route is ready; the key says it goes through the route.
    ALaunch.Key := lProvider.Id + '|' + ALaunch.Key;
  end;
end;

function TRdcSessionManager.SshOptionsFor(AServer: TRdcServer): TRdcSshOptions;
var
  lSsh: TRdcxSshSettings;
begin
  lSsh := AServer.EffectiveSsh;
  Result := Default(TRdcSshOptions);
  Result.Host := AServer.Name;
  Result.Port := lSsh.Port;
  // %USERNAME% etc.: a shared file can say "my own account" (issue #4).
  Result.UserName := RdcExpandUserVariables(lSsh.UserName);
  if Result.UserName = '' then
    Result.UserName := FSshUserName;
  Result.IdentityFile := lSsh.IdentityFile;
  Result.JumpHost := RdcExpandUserVariables(lSsh.JumpHost);
  Result.Agent := lSsh.Agent;
  // Pageant's pipe name is per user and derived by Pageant itself: the bridge finds it now (and checks the process
  // serving it runs as this user). A failure is reported by RdcSshCommandLine in the tab.
  if Result.Agent = cRdcSshAgentPageant then
    TRdcTsBridge.SshPageantPipe(Result.AgentPipe, Result.AgentError);
end;

function TRdcSessionManager.TerminalRouteOf(AServer: TRdcServer): TRdcRouteProvider;
var
  lError: string;
begin
  // The route with a local forward an SSH tab goes through; nil = straight to the host.
  Result := RdcRouteProviderOf(AServer, lError);
  if (Result <> nil) and not Result.UsesLocalEndpoint then
    Result := nil;
end;

function TRdcSessionManager.ConnectTerminal(AServer: TRdcServer): Boolean;
var
  lError: string;
  lExisting: TRdcSession;
  lLaunch: TRdcTerminalLaunch;
  lOk: Boolean;
  lOptions: TRdcSshOptions;
  lProvider: TRdcRouteProvider;
  lSession: TRdcTerminalSession;
begin
  lExisting := Find(AServer);
  if (lExisting <> nil) and (lExisting.State <> rssDisconnected) then
    Exit(True);
  if not ApproveTerminalStart(AServer) then
    Exit(False);
  lOk := TerminalLaunchFor(AServer, lLaunch, lError);
  // As administrator: a separate elevated window (UAC), no tab. Already elevated: simply a tab.
  if lOk and AServer.Settings.Protocol.RunAsAdmin and not RdcIsProcessElevated then
  begin
    lOk := StartAdminShell(AServer, lError);
    if lOk or (lError = '') then
      Exit(lOk); // started, or No in the UAC prompt
  end;
  if not lOk then
    lLaunch.Caption := AServer.Caption;
  // A disconnected session of another type or that starts something else: release it, a new one follows.
  if (lExisting <> nil) and not ((lExisting is TRdcTerminalSession) and (TRdcTerminalSession(lExisting).LaunchKey = lLaunch.Key)) then
  begin
    Release(AServer);
    lExisting := nil;
  end;
  lSession := TRdcTerminalSession(lExisting);
  if lSession = nil then
  begin
    lSession := TRdcTerminalSession.Create(FContainer, lLaunch);
    AddSession(AServer, lSession);
  end;
  lProvider := nil;
  if lOk and AServer.Settings.Protocol.IsSsh then
    lProvider := TerminalRouteOf(AServer);
  if lOk and (lProvider <> nil) then
  begin
    lOptions := SshOptionsFor(AServer);
    ConnectViaEndpoint(AServer, lSession, lOptions.Port, lProvider, False, lOptions);
  end
  else if lOk then
  begin
    // A route with a forward that is no longer used: clean up.
    ReleaseEndpoint(lSession);
    lSession.Connect;
  end
  else
  begin
    // The error goes into the tab, like an RDP route error.
    lSession.BeginPrepare('');
    lSession.PrepareFailed(lError);
  end;
  Result := True;
end;

function TRdcSessionManager.ApproveTerminalStart(AServer: TRdcServer): Boolean;
begin
  // A start command or an administrator shell from the file runs on this PC: only after approval (cancelled = not
  // connected, like a password).
  if AServer.Settings.Protocol.IsShell and ((AServer.Settings.Protocol.StartCommand <> '') or AServer.Settings.Protocol.RunAsAdmin)
    and Assigned(FOnApproveStartCommand) and not FOnApproveStartCommand(AServer) then
    Exit(False);
  // Without a user name ssh.exe would silently use the Windows user name: ask, like PuTTY.
  FSshUserName := '';
  if AServer.Settings.Protocol.IsSsh and (AServer.EffectiveSsh.UserName = '') and Assigned(FOnAskSshUser) and not FOnAskSshUser(AServer, FSshUserName) then
    Exit(False);
  Result := True;
end;

function TRdcSessionManager.OpenInWindowsTerminal(AServer: TRdcServer; out AError: string): Boolean;
var
  lLaunch: TRdcTerminalLaunch;
  lWt: string;
begin
  AError := '';
  if not AServer.Settings.Protocol.IsTerminal then
    Exit(False);
  if AServer.Settings.Protocol.RunAsAdmin and not RdcIsProcessElevated then
  begin
    AError := _('Een shell als administrator opent in een eigen venster met verhoogde rechten; Openen in Windows Terminal is daarvoor niet beschikbaar.');
    Exit(False);
  end;
  // The tunnel routes only accept connections from RDCManagerX itself.
  if AServer.Settings.Protocol.IsSsh and (TerminalRouteOf(AServer) <> nil) then
  begin
    AError := _('Openen in Windows Terminal kan alleen met de route Direct: een tunnelroute is alleen voor RDCManagerX zelf.');
    Exit(False);
  end;
  lWt := RdcWindowsTerminalPath;
  if lWt = '' then
  begin
    AError := _('Windows Terminal is niet geïnstalleerd (wt.exe niet gevonden).');
    Exit(False);
  end;
  if not ApproveTerminalStart(AServer) then
    Exit(False);
  if not TerminalLaunchFor(AServer, lLaunch, AError) then
    Exit(False);
  // Only the program: the command line may hold a user name.
  TRdcLog.Write(AServer.Caption + ': openen in Windows Terminal (' + lLaunch.Application + ')');
  Result := ShellExecute(GetAncestor(FContainer.Handle, GA_ROOT), 'open', PChar(lWt), PChar(RdcWindowsTerminalArguments(lLaunch, AServer.Caption)), nil, SW_SHOWNORMAL) > 32;
  if not Result then
    AError := SysErrorMessage(GetLastError);
end;

function TRdcSessionManager.StartAdminShell(AServer: TRdcServer; out AError: string): Boolean;
var
  lProtocol: TRdcxProtocolSettings;
  lRequest: TRdcAdminShellRequest;
begin
  lProtocol := AServer.Settings.Protocol;
  lRequest.Shell := lProtocol.Shell;
  lRequest.Command := lProtocol.StartCommand;
  lRequest.Folder := '';
  if lProtocol.StartFolder <> '' then
    lRequest.Folder := RdcShellExpandFolder(lProtocol.StartFolder);
  lRequest.Caption := AServer.Caption;
  TRdcLog.Write(AServer.Caption + ': lokale shell als administrator starten (UAC)');
  Result := RdcStartAdminShell(lRequest, GetAncestor(FContainer.Handle, GA_ROOT), AError);
  if not Result and (AError = '') then
    TRdcLog.Write(AServer.Caption + ': UAC-vraag geweigerd');
end;

procedure TRdcSessionManager.AddSession(AServer: TRdcServer; ASession: TRdcSession);
begin
  ASession.Host.Visible := False;
  ASession.Host.OnActivated := HostActivated;
  if Assigned(FOnPlaceHost) then
    FOnPlaceHost(AServer, ASession.Host);
  ASession.Data := AServer;
  ASession.OnLog := SessionLog;
  ASession.OnStateChanged := SessionStateChanged;
  ASession.OnDisplayChanged := SessionDisplayChanged;
  FSessions.Add(AServer, ASession);
end;

function TRdcSessionManager.ConnectRdp(AServer: TRdcServer): Boolean;
var
  lDomain: string;
  lAskLater: Boolean;
  lError: string;
  lFromVault: Boolean;
  lLevel: Cardinal;
  lRouteError: string;
  lPassword: string;
  lProvider: TRdcRouteProvider;
  lExisting: TRdcSession;
  lSession: TRdpSession;
  lSettings: TRdpConnectionSettings;
  lUserName: string;
  lLaps: Boolean;
  lLapsBase: string;
  lLapsFilter: string;
  lLapsOptions: TRdcLapsOptions;
  lLapsTarget: string;
begin
  Result := False;
  lExisting := Find(AServer);
  if (lExisting <> nil) and (lExisting.State <> rssDisconnected) then
    Exit(True);
  // A LAPS fetch of an earlier connect may still be running: its result must not reach this connect.
  FLapsPending.Remove(AServer);
  // A disconnected session of another type (the protocol changed): release it, a new one follows.
  if (lExisting <> nil) and not (lExisting is TRdpSession) then
  begin
    Release(AServer);
    lExisting := nil;
  end;
  lSession := TRdpSession(lExisting);

  // Route not usable (unknown route, gateway not found): do not ask a password; the error goes into the tab (below).
  if BuildSettings(AServer, lSettings, lError) then
    lRouteError := ''
  else
    lRouteError := lError;
  lProvider := RdcRouteProviderOf(AServer, lError);
  lUserName := lSettings.UserName;
  lDomain := lSettings.Domain;
  lPassword := '';
  lFromVault := False;
  lLaps := (lRouteError = '') and AServer.EffectiveLaps.Enabled;
  if lLaps then
  begin
    // The LAPS password is only for the computer itself: never through a route that resolves its target elsewhere
    // (a tunnel route could name another device than the AD computer).
    if lProvider.UsesLocalEndpoint then
      lRouteError := _('Het LAPS-wachtwoord gaat alleen via route Direct of RDP-gateway naar de computer zelf; kies een van die routes of zet LAPS uit.')
    else
    begin
      lLapsOptions := Default(TRdcLapsOptions);
      lLapsOptions.Host := AServer.Name;
      lLapsOptions.Server := AServer.EffectiveLaps.Server;
      lLapsOptions.LegacyAccount := AServer.EffectiveLaps.LegacyAccount;
      lLapsOptions.UserName := RdcExpandUserVariables(AServer.EffectiveLaps.UserName);
      lLapsOptions.AllowForeign := lLapsOptions.UserName <> '';
      if not RdcLapsSearch(lLapsOptions.Host, lLapsOptions.Server, RdcThisPcDomain, RdcThisPcForest, lLapsOptions.AllowForeign, lLapsBase, lLapsFilter, lLapsTarget, lError) then
        lRouteError := Format(_('LAPS: %s'), [lError])
      else if (lLapsOptions.UserName <> '') and (not Assigned(FOnAskLapsPassword) or not FOnAskLapsPassword(AServer, lLapsOptions.UserName, lLapsTarget, lLapsOptions.Password)) then
      begin
        WipeString(lSettings.GatewayPassword);
        Exit;
      end;
    end;
  end;
  lAskLater := (lRouteError = '') and lProvider.UsesLocalEndpoint and lProvider.DefersCredentials and FDeferRouteCredentials;
  if (lRouteError = '') and not lLaps and not lAskLater and Assigned(FOnCredentialRequest) and not FOnCredentialRequest(AServer, CredentialContextFor(AServer), lUserName, lDomain, lPassword, lFromVault) then
  begin
    WipeString(lSettings.GatewayPassword);
    Exit;
  end;
  // A password from the vault never goes to a server that is not authenticated without a warning.
  lLevel := TRdcPasswordVault.AuthenticationLevelFor(lSettings.AuthenticationLevel, lFromVault, (lProvider <> nil) and lProvider.UsesLocalEndpoint);
  if lLevel <> lSettings.AuthenticationLevel then
  begin
    TRdcLog.Write(Format('%s: AuthenticationLevel %d -> %d (wachtwoord uit de kluis)', [AServer.Caption, lSettings.AuthenticationLevel, lLevel]));
    lSettings.AuthenticationLevel := lLevel;
  end;
  lSettings.UserName := lUserName;
  lSettings.Domain := lDomain;
  lSettings.Password := lPassword;
  WipeString(lPassword);

  if lSession = nil then
  begin
    lSession := TRdpSession.Create(FContainer);
    AddSession(AServer, lSession);
    TRdcLog.Write(Format('%s: RDP-control %s', [AServer.Caption, lSession.ControlClassName]));
  end;

  lSession.Settings := lSettings;
  WipeString(lSettings.Password);
  WipeString(lSettings.GatewayPassword);
  if lRouteError <> '' then
  begin
    lSession.BeginPrepare('');
    lSession.PrepareFailed(lRouteError);
  end
  else if lLaps then
  begin
    ReleaseEndpoint(lSession);
    StartLapsConnect(AServer, lSession, lLapsOptions);
    WipeString(lLapsOptions.Password);
  end
  else if lProvider.UsesLocalEndpoint then
    ConnectViaEndpoint(AServer, lSession, lSession.Settings.Port, lProvider, lAskLater, Default(TRdcSshOptions))
  else
  begin
    // No route with a local endpoint (any more): clean up an old forward of this session.
    ReleaseEndpoint(lSession);
    lSession.Connect;
  end;
  Result := True;
end;

procedure TRdcSessionManager.StartLapsConnect(AServer: TRdcServer; ASession: TRdpSession; const AOptions: TRdcLapsOptions);
var
  lAlive: IRdcAlive;
  lOptions: TRdcLapsOptions;
  lSeq: Integer;
begin
  Inc(FLapsSeq);
  lSeq := FLapsSeq;
  FLapsPending.AddOrSetValue(AServer, lSeq);
  lOptions := AOptions;
  lAlive := FAlive as IRdcAlive;
  ASession.BeginPrepare(_('LAPS-wachtwoord ophalen uit Active Directory...'));
  TRdcLog.Write(Format('%s: LAPS-wachtwoord ophalen (%s)', [AServer.Caption, IfThen(lOptions.UserName = '', 'huidig account', lOptions.UserName)]));
  TThread.CreateAnonymousThread(
    procedure
    var
      lError: string;
      lResult: TRdcLapsResult;
      lSuccess: Boolean;
    begin
      try
        lSuccess := RdcLapsFetch(lOptions, lResult, lError);
      except
        on E: Exception do
        begin
          lSuccess := False;
          lError := E.Message;
        end;
      end;
      WipeString(lOptions.Password);
      TThread.Queue(nil,
        procedure
        var
          lCurrent: Integer;
        begin
          try
            // The manager is gone, the tab was closed, or a newer connect started: drop the result.
            if lAlive.IsAlive and FLapsPending.TryGetValue(AServer, lCurrent) and (lCurrent = lSeq) then
            begin
              FLapsPending.Remove(AServer);
              if (Find(AServer) = ASession) and (ASession.State <> rssDisconnected) then
                FinishLapsConnect(AServer, ASession, lSuccess, lResult, lError);
            end;
          finally
            lResult.Wipe;
          end;
        end);
    end).Start;
end;

procedure TRdcSessionManager.FinishLapsConnect(AServer: TRdcServer; ASession: TRdpSession; ASuccess: Boolean; var AResult: TRdcLapsResult; const AError: string);
var
  lLevel: Cardinal;
  lSettings: TRdpConnectionSettings;
begin
  if not ASuccess then
  begin
    TRdcLog.Write(Format('%s: LAPS mislukt: %s', [AServer.Caption, AError]));
    ASession.PrepareFailed(Format(_('LAPS: %s'), [AError]));
    Exit;
  end;
  // Never the password in the log: only where it came from.
  TRdcLog.Write(Format('%s: LAPS-wachtwoord uit %s voor %s\%s', [AServer.Caption, AResult.Source, AResult.Domain, AResult.UserName]));
  lSettings := ASession.Settings;
  lSettings.UserName := AResult.UserName;
  lSettings.Domain := AResult.Domain;
  lSettings.Password := AResult.Password;
  AResult.Wipe;
  // Like a vault password: only to a server that proves its identity (route Direct or Gateway, see ConnectRdp).
  lLevel := TRdcPasswordVault.AuthenticationLevelFor(lSettings.AuthenticationLevel, True, False);
  if lLevel <> lSettings.AuthenticationLevel then
  begin
    TRdcLog.Write(Format('%s: AuthenticationLevel %d -> %d (LAPS-wachtwoord)', [AServer.Caption, lSettings.AuthenticationLevel, lLevel]));
    lSettings.AuthenticationLevel := lLevel;
  end;
  ASession.Settings := lSettings;
  WipeString(lSettings.Password);
  ASession.Connect;
end;

procedure TRdcSessionManager.Disconnect(AServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  FLapsPending.Remove(AServer);
  lSession := Find(AServer);
  if lSession <> nil then
  begin
    ReleaseUnopenedEndpoint(lSession);
    lSession.Disconnect;
  end;
end;

procedure TRdcSessionManager.DisconnectAll;
var
  lSession: TRdcSession;
begin
  FLapsPending.Clear;
  for lSession in FSessions.Values do
  begin
    ReleaseUnopenedEndpoint(lSession);
    lSession.Disconnect;
  end;
end;

function TRdcSessionManager.Find(AServer: TRdcServer): TRdcSession;
begin
  if (AServer = nil) or not FSessions.TryGetValue(AServer, Result) then
    Result := nil;
end;

function TRdcSessionManager.HasError(AServer: TRdcServer): Boolean;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  Result := (lSession <> nil) and (lSession.State = rssDisconnected) and (lSession.LastError <> '');
end;

function TRdcSessionManager.StateOf(AServer: TRdcServer): TRdcSessionState;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    Result := lSession.State
  else
    Result := rssDisconnected;
end;

function TRdcSessionManager.ActiveServers: TArray<TRdcServer>;
var
  lPair: TPair<TRdcServer, TRdcSession>;
begin
  Result := nil;
  for lPair in FSessions do
    if lPair.Value.State <> rssDisconnected then
      Result := Result + [lPair.Key];
end;

function TRdcSessionManager.ActiveCount: Integer;
var
  lSession: TRdcSession;
begin
  Result := 0;
  for lSession in FSessions.Values do
    if lSession.State <> rssDisconnected then
      Inc(Result);
  for lSession in FPendingFree do
    if lSession.State <> rssDisconnected then
      Inc(Result);
end;

procedure TRdcSessionManager.NotifyDpiChanged;
var
  lSession: TRdcSession;
begin
  for lSession in FSessions.Values do
    lSession.NotifyDpiChanged;
end;

procedure TRdcSessionManager.Release(AServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  FLapsPending.Remove(AServer);
  if IsDetached(AServer) then
    Reattach(AServer);
  lSession := Find(AServer);
  if lSession = nil then
    Exit;
  FSessions.Remove(AServer);
  ReleaseEndpoint(lSession);
  lSession.Data := nil;
  lSession.OnDisplayChanged := nil;
  lSession.Host.OnActivated := nil;
  lSession.Host.Visible := False;
  FPendingFree.Add(lSession);
  lSession.OnStateChanged := PendingSessionStateChanged;
  if lSession.State = rssDisconnected then
    PostMessage(FMsgWnd, WM_RDCX_FREE_PENDING, 0, 0)
  else
    lSession.Disconnect;
end;

procedure TRdcSessionManager.ShowServers(const AServers: array of TRdcServer; const ARects: array of TRect);

  function IndexOfServer(AServer: TRdcServer): Integer;
  begin
    for Result := 0 to High(AServers) do
      if AServers[Result] = AServer then
        Exit;
    Result := -1;
  end;

var
  lIndex: Integer;
  lPair: TPair<TRdcServer, TRdcSession>;
begin
  // Eerst de zichtbare op hun plek zetten en tonen, dan de rest verbergen: voorkomt een flits van het lege paneel.
  for lPair in FSessions do
  begin
    lIndex := IndexOfServer(lPair.Key);
    if (lIndex < 0) or IsDetached(lPair.Key) then
      Continue;
    if lPair.Value.Host.BoundsRect <> ARects[lIndex] then
      lPair.Value.Host.BoundsRect := ARects[lIndex];
    lPair.Value.Host.Visible := True;
  end;
  for lPair in FSessions do
    if (IndexOfServer(lPair.Key) < 0) and not IsDetached(lPair.Key) then
      lPair.Value.Host.Visible := False;
end;

procedure TRdcSessionManager.Detach(AServer: TRdcServer; AParentWnd: HWND);
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if (lSession = nil) or (AParentWnd = 0) then
    Exit;
  Winapi.Windows.SetParent(lSession.Host.Handle, AParentWnd);
  if not FDetached.Contains(AServer) then
    FDetached.Add(AServer);
  lSession.Host.Visible := True;
end;

procedure TRdcSessionManager.Reattach(AServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  FDetached.Remove(AServer);
  lSession := Find(AServer);
  if lSession = nil then
    Exit;
  lSession.Host.Visible := False;
  Winapi.Windows.SetParent(lSession.Host.Handle, FContainer.Handle);
end;

function TRdcSessionManager.IsDetached(AServer: TRdcServer): Boolean;
begin
  Result := FDetached.Contains(AServer);
end;

procedure TRdcSessionManager.PlaceDetached(AServer: TRdcServer; const ARect: TRect);
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if (lSession <> nil) and IsDetached(AServer) then
    lSession.Host.BoundsRect := ARect;
end;

procedure TRdcSessionManager.SetDesktopScale(AServer: TRdcServer; APercent: Cardinal);
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    lSession.SetDesktopScale(APercent);
end;



function TRdcSessionManager.LastDisconnectTextOf(AServer: TRdcServer): string;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    Result := lSession.LastDisconnectText
  else
    Result := '';
end;


function TRdcSessionManager.EndedNormally(AServer: TRdcServer): Boolean;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  Result := (lSession <> nil) and (lSession.State = rssDisconnected) and not lSession.ReconnectPending and (lSession.LastError = '');
end;

function TRdcSessionManager.LastDisconnectReasonOf(AServer: TRdcServer): Integer;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    Result := lSession.LastDisconnectReason
  else
    Result := 0;
end;

function TRdcSessionManager.DesktopScaleOf(AServer: TRdcServer): Integer;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    Result := lSession.DesktopScale
  else
    Result := -1;
end;

function TRdcSessionManager.ControlHandle(AServer: TRdcServer): HWND;
var
  lSession: TRdcSession;
begin
  lSession := Find(AServer);
  if lSession <> nil then
    Result := lSession.InputWindow
  else
    Result := 0;
end;

procedure TRdcSessionManager.HostActivated(ASender: TObject);
var
  lPair: TPair<TRdcServer, TRdcSession>;
begin
  for lPair in FSessions do
    if lPair.Value.Host = ASender then
    begin
      if Assigned(FOnActivated) then
        FOnActivated(Self, lPair.Key);
      Exit;
    end;
end;

procedure TRdcSessionManager.PendingSessionStateChanged(ASender: TObject);
begin
  if TRdcSession(ASender).State = rssDisconnected then
    PostMessage(FMsgWnd, WM_RDCX_FREE_PENDING, 0, 0);
end;

procedure TRdcSessionManager.FreePendingSessions;
var
  lFreed: Boolean;
  lIndex: Integer;
  lSession: TRdcSession;
begin
  lFreed := False;
  for lIndex := FPendingFree.Count - 1 downto 0 do
  begin
    lSession := FPendingFree[lIndex];
    if lSession.State = rssDisconnected then
    begin
      FPendingFree.Delete(lIndex);
      lSession.OnStateChanged := nil;
      lSession.Free;
      lFreed := True;
    end;
  end;
  if lFreed and Assigned(FOnPendingFreed) then
    FOnPendingFreed(Self);
end;

procedure TRdcSessionManager.MsgWndProc(var AMessage: TMessage);
begin
  if AMessage.Msg = WM_RDCX_FREE_PENDING then
    FreePendingSessions
  else
    AMessage.Result := DefWindowProc(FMsgWnd, AMessage.Msg, AMessage.WParam, AMessage.LParam);
end;

procedure TRdcSessionManager.SessionStateChanged(ASender: TObject);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(ASender).Data);
  if lServer = nil then
    Exit;
  TRdcLog.Write(Format('%s: status %s', [lServer.Caption, cRdcSessionStateNames[TRdcSession(ASender).State]]));
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, lServer);
end;

procedure TRdcSessionManager.SessionDisplayChanged(ASender: TObject);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(ASender).Data);
  if (lServer <> nil) and Assigned(FOnDisplayChanged) then
    FOnDisplayChanged(Self, lServer);
end;

procedure TRdcSessionManager.SessionLog(ASender: TObject; const AMessage: string);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(ASender).Data);
  if lServer <> nil then
    TRdcLog.Write(lServer.Caption + ': ' + AMessage)
  else
    TRdcLog.Write(AMessage);
end;

end.
