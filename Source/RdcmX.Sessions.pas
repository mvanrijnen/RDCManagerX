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
  RdcmX.AdminShell, RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes, RdcmX.SessionBase, RdcmX.Terminal.Commands, RdcmX.Terminal.Session;

type
  TRdcSessionEvent = procedure(aSender: TObject; aServer: TRdcServer) of object;
  /// <summary>aFromVault: the password came from the vault (then AuthenticationLevel is never 0).</summary>
  TRdcCredentialRequest = function(aServer: TRdcServer; const aContext: TRdcCredentialContext; var aUserName, aDomain: string; out aPassword: string; out aFromVault: Boolean): Boolean of object;
  TRdcPlaceHostEvent = procedure(aServer: TRdcServer; aHost: TControl) of object;
  /// <summary>A local shell with a start command: may it run? False = do not connect.</summary>
  TRdcApproveStartCommand = function(aServer: TRdcServer): Boolean of object;
  /// <summary>User name for an SSH server that has none anywhere (like PuTTY's "login as:"); False = cancelled.</summary>
  TRdcAskSshUser = function(aServer: TRdcServer; out aUserName: string): Boolean of object;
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
    /// <summary>The user name typed for this connect when the settings have none.</summary>
    FSshUserName: string;
    FDeferRouteCredentials: Boolean;
    FOnPlaceHost: TRdcPlaceHostEvent;
    FOnDisplayChanged: TRdcSessionEvent;
    FOnStateChanged: TRdcSessionEvent;
    function BuildSettings(aServer: TRdcServer; out aSettings: TRdpConnectionSettings; out aError: string): Boolean;
    procedure AddSession(aServer: TRdcServer; aSession: TRdcSession);
    function ConnectRdp(aServer: TRdcServer): Boolean;
    function ConnectTerminal(aServer: TRdcServer): Boolean;
    function StartAdminShell(aServer: TRdcServer; out aError: string): Boolean;
    function TerminalLaunchFor(aServer: TRdcServer; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
    procedure ConnectViaEndpoint(aServer: TRdcServer; aSession: TRdcSession; aPort: Integer; aProvider: TRdcRouteProvider; aAskCredentials: Boolean; const aSshOptions: TRdcSshOptions);
    procedure EndpointOpened(aSession: TRdcSession; aSuccess: Boolean; const aError: string);
    procedure FinishRoute(aSession: TRdcSession; aRoute: TRdcSessionRoute);
    procedure FinishEndpointConnect(aSession: TRdpSession; aRoute: TRdcSessionRoute);
    procedure FinishTerminalEndpoint(aSession: TRdcTerminalSession; aRoute: TRdcSessionRoute);
    function SshOptionsFor(aServer: TRdcServer): TRdcSshOptions;
    function TerminalRouteOf(aServer: TRdcServer): TRdcRouteProvider;
    procedure KeepAliveTimerFired(aSender: TObject);
    procedure PulseIdleSessions;
    procedure ReleaseEndpoint(aSession: TRdcSession);
    procedure LoginTimerFired(aSender: TObject);
    procedure OpenPendingLogins;
    procedure FreePendingSessions;
    procedure HostActivated(aSender: TObject);
    procedure MsgWndProc(var aMessage: TMessage);
    procedure PendingSessionStateChanged(aSender: TObject);
    procedure SessionDisplayChanged(aSender: TObject);
    procedure SessionLog(aSender: TObject; const aMessage: string);
    procedure SessionStateChanged(aSender: TObject);
  public
    constructor Create(aContainer: TWinControl);
    destructor Destroy; override;
    /// <summary>Vraagt (via OnCredentialRequest) het wachtwoord en verbindt. False als de gebruiker annuleert.</summary>
    function Connect(aServer: TRdcServer): Boolean;
    /// <summary>The hosts the server's password goes to on its effective route (RDP server, plus a gateway in the
    /// path; empty for a route that resolves its target later, such as Tailscale). From the model only: no vault
    /// access, no prompts.</summary>
    function CredentialContextFor(aServer: TRdcServer): TRdcCredentialContext;
    procedure Disconnect(aServer: TRdcServer);
    procedure DisconnectAll;
    function Find(aServer: TRdcServer): TRdcSession;
    function HasError(aServer: TRdcServer): Boolean;
    procedure NotifyDpiChanged;
    /// <summary>Server wordt verwijderd: verbreken en de sessie (uitgesteld) vrijgeven.</summary>
    procedure Release(aServer: TRdcServer);
    /// <summary>Toont de hosts van aServers op de bijbehorende aRects (client-coördinaten van de container) en
    /// verbergt alle andere. nil-items worden overgeslagen.</summary>
    procedure ShowServers(const aServers: array of TRdcServer; const aRects: array of TRect);
    function ActiveCount: Integer;
    /// <summary>Servers met een sessie die niet verbroken is.</summary>
    function ActiveServers: TArray<TRdcServer>;
    function StateOf(aServer: TRdcServer): TRdcSessionState;
    /// <summary>Servers with a session that is connecting or connected (the "Connected" section of the tree).</summary>
    function ConnectedServers: TArray<TRdcServer>;
    /// <summary>Host van aServer naar een ander venster verplaatsen (op Win32-niveau; VCL-Parent blijft gelijk).</summary>
    procedure Detach(aServer: TRdcServer; aParentWnd: HWND);
    /// <summary>Host terug in het sessiegebied (wordt daarna door ShowServers weer geplaatst).</summary>
    procedure Reattach(aServer: TRdcServer);
    function IsDetached(aServer: TRdcServer): Boolean;
    /// <summary>Positie van een losgemaakte host, in client-coördinaten van zijn venster.</summary>
    procedure PlaceDetached(aServer: TRdcServer; const aRect: TRect);
    /// <summary>Venster van het RDP-control binnen de host (voor de toetsenbordfocus), of 0.</summary>
    function ControlHandle(aServer: TRdcServer): HWND;
    /// <summary>Schaal van de open sessie wijzigen (0 = automatisch); geldt tot die sessie wordt gesloten.</summary>
    procedure SetDesktopScale(aServer: TRdcServer; aPercent: Cardinal);
    /// <summary>Reden van de laatste verbreking van de sessie van aServer (0 = geen/onbekend).</summary>
    function LastDisconnectReasonOf(aServer: TRdcServer): Integer;
    /// <summary>True als de sessie van aServer zonder fout verbroken is (door de gebruiker, afgemeld of door de
    /// server) en er geen fallback-reconnect volgt.</summary>
    function EndedNormally(aServer: TRdcServer): Boolean;
    function LastDisconnectTextOf(aServer: TRdcServer): string;
    /// <summary>Ingestelde schaal van de sessie (0 = automatisch), of -1 zonder sessie.</summary>
    function DesktopScaleOf(aServer: TRdcServer): Integer;
    /// <summary>Muisklik in de sessie van aServer.</summary>
    property OnActivated: TRdcSessionEvent read FOnActivated write FOnActivated;
    property OnPlaceHost: TRdcPlaceHostEvent read FOnPlaceHost write FOnPlaceHost;
    property OnCredentialRequest: TRdcCredentialRequest read FOnCredentialRequest write FOnCredentialRequest;
    /// <summary>Asked before a local shell with a start command connects (approval per PC).</summary>
    property OnApproveStartCommand: TRdcApproveStartCommand read FOnApproveStartCommand write FOnApproveStartCommand;
    property OnAskSshUser: TRdcAskSshUser read FOnAskSshUser write FOnAskSshUser;
    /// <summary>Routes with DefersCredentials (Tailscale): ask the credentials after the endpoint is ready (default
    /// True). Off during a group connect with one typed password, which has to be handed over at once.</summary>
    property DeferRouteCredentials: Boolean read FDeferRouteCredentials write FDeferRouteCredentials;
    property OnDisplayChanged: TRdcSessionEvent read FOnDisplayChanged write FOnDisplayChanged;
    property OnStateChanged: TRdcSessionEvent read FOnStateChanged write FOnStateChanged;
    /// <summary>Vault for the routes' secrets (auth key / state key of a tailnet, password of a gateway).</summary>
    property Secrets: IRdcSecretAccess read FSecrets write FSecrets;
  end;

implementation

uses
  System.StrUtils,
  mvr.Core.Lang,
  mvr.Core.Url,
  mvr.Win.Shell,
  RdcmX.Log;

const
  WM_RDCX_FREE_PENDING = WM_USER + 10;

{ TRdcSessionRoute }

destructor TRdcSessionRoute.Destroy;
begin
  Endpoint.Free;
  inherited Destroy;
end;

{ TRdcSessionManager }

constructor TRdcSessionManager.Create(aContainer: TWinControl);
begin
  inherited Create;
  FContainer := aContainer;
  FSessions := TDictionary<TRdcServer, TRdcSession>.Create;
  FPendingFree := TList<TRdcSession>.Create;
  FDetached := TList<TRdcServer>.Create;
  FRoutes := TObjectDictionary<TRdcSession, TRdcSessionRoute>.Create([doOwnsValues]);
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
  FOnStateChanged := nil;
  FOnDisplayChanged := nil;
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

function TRdcSessionManager.BuildSettings(aServer: TRdcServer; out aSettings: TRdpConnectionSettings; out aError: string): Boolean;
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
  aError := '';
  aSettings := TRdpConnectionSettings.Default;
  aSettings.Server := aServer.Name;
  aSettings.DisplayName := aServer.Name;
  lConnection := aServer.EffectiveConnection;
  aSettings.Port := lConnection.Port;
  aSettings.ConnectToConsole := lConnection.ConnectToConsole;
  aSettings.StartProgram := lConnection.StartProgram;
  aSettings.WorkingDir := lConnection.WorkingDir;
  aSettings.LoadBalanceInfo := lConnection.LoadBalanceInfo;

  // Extern RDCMan-profiel (buiten het bestand) is niet beschikbaar: dan vraagt de prompt de gebruikersnaam.
  if aServer.ResolveLogon(lDomain, lUserName) then
  begin
    aSettings.UserName := lUserName;
    aSettings.Domain := lDomain;
  end;
  aSettings.AuthenticationLevel := Cardinal(Ord(aServer.EffectiveSecurity.Authentication));

  lRemoteDesktop := aServer.EffectiveRemoteDesktop;
  aSettings.ColorDepth := lRemoteDesktop.ColorDepth;
  aSettings.FixedWidth := lRemoteDesktop.Width;
  aSettings.FixedHeight := lRemoteDesktop.Height;
  aSettings.SmartSizing := aServer.EffectiveDisplay.SmartSizeDockedWindows = ssScale;

  // Lokale bronnen (RDCMan localResources). Enum-volgorde = waarde voor de RDP-control.
  lLocal := aServer.EffectiveLocalResources;
  aSettings.RedirectClipboard := lLocal.RedirectClipboard;
  aSettings.RedirectDrives := lLocal.RedirectDrives;
  aSettings.RedirectPrinters := lLocal.RedirectPrinters;
  aSettings.RedirectPorts := lLocal.RedirectPorts;
  aSettings.RedirectSmartCards := lLocal.RedirectSmartCards;
  aSettings.RedirectDevices := lLocal.RedirectPnpDevices;
  aSettings.AudioRedirectionMode := Ord(lLocal.AudioRedirection);
  aSettings.AudioQualityMode := Ord(lLocal.AudioQuality);
  aSettings.AudioCaptureRedirection := lLocal.AudioCapture = acRecord;
  aSettings.KeyboardHookMode := Ord(lLocal.KeyboardHook);

  lExperience := aServer.EffectiveExperience;
  aSettings.PerformanceFlags := lExperience.PerformanceFlags;
  aSettings.NetworkConnectionType := lExperience.NetworkConnectionType;
  aSettings.BitmapCaching := lExperience.BitmapCaching;
  aSettings.AutoReconnect := lExperience.AutoReconnect;
  aSettings.KeepAlive := lExperience.KeepAlive;

  lExtras := aServer.EffectiveExtras;
  aSettings.SizeMode := cSizeModes[lExtras.DisplayMode];
  aSettings.ResizeDebounceMs := lExtras.ResizeDebounceMs;
  aSettings.ReconnectOnResizeFallback := lExtras.ReconnectOnResizeFallback;
  aSettings.DesktopScale := Cardinal(lExtras.DesktopScale);

  // The route sets the gateway (Direct: the .rdg gatewaySettings; Gateway: one from the file's list).
  lProvider := RdcRouteProviderOf(aServer, aError);
  if lProvider = nil then
    Exit(False);
  Result := lProvider.ApplyRdpSettings(aServer, aSettings, FSecrets, aError);
end;

procedure TRdcSessionManager.ConnectViaEndpoint(aServer: TRdcServer; aSession: TRdcSession; aPort: Integer; aProvider: TRdcRouteProvider; aAskCredentials: Boolean; const aSshOptions: TRdcSshOptions);
var
  lEndpoint: TRdcRouteEndpoint;
  lError: string;
  lKey: string;
  lRoute: TRdcSessionRoute;
  lSession: TRdcSession;
begin
  aSession.BeginPrepare(_('Route voorbereiden...'));
  if not aProvider.EndpointKey(aServer, aPort, lKey, lError) then
  begin
    aSession.PrepareFailed(lError);
    Exit;
  end;

  // Existing endpoint of this session (reconnect): reuse it when it leads to the same target and still runs.
  if FRoutes.TryGetValue(aSession, lRoute) then
  begin
    if SameText(lRoute.Endpoint.Key, lKey) and (lRoute.Endpoint.Port > 0) and lRoute.Endpoint.IsAlive then
    begin
      if not lRoute.Endpoint.Revalidate(lError) then
      begin
        aSession.PrepareFailed(lError);
        Exit;
      end;
      lRoute.AskCredentials := aAskCredentials;
      lRoute.SshOptions := aSshOptions;
      FinishRoute(aSession, lRoute);
      Exit;
    end;
    ReleaseEndpoint(aSession);
  end;

  lEndpoint := aProvider.CreateEndpoint(aServer, aPort, FSecrets, lError);
  if lEndpoint = nil then
  begin
    aSession.PrepareFailed(lError);
    Exit;
  end;
  lRoute := TRdcSessionRoute.Create;
  lRoute.Endpoint := lEndpoint;
  lRoute.AskCredentials := aAskCredentials;
  lRoute.SshOptions := aSshOptions;
  FRoutes.Add(aSession, lRoute);
  aSession.BeginPrepare(lEndpoint.OpeningText);
  lSession := aSession;
  // The endpoint calls back on the main thread, and never after it was freed (ReleaseEndpoint).
  lEndpoint.Open(
    procedure(aSuccess: Boolean; const aOpenError: string)
    begin
      EndpointOpened(lSession, aSuccess, aOpenError);
    end);
  FLoginTimer.Enabled := True;
end;

procedure TRdcSessionManager.KeepAliveTimerFired(aSender: TObject);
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

procedure TRdcSessionManager.FinishEndpointConnect(aSession: TRdpSession; aRoute: TRdcSessionRoute);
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
  lEndpoint := aRoute.Endpoint;
  // Whatever the route says: the session only connects to a loopback forward on this PC.
  if not TUrl.IsLoopbackIPv4(lEndpoint.LocalAddress) or (lEndpoint.Port <= 0) or (lEndpoint.Port > 65535) then
  begin
    TRdcLog.Write(Format('Route-eindpunt geweigerd: %s:%d is geen loopback-adres', [lEndpoint.LocalAddress, lEndpoint.Port]));
    aSession.PrepareFailed(Format(_('De route gaf geen geldig lokaal adres (%s:%d); alleen een loopback-adres (127.x) is toegestaan.'), [lEndpoint.LocalAddress, lEndpoint.Port]));
    ReleaseEndpoint(aSession);
    Exit;
  end;
  lServer := TRdcServer(aSession.Data);
  if aRoute.AskCredentials and Assigned(FOnCredentialRequest) and (lServer <> nil) then
  begin
    // Now the route resolved the target: the vault approval is bound to what it resolved (for Tailscale the tailnet
    // and the device's MagicDNS name), not to the host string from the file (second security review).
    aRoute.AskCredentials := False;
    lContext := lEndpoint.CredentialContext;
    if lContext.HostText = '' then
      lContext.HostText := lServer.Name;
    lUserName := aSession.Settings.UserName;
    lDomain := aSession.Settings.Domain;
    lPassword := '';
    lFromVault := False;
    if not FOnCredentialRequest(lServer, lContext, lUserName, lDomain, lPassword, lFromVault) then
    begin
      aSession.PrepareFailed(_('Verbinden geannuleerd.'));
      Exit;
    end;
    lLevel := TRdcPasswordVault.AuthenticationLevelFor(aSession.Settings.AuthenticationLevel, lFromVault, True);
    aSession.SetCredentials(lUserName, lDomain, lPassword, lLevel);
    WipeString(lPassword);
  end;
  // The control connects to the local forward; tab and tree keep the real server name, the status adds what the
  // route resolved.
  aSession.SetEndpoint(lEndpoint.LocalAddress, lEndpoint.Port, lEndpoint.StatusName(aSession.Settings.DisplayName));
  aSession.Connect;
end;

procedure TRdcSessionManager.FinishRoute(aSession: TRdcSession; aRoute: TRdcSessionRoute);
begin
  if aSession is TRdpSession then
    FinishEndpointConnect(TRdpSession(aSession), aRoute)
  else if aSession is TRdcTerminalSession then
    FinishTerminalEndpoint(TRdcTerminalSession(aSession), aRoute);
end;

procedure TRdcSessionManager.FinishTerminalEndpoint(aSession: TRdcTerminalSession; aRoute: TRdcSessionRoute);
var
  lEndpoint: TRdcRouteEndpoint;
  lError: string;
  lLaunch: TRdcTerminalLaunch;
  lManager: TRdcSessionManager;
  lOptions: TRdcSshOptions;
  lSession: TRdcTerminalSession;
begin
  lEndpoint := aRoute.Endpoint;
  if not TUrl.IsLoopbackIPv4(lEndpoint.LocalAddress) or (lEndpoint.Port <= 0) or (lEndpoint.Port > 65535) then
  begin
    TRdcLog.Write(Format('Route-eindpunt geweigerd: %s:%d is geen loopback-adres', [lEndpoint.LocalAddress, lEndpoint.Port]));
    aSession.PrepareFailed(Format(_('De route gaf geen geldig lokaal adres (%s:%d); alleen een loopback-adres (127.x) is toegestaan.'), [lEndpoint.LocalAddress, lEndpoint.Port]));
    ReleaseEndpoint(aSession);
    Exit;
  end;
  // ssh.exe connects to the forward; known_hosts keeps checking the real server's key (HostKeyAlias).
  lOptions := aRoute.SshOptions;
  lOptions.HostKeyAlias := RdcSshHostKeyAlias(lOptions.Host, lOptions.Port);
  lOptions.Host := lEndpoint.LocalAddress;
  lOptions.Port := lEndpoint.Port;
  if not RdcSshLaunch(lOptions, lLaunch, lError) then
  begin
    aSession.PrepareFailed(lError);
    Exit;
  end;
  // Same key and caption as before (tab reuse, real server name in the status texts).
  lLaunch.Key := aSession.LaunchKey;
  lLaunch.Caption := aRoute.SshOptions.Host;
  if aRoute.SshOptions.UserName <> '' then
    lLaunch.Caption := Format('SSH %s@%s', [aRoute.SshOptions.UserName, aRoute.SshOptions.Host])
  else
    lLaunch.Caption := 'SSH ' + aRoute.SshOptions.Host;
  aSession.SetLaunch(lLaunch);
  // Only this ssh.exe (our child, still suspended) may use the forward besides RDCManagerX itself.
  lManager := Self;
  lSession := aSession;
  aSession.OnProcessCreated :=
    function(aPid: Cardinal; out aAllowError: string): Boolean
    var
      lRoute: TRdcSessionRoute;
    begin
      aAllowError := _('De route van dit tabblad is gesloten.');
      Result := lManager.FRoutes.TryGetValue(lSession, lRoute) and lRoute.Endpoint.AllowProcess(aPid, aAllowError);
    end;
  TRdcLog.Write(Format('SSH via route: %s:%d (sleutel gecontroleerd als %s)', [lOptions.Host, lOptions.Port, lOptions.HostKeyAlias]));
  aSession.Connect;
end;

procedure TRdcSessionManager.EndpointOpened(aSession: TRdcSession; aSuccess: Boolean; const aError: string);
var
  lRoute: TRdcSessionRoute;
begin
  if not FRoutes.TryGetValue(aSession, lRoute) then
    Exit;
  if not aSuccess then
  begin
    // aError may live in the endpoint: show it before the endpoint is freed.
    aSession.PrepareFailed(aError);
    ReleaseEndpoint(aSession);
    Exit;
  end;
  FinishRoute(aSession, lRoute);
end;

procedure TRdcSessionManager.ReleaseEndpoint(aSession: TRdcSession);
begin
  // Frees the endpoint: it removes its forward and releases what the route started.
  FRoutes.Remove(aSession);
end;

procedure TRdcSessionManager.LoginTimerFired(aSender: TObject);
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

function TRdcSessionManager.CredentialContextFor(aServer: TRdcServer): TRdcCredentialContext;
var
  lError: string;
  lProvider: TRdcRouteProvider;
begin
  lProvider := RdcRouteProviderOf(aServer, lError);
  if lProvider <> nil then
    Result := lProvider.CredentialContext(aServer)
  else
  begin
    // Unknown route: the connect fails anyway; nothing to approve.
    Result.HostText := aServer.Name;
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

function TRdcSessionManager.Connect(aServer: TRdcServer): Boolean;
begin
  // The server's own protocol section decides the session type (it does not inherit).
  if aServer.Settings.Protocol.IsTerminal then
    Result := ConnectTerminal(aServer)
  else
    Result := ConnectRdp(aServer);
end;

function TRdcSessionManager.TerminalLaunchFor(aServer: TRdcServer; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
var
  lOptions: TRdcSshOptions;
  lProvider: TRdcRouteProvider;
  lPs: TRdcxPsRemotingSettings;
  lPsOptions: TRdcPsRemotingOptions;
begin
  if aServer.Settings.Protocol.IsShell then
    Exit(RdcShellLaunch(aServer.Settings.Protocol.Shell, aServer.Settings.Protocol.StartCommand, aServer.Settings.Protocol.StartFolder, aLaunch, aError));
  if aServer.Settings.Protocol.IsPsRemoting then
  begin
    lPs := aServer.EffectivePsRemoting;
    lPsOptions := Default(TRdcPsRemotingOptions);
    lPsOptions.Host := aServer.Name;
    lPsOptions.UseSsl := lPs.UseSsl;
    lPsOptions.Port := lPs.Port;
    lPsOptions.Authentication := lPs.Authentication;
    lPsOptions.UserName := RdcExpandUserVariables(lPs.UserName);
    lPsOptions.ConfigurationName := lPs.ConfigurationName;
    lPsOptions.Client := lPs.Client;
    Result := RdcPsRemotingLaunch(lPsOptions, aLaunch, aError);
  end
  else
  begin
    lOptions := SshOptionsFor(aServer);
    Result := RdcSshLaunch(lOptions, aLaunch, aError);
  end;
  if not Result then
    Exit;
  lProvider := RdcRouteProviderOf(aServer, aError);
  if lProvider = nil then
    Exit(False);
  if not SameText(lProvider.Id, cRdcRouteDirect) then
  begin
    // PowerShell remoting stays Direct (Kerberos/NTLM and the HTTPS certificate name do not work through 127.0.0.x
    // without loosening checks; issue #8). SSH goes through a route with a local forward.
    if aServer.Settings.Protocol.IsPsRemoting then
    begin
      aError := Format(_('PowerShell remoting via de route "%s" wordt niet ondersteund: aanmelden en de controle van het servercertificaat werken niet via een lokale doorverbinding. Kies de route Direct.'), [lProvider.Caption]);
      Exit(False);
    end;
    if not lProvider.UsesLocalEndpoint then
    begin
      aError := Format(_('SSH via de route "%s" wordt niet ondersteund; kies Direct of een tunnelroute.'), [lProvider.Caption]);
      Exit(False);
    end;
    if lOptions.JumpHost <> '' then
    begin
      aError := _('Een jump host gaat niet samen met een tunnelroute (ssh zou de jump host buiten de tunnel om benaderen). Haal de jump host weg of kies de route Direct.');
      Exit(False);
    end;
    // The tab starts once the route is ready; the key says it goes through the route.
    aLaunch.Key := lProvider.Id + '|' + aLaunch.Key;
  end;
end;

function TRdcSessionManager.SshOptionsFor(aServer: TRdcServer): TRdcSshOptions;
var
  lSsh: TRdcxSshSettings;
begin
  lSsh := aServer.EffectiveSsh;
  Result := Default(TRdcSshOptions);
  Result.Host := aServer.Name;
  Result.Port := lSsh.Port;
  // %USERNAME% etc.: a shared file can say "my own account" (issue #4).
  Result.UserName := RdcExpandUserVariables(lSsh.UserName);
  if Result.UserName = '' then
    Result.UserName := FSshUserName;
  Result.IdentityFile := lSsh.IdentityFile;
  Result.JumpHost := RdcExpandUserVariables(lSsh.JumpHost);
end;

function TRdcSessionManager.TerminalRouteOf(aServer: TRdcServer): TRdcRouteProvider;
var
  lError: string;
begin
  // The route with a local forward an SSH tab goes through; nil = straight to the host.
  Result := RdcRouteProviderOf(aServer, lError);
  if (Result <> nil) and not Result.UsesLocalEndpoint then
    Result := nil;
end;

function TRdcSessionManager.ConnectTerminal(aServer: TRdcServer): Boolean;
var
  lError: string;
  lExisting: TRdcSession;
  lLaunch: TRdcTerminalLaunch;
  lOk: Boolean;
  lOptions: TRdcSshOptions;
  lProvider: TRdcRouteProvider;
  lSession: TRdcTerminalSession;
begin
  lExisting := Find(aServer);
  if (lExisting <> nil) and (lExisting.State <> rssDisconnected) then
    Exit(True);
  // A start command or an administrator shell from the file runs on this PC: only after approval (cancelled = not
  // connected, like a password).
  if aServer.Settings.Protocol.IsShell and ((aServer.Settings.Protocol.StartCommand <> '') or aServer.Settings.Protocol.RunAsAdmin)
    and Assigned(FOnApproveStartCommand) and not FOnApproveStartCommand(aServer) then
    Exit(False);
  // Without a user name ssh.exe would silently use the Windows user name: ask, like PuTTY.
  FSshUserName := '';
  if aServer.Settings.Protocol.IsSsh and (aServer.EffectiveSsh.UserName = '') and Assigned(FOnAskSshUser) and not FOnAskSshUser(aServer, FSshUserName) then
    Exit(False);
  lOk := TerminalLaunchFor(aServer, lLaunch, lError);
  // As administrator: a separate elevated window (UAC), no tab. Already elevated: simply a tab.
  if lOk and aServer.Settings.Protocol.RunAsAdmin and not RdcIsProcessElevated then
  begin
    lOk := StartAdminShell(aServer, lError);
    if lOk or (lError = '') then
      Exit(lOk); // started, or No in the UAC prompt
  end;
  if not lOk then
    lLaunch.Caption := aServer.Caption;
  // A disconnected session of another type or that starts something else: release it, a new one follows.
  if (lExisting <> nil) and not ((lExisting is TRdcTerminalSession) and (TRdcTerminalSession(lExisting).LaunchKey = lLaunch.Key)) then
  begin
    Release(aServer);
    lExisting := nil;
  end;
  lSession := TRdcTerminalSession(lExisting);
  if lSession = nil then
  begin
    lSession := TRdcTerminalSession.Create(FContainer, lLaunch);
    AddSession(aServer, lSession);
  end;
  lProvider := nil;
  if lOk and aServer.Settings.Protocol.IsSsh then
    lProvider := TerminalRouteOf(aServer);
  if lOk and (lProvider <> nil) then
  begin
    lOptions := SshOptionsFor(aServer);
    ConnectViaEndpoint(aServer, lSession, lOptions.Port, lProvider, False, lOptions);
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

function TRdcSessionManager.StartAdminShell(aServer: TRdcServer; out aError: string): Boolean;
var
  lProtocol: TRdcxProtocolSettings;
  lRequest: TRdcAdminShellRequest;
begin
  lProtocol := aServer.Settings.Protocol;
  lRequest.Shell := lProtocol.Shell;
  lRequest.Command := lProtocol.StartCommand;
  lRequest.Folder := '';
  if lProtocol.StartFolder <> '' then
    lRequest.Folder := RdcShellExpandFolder(lProtocol.StartFolder);
  lRequest.Caption := aServer.Caption;
  TRdcLog.Write(aServer.Caption + ': lokale shell als administrator starten (UAC)');
  Result := RdcStartAdminShell(lRequest, GetAncestor(FContainer.Handle, GA_ROOT), aError);
  if not Result and (aError = '') then
    TRdcLog.Write(aServer.Caption + ': UAC-vraag geweigerd');
end;

procedure TRdcSessionManager.AddSession(aServer: TRdcServer; aSession: TRdcSession);
begin
  aSession.Host.Visible := False;
  aSession.Host.OnActivated := HostActivated;
  if Assigned(FOnPlaceHost) then
    FOnPlaceHost(aServer, aSession.Host);
  aSession.Data := aServer;
  aSession.OnLog := SessionLog;
  aSession.OnStateChanged := SessionStateChanged;
  aSession.OnDisplayChanged := SessionDisplayChanged;
  FSessions.Add(aServer, aSession);
end;

function TRdcSessionManager.ConnectRdp(aServer: TRdcServer): Boolean;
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
begin
  Result := False;
  lExisting := Find(aServer);
  if (lExisting <> nil) and (lExisting.State <> rssDisconnected) then
    Exit(True);
  // A disconnected session of another type (the protocol changed): release it, a new one follows.
  if (lExisting <> nil) and not (lExisting is TRdpSession) then
  begin
    Release(aServer);
    lExisting := nil;
  end;
  lSession := TRdpSession(lExisting);

  // Route not usable (unknown route, gateway not found): do not ask a password; the error goes into the tab (below).
  if BuildSettings(aServer, lSettings, lError) then
    lRouteError := ''
  else
    lRouteError := lError;
  lProvider := RdcRouteProviderOf(aServer, lError);
  lUserName := lSettings.UserName;
  lDomain := lSettings.Domain;
  lPassword := '';
  lFromVault := False;
  lAskLater := (lRouteError = '') and lProvider.UsesLocalEndpoint and lProvider.DefersCredentials and FDeferRouteCredentials;
  if (lRouteError = '') and not lAskLater and Assigned(FOnCredentialRequest) and not FOnCredentialRequest(aServer, CredentialContextFor(aServer), lUserName, lDomain, lPassword, lFromVault) then
  begin
    WipeString(lSettings.GatewayPassword);
    Exit;
  end;
  // A password from the vault never goes to a server that is not authenticated without a warning.
  lLevel := TRdcPasswordVault.AuthenticationLevelFor(lSettings.AuthenticationLevel, lFromVault, (lProvider <> nil) and lProvider.UsesLocalEndpoint);
  if lLevel <> lSettings.AuthenticationLevel then
  begin
    TRdcLog.Write(Format('%s: AuthenticationLevel %d -> %d (wachtwoord uit de kluis)', [aServer.Caption, lSettings.AuthenticationLevel, lLevel]));
    lSettings.AuthenticationLevel := lLevel;
  end;
  lSettings.UserName := lUserName;
  lSettings.Domain := lDomain;
  lSettings.Password := lPassword;
  WipeString(lPassword);

  if lSession = nil then
  begin
    lSession := TRdpSession.Create(FContainer);
    AddSession(aServer, lSession);
    TRdcLog.Write(Format('%s: RDP-control %s', [aServer.Caption, lSession.ControlClassName]));
  end;

  lSession.Settings := lSettings;
  WipeString(lSettings.Password);
  WipeString(lSettings.GatewayPassword);
  if lRouteError <> '' then
  begin
    lSession.BeginPrepare('');
    lSession.PrepareFailed(lRouteError);
  end
  else if lProvider.UsesLocalEndpoint then
    ConnectViaEndpoint(aServer, lSession, lSession.Settings.Port, lProvider, lAskLater, Default(TRdcSshOptions))
  else
  begin
    // No route with a local endpoint (any more): clean up an old forward of this session.
    ReleaseEndpoint(lSession);
    lSession.Connect;
  end;
  Result := True;
end;

procedure TRdcSessionManager.Disconnect(aServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    lSession.Disconnect;
end;

procedure TRdcSessionManager.DisconnectAll;
var
  lSession: TRdcSession;
begin
  for lSession in FSessions.Values do
    lSession.Disconnect;
end;

function TRdcSessionManager.Find(aServer: TRdcServer): TRdcSession;
begin
  if (aServer = nil) or not FSessions.TryGetValue(aServer, Result) then
    Result := nil;
end;

function TRdcSessionManager.HasError(aServer: TRdcServer): Boolean;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  Result := (lSession <> nil) and (lSession.State = rssDisconnected) and (lSession.LastError <> '');
end;

function TRdcSessionManager.StateOf(aServer: TRdcServer): TRdcSessionState;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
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

procedure TRdcSessionManager.Release(aServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  if IsDetached(aServer) then
    Reattach(aServer);
  lSession := Find(aServer);
  if lSession = nil then
    Exit;
  FSessions.Remove(aServer);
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

procedure TRdcSessionManager.ShowServers(const aServers: array of TRdcServer; const aRects: array of TRect);

  function IndexOfServer(aServer: TRdcServer): Integer;
  begin
    for Result := 0 to High(aServers) do
      if aServers[Result] = aServer then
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
    if lPair.Value.Host.BoundsRect <> aRects[lIndex] then
      lPair.Value.Host.BoundsRect := aRects[lIndex];
    lPair.Value.Host.Visible := True;
  end;
  for lPair in FSessions do
    if (IndexOfServer(lPair.Key) < 0) and not IsDetached(lPair.Key) then
      lPair.Value.Host.Visible := False;
end;

procedure TRdcSessionManager.Detach(aServer: TRdcServer; aParentWnd: HWND);
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if (lSession = nil) or (aParentWnd = 0) then
    Exit;
  Winapi.Windows.SetParent(lSession.Host.Handle, aParentWnd);
  if not FDetached.Contains(aServer) then
    FDetached.Add(aServer);
  lSession.Host.Visible := True;
end;

procedure TRdcSessionManager.Reattach(aServer: TRdcServer);
var
  lSession: TRdcSession;
begin
  FDetached.Remove(aServer);
  lSession := Find(aServer);
  if lSession = nil then
    Exit;
  lSession.Host.Visible := False;
  Winapi.Windows.SetParent(lSession.Host.Handle, FContainer.Handle);
end;

function TRdcSessionManager.IsDetached(aServer: TRdcServer): Boolean;
begin
  Result := FDetached.Contains(aServer);
end;

procedure TRdcSessionManager.PlaceDetached(aServer: TRdcServer; const aRect: TRect);
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if (lSession <> nil) and IsDetached(aServer) then
    lSession.Host.BoundsRect := aRect;
end;

procedure TRdcSessionManager.SetDesktopScale(aServer: TRdcServer; aPercent: Cardinal);
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    lSession.SetDesktopScale(aPercent);
end;



function TRdcSessionManager.LastDisconnectTextOf(aServer: TRdcServer): string;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    Result := lSession.LastDisconnectText
  else
    Result := '';
end;


function TRdcSessionManager.EndedNormally(aServer: TRdcServer): Boolean;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  Result := (lSession <> nil) and (lSession.State = rssDisconnected) and not lSession.ReconnectPending and (lSession.LastError = '');
end;

function TRdcSessionManager.LastDisconnectReasonOf(aServer: TRdcServer): Integer;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    Result := lSession.LastDisconnectReason
  else
    Result := 0;
end;

function TRdcSessionManager.DesktopScaleOf(aServer: TRdcServer): Integer;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    Result := lSession.DesktopScale
  else
    Result := -1;
end;

function TRdcSessionManager.ControlHandle(aServer: TRdcServer): HWND;
var
  lSession: TRdcSession;
begin
  lSession := Find(aServer);
  if lSession <> nil then
    Result := lSession.InputWindow
  else
    Result := 0;
end;

procedure TRdcSessionManager.HostActivated(aSender: TObject);
var
  lPair: TPair<TRdcServer, TRdcSession>;
begin
  for lPair in FSessions do
    if lPair.Value.Host = aSender then
    begin
      if Assigned(FOnActivated) then
        FOnActivated(Self, lPair.Key);
      Exit;
    end;
end;

procedure TRdcSessionManager.PendingSessionStateChanged(aSender: TObject);
begin
  if TRdcSession(aSender).State = rssDisconnected then
    PostMessage(FMsgWnd, WM_RDCX_FREE_PENDING, 0, 0);
end;

procedure TRdcSessionManager.FreePendingSessions;
var
  lIndex: Integer;
  lSession: TRdcSession;
begin
  for lIndex := FPendingFree.Count - 1 downto 0 do
  begin
    lSession := FPendingFree[lIndex];
    if lSession.State = rssDisconnected then
    begin
      FPendingFree.Delete(lIndex);
      lSession.OnStateChanged := nil;
      lSession.Free;
    end;
  end;
end;

procedure TRdcSessionManager.MsgWndProc(var aMessage: TMessage);
begin
  if aMessage.Msg = WM_RDCX_FREE_PENDING then
    FreePendingSessions
  else
    aMessage.Result := DefWindowProc(FMsgWnd, aMessage.Msg, aMessage.WParam, aMessage.LParam);
end;

procedure TRdcSessionManager.SessionStateChanged(aSender: TObject);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(aSender).Data);
  if lServer = nil then
    Exit;
  TRdcLog.Write(Format('%s: status %s', [lServer.Caption, cRdcSessionStateNames[TRdcSession(aSender).State]]));
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, lServer);
end;

procedure TRdcSessionManager.SessionDisplayChanged(aSender: TObject);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(aSender).Data);
  if (lServer <> nil) and Assigned(FOnDisplayChanged) then
    FOnDisplayChanged(Self, lServer);
end;

procedure TRdcSessionManager.SessionLog(aSender: TObject; const aMessage: string);
var
  lServer: TRdcServer;
begin
  lServer := TRdcServer(TRdcSession(aSender).Data);
  if lServer <> nil then
    TRdcLog.Write(lServer.Caption + ': ' + aMessage)
  else
    TRdcLog.Write(aMessage);
end;

end.
