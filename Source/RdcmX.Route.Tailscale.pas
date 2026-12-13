unit RdcmX.Route.Tailscale;

{
  Route Tailscale: RDCManagerX joins a tailnet itself (tsbridge.dll, RdcmX.Tailscale) and the session connects to a
  local forward (127.0.0.2:<port>) to the target in the tailnet.

  - One endpoint per session: the network (refcounted in TRdcTailnetManager) and the forward. It lives until the
    session is released, so "Opnieuw verbinden" and auto-reconnect reuse the forward.
  - The credentials are asked once the target is resolved (DefersCredentials): the vault approval is bound to the
    tailnet (control URL + MagicDNS suffix) and the device's MagicDNS name, not to the host string from the file.
  - Manager and OnOptions are set by the main form (the manager is shared with the Tailscale networks dialog; the
    opt-ins live in settings.json, never in the file).
}

interface

uses
  RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes, RdcmX.Tailscale;

type
  /// <summary>The client-side opt-ins of a tailnet (see TRdcTailnetConfig.MatchHostName/AllowShared).</summary>
  TRdcTailnetOptionsEvent = procedure(ADef: TRdcTailnetDef; out AMatchHostName, AAllowShared: Boolean) of object;

  TRdcTailscaleRouteProvider = class(TRdcRouteProvider)
  private
    FManager: TRdcTailnetManager;
    FOnOptions: TRdcTailnetOptionsEvent;
    function FindDef(AServer: TRdcServer): TRdcTailnetDef;
    function TargetHost(AServer: TRdcServer): string;
  public
    function Id: string; override;
    function Caption: string; override;
    function SortOrder: Integer; override;
    function UsesLocalEndpoint: Boolean; override;
    function DefersCredentials: Boolean; override;
    procedure DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields); override;
    function CredentialContext(AServer: TRdcServer): TRdcCredentialContext; override;
    function ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean; override;
    function EndpointKey(AServer: TRdcServer; APort: Integer; out AKey, AError: string): Boolean; override;
    function CreateEndpoint(AServer: TRdcServer; APort: Integer; const ASecrets: IRdcSecretAccess; out AError: string): TRdcRouteEndpoint; override;
    /// <summary>Of the main form; must outlive every session. nil = route not available.</summary>
    property Manager: TRdcTailnetManager read FManager write FManager;
    property OnOptions: TRdcTailnetOptionsEvent read FOnOptions write FOnOptions;
  end;

/// <summary>The registered Tailscale route (for the main form's wiring).</summary>
function RdcTailscaleRoute: TRdcTailscaleRouteProvider;

implementation

uses
  System.SysUtils,
  mvr.Core.CallbackGuard,
  mvr.Core.Lang,
  RdcmX.Log;

type
  TRdcTailnetEndpoint = class(TRdcRouteEndpoint)
  private
    FManager: TRdcTailnetManager;
    FConfig: TRdcTailnetConfig;
    FTailnetId: string;
    FTailnetName: string;
    FControlUrl: string;
    FTarget: string;
    FResolved: TRdcResolvedTarget;
    FGuard: ICallbackGuard;
    FAcquired: Boolean;
    procedure NetworkReady(ASuccess: Boolean; const AStartError: string; const ADone: TRdcEndpointDone);
  public
    destructor Destroy; override;
    procedure Open(const ADone: TRdcEndpointDone); override;
    function IsAlive: Boolean; override;
    function Revalidate(out AError: string): Boolean; override;
    function CredentialContext: TRdcCredentialContext; override;
    function OpeningText: string; override;
    function StatusName(const ADisplayName: string): string; override;
    function PendingLoginUrl: string; override;
    function LoginStatusText(const AUrl: string): string; override;
    function AllowProcess(APid: Cardinal; out AError: string): Boolean; override;
  end;

var
  GProvider: TRdcTailscaleRouteProvider;

function RdcTailscaleRoute: TRdcTailscaleRouteProvider;
begin
  Result := GProvider;
end;

{ TRdcTailnetEndpoint }

destructor TRdcTailnetEndpoint.Destroy;
begin
  if FGuard <> nil then
    FGuard.Invalidate;
  FConfig.Wipe;
  if FAcquired and (FManager <> nil) then
  begin
    if FPort > 0 then
      FManager.RemoveForward(FTailnetId, FPort);
    // Last user: the network closes (a start in progress is aborted).
    FManager.Release(FTailnetId);
  end;
  inherited Destroy;
end;

procedure TRdcTailnetEndpoint.Open(const ADone: TRdcEndpointDone);
var
  lGuard: ICallbackGuard;
  lSelf: TRdcTailnetEndpoint;
begin
  FGuard := NewCallbackGuard;
  lGuard := FGuard;
  lSelf := Self;
  FAcquired := True;
  // Acquire wipes FConfig (secrets); the result comes through the message queue.
  FManager.Acquire(FConfig,
    procedure(ASuccess: Boolean; const AStartError: string)
    begin
      if lGuard.IsValid then
        lSelf.NetworkReady(ASuccess, AStartError, ADone);
    end);
end;

procedure TRdcTailnetEndpoint.NetworkReady(ASuccess: Boolean; const AStartError: string; const ADone: TRdcEndpointDone);
var
  lError: string;
begin
  if not ASuccess then
  begin
    ADone(False, Format(_('Het Tailscale-netwerk "%s" kon niet worden gestart: %s'), [FTailnetName, AStartError]));
    Exit;
  end;
  // Target offline or not in the tailnet: a clear message now, instead of a general RDP error later.
  if not FManager.CheckTarget(FTailnetId, FTarget, lError, FResolved) then
  begin
    ADone(False, lError);
    Exit;
  end;
  try
    // Port 0: the operating system picks a free port; the bridge returns it.
    FPort := FManager.AddForward(FTailnetId, FLocalAddress + ':0', FTarget);
  except
    on E: Exception do
    begin
      ADone(False, E.Message);
      Exit;
    end;
  end;
  TRdcLog.Write(Format('Tailscale-forward %s:%d -> %s = %s', [FLocalAddress, FPort, FTarget, FResolved.Text]));
  ADone(True, '');
end;

function TRdcTailnetEndpoint.IsAlive: Boolean;
begin
  Result := FManager.IsRunning(FTailnetId);
end;

function TRdcTailnetEndpoint.Revalidate(out AError: string): Boolean;
begin
  Result := FManager.CheckTarget(FTailnetId, FTarget, AError, FResolved);
  if Result then
    TRdcLog.Write(Format('Via Tailscale "%s", bestaande forward %s:%d -> %s = %s', [FTailnetName, FLocalAddress, FPort, FTarget, FResolved.Text]));
end;

function TRdcTailnetEndpoint.CredentialContext: TRdcCredentialContext;
begin
  Result.HostText := FResolved.Text;
  // Without MagicDNS suffix or device name there is nothing stable to bind to (a 100.x address alone also exists in
  // other tailnets): no vault host, so a remembered password is not released and the user types it.
  if (FResolved.TailnetSuffix <> '') and (FResolved.Name <> '') then
    Result.Hosts := [TRdcHostRef.Create(TRdcPasswordVault.TailnetHostKey(FControlUrl, FResolved.TailnetSuffix, FResolved.Name),
      Format(_('%s (via Tailscale-netwerk "%s")'), [FResolved.Text, FTailnetName]))]
  else
    Result.Hosts := [];
end;

function TRdcTailnetEndpoint.OpeningText: string;
begin
  Result := Format(_('Verbinden met Tailscale-netwerk "%s"...'), [FTailnetName]);
end;

function TRdcTailnetEndpoint.StatusName(const ADisplayName: string): string;
begin
  // The status shows which device the tailnet picked: "Verbinden met srv01 via Tailscale: srv01.tail1234.ts.net
  // (100.64.0.10)...".
  if FResolved.Text = '' then
    Result := ''
  else
    Result := Format(_('%s via Tailscale: %s'), [ADisplayName, FResolved.Text]);
end;

function TRdcTailnetEndpoint.PendingLoginUrl: string;
var
  lStatus: TRdcTailnetStatus;
begin
  Result := '';
  if FManager.TryStatus(FTailnetId, lStatus) then
    Result := lStatus.AuthUrl;
end;

function TRdcTailnetEndpoint.LoginStatusText(const AUrl: string): string;
begin
  Result := Format(_('Inloggen bij Tailscale-netwerk "%s": de login-pagina is in de browser geopend.'#13#10#13#10'%s'), [FTailnetName, AUrl]);
end;

function TRdcTailnetEndpoint.AllowProcess(APid: Cardinal; out AError: string): Boolean;
begin
  Result := (FPort > 0) and FManager.AllowPid(FTailnetId, FPort, APid, AError);
end;

{ TRdcTailscaleRouteProvider }

function TRdcTailscaleRouteProvider.Id: string;
begin
  Result := cRdcRouteTailscale;
end;

function TRdcTailscaleRouteProvider.Caption: string;
begin
  Result := _('Via Tailscale-netwerk');
end;

function TRdcTailscaleRouteProvider.SortOrder: Integer;
begin
  Result := 10;
end;

function TRdcTailscaleRouteProvider.UsesLocalEndpoint: Boolean;
begin
  Result := True;
end;

function TRdcTailscaleRouteProvider.DefersCredentials: Boolean;
begin
  Result := True;
end;

function TRdcTailscaleRouteProvider.FindDef(AServer: TRdcServer): TRdcTailnetDef;
begin
  Result := nil;
  if AServer.RdcFile <> nil then
    Result := AServer.RdcFile.FindTailnet(AServer.EffectiveRoute.TailnetId);
end;

function TRdcTailscaleRouteProvider.TargetHost(AServer: TRdcServer): string;
begin
  Result := Trim(AServer.EffectiveRoute.TailnetHost);
  if Result = '' then
    Result := AServer.Name;
end;

procedure TRdcTailscaleRouteProvider.DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lIds: TArray<string>;
  lTailnet: TRdcTailnetDef;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if AFile <> nil then
    for lTailnet in AFile.Tailnets do
    begin
      lIds := lIds + [lTailnet.Id];
      lCaptions := lCaptions + [lTailnet.Name];
    end;
  AFields.AddChoice('tailnetId', _('Tailscale-netwerk'), lIds, lCaptions, _('Het Tailscale-netwerk waarlangs verbonden wordt (beheer via Bestand > Tailscale-netwerken).'));
  AFields.AddText('tailnetHost', _('Adres in het tailnet'),
    _('Naam of adres van de server in het tailnet: de machinenaam uit de Tailscale-console of het 100.x-adres. Leeg = de servernaam.'));
  AFields.AddHint(_('Adres in het tailnet: de machinenaam (MagicDNS) of het 100.x-adres van de server; leeg = de servernaam. Netwerken beheer je via Bestand > Tailscale-netwerken.'));
end;

function TRdcTailscaleRouteProvider.CredentialContext(AServer: TRdcServer): TRdcCredentialContext;
var
  lDef: TRdcTailnetDef;
  lNetworkName: string;
begin
  // The device (and so the vault key) is only known once the network runs and resolved the target: the endpoint
  // gives the context then. Nothing to approve in advance (group connect).
  lDef := FindDef(AServer);
  lNetworkName := AServer.EffectiveRoute.TailnetId;
  if lDef <> nil then
    lNetworkName := lDef.Name;
  Result.HostText := Format(_('%s (via Tailscale-netwerk "%s")'), [TargetHost(AServer), lNetworkName]);
  Result.Hosts := [];
end;

function TRdcTailscaleRouteProvider.ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean;
begin
  AError := '';
  // The gatewaySettings from the .rdg do not apply through Tailscale ("gateway via tailnet" is not built).
  ASettings.GatewayEnabled := False;
  Result := True;
end;

function TRdcTailscaleRouteProvider.EndpointKey(AServer: TRdcServer; APort: Integer; out AKey, AError: string): Boolean;
var
  lDef: TRdcTailnetDef;
  lHost: string;
begin
  AKey := '';
  AError := '';
  lDef := FindDef(AServer);
  if lDef = nil then
  begin
    AError := _('De route "Via Tailscale-netwerk" verwijst naar een netwerk dat niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een netwerk.');
    Exit(False);
  end;
  if (FManager = nil) or not TRdcTsBridge.Available then
  begin
    AError := Format(_('Verbinden via Tailscale is niet beschikbaar: %s'), [TRdcTsBridge.LoadError]);
    Exit(False);
  end;
  lHost := TargetHost(AServer);
  if Pos('@', lHost) > 0 then
  begin
    AError := Format(_('"%s" is een e-mailadres (het Tailscale-account), geen apparaat. Vul in Eigenschappen > Route bij "Adres in het tailnet" de machinenaam in (adminconsole > Machines, bijv. thuis-pc) of het 100.x-adres.'), [lHost]);
    Exit(False);
  end;
  AKey := Id + '|' + LowerCase(lDef.Id) + '|' + LowerCase(RdcTailnetTarget(lHost, APort));
  Result := True;
end;

function TRdcTailscaleRouteProvider.CreateEndpoint(AServer: TRdcServer; APort: Integer; const ASecrets: IRdcSecretAccess; out AError: string): TRdcRouteEndpoint;
var
  lDef: TRdcTailnetDef;
  lEndpoint: TRdcTailnetEndpoint;
  lKey: string;
begin
  Result := nil;
  if not EndpointKey(AServer, APort, lKey, AError) then
    Exit;
  lDef := FindDef(AServer);
  lEndpoint := TRdcTailnetEndpoint.Create(lKey);
  try
    // The config holds secrets: built straight into the endpoint, which wipes it (Acquire or the destructor).
    if not RdcBuildTailnetConfig(lDef, ASecrets, '', lEndpoint.FConfig, AError) then
    begin
      AError := Format(_('Tailscale-netwerk "%s": %s'), [lDef.Name, AError]);
      FreeAndNil(lEndpoint);
      Exit;
    end;
    // Opt-ins from the app settings (not from the file); they apply when the network starts.
    if Assigned(FOnOptions) then
      FOnOptions(lDef, lEndpoint.FConfig.MatchHostName, lEndpoint.FConfig.AllowShared);
    lEndpoint.FManager := FManager;
    lEndpoint.FTailnetId := lDef.Id;
    lEndpoint.FTailnetName := lDef.Name;
    lEndpoint.FControlUrl := lDef.ControlUrl;
    lEndpoint.FLocalAddress := RdcTailnetLocalAddress(lDef);
    lEndpoint.FTarget := RdcTailnetTarget(TargetHost(AServer), APort);
  except
    lEndpoint.Free;
    raise;
  end;
  TRdcLog.Write(Format('%s: via Tailscale "%s" naar %s', [AServer.Caption, lDef.Name, lEndpoint.FTarget]));
  Result := lEndpoint;
end;

initialization
  GProvider := TRdcTailscaleRouteProvider.Create;
  TRdcRouteRegistry.Register(GProvider);

end.
