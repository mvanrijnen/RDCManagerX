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
  TRdcTailnetOptionsEvent = procedure(aDef: TRdcTailnetDef; out aMatchHostName, aAllowShared: Boolean) of object;

  TRdcTailscaleRouteProvider = class(TRdcRouteProvider)
  private
    FManager: TRdcTailnetManager;
    FOnOptions: TRdcTailnetOptionsEvent;
    function FindDef(aServer: TRdcServer): TRdcTailnetDef;
    function TargetHost(aServer: TRdcServer): string;
  public
    function Id: string; override;
    function Caption: string; override;
    function SortOrder: Integer; override;
    function UsesLocalEndpoint: Boolean; override;
    function DefersCredentials: Boolean; override;
    procedure DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields); override;
    function CredentialContext(aServer: TRdcServer): TRdcCredentialContext; override;
    function ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean; override;
    function EndpointKey(aServer: TRdcServer; aPort: Integer; out aKey, aError: string): Boolean; override;
    function CreateEndpoint(aServer: TRdcServer; aPort: Integer; const aSecrets: IRdcSecretAccess; out aError: string): TRdcRouteEndpoint; override;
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
    procedure NetworkReady(aSuccess: Boolean; const aStartError: string; const aDone: TRdcEndpointDone);
  public
    destructor Destroy; override;
    procedure Open(const aDone: TRdcEndpointDone); override;
    function IsAlive: Boolean; override;
    function Revalidate(out aError: string): Boolean; override;
    function CredentialContext: TRdcCredentialContext; override;
    function OpeningText: string; override;
    function StatusName(const aDisplayName: string): string; override;
    function PendingLoginUrl: string; override;
    function LoginStatusText(const aUrl: string): string; override;
    function AllowProcess(aPid: Cardinal; out aError: string): Boolean; override;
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

procedure TRdcTailnetEndpoint.Open(const aDone: TRdcEndpointDone);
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
    procedure(aSuccess: Boolean; const aStartError: string)
    begin
      if lGuard.IsValid then
        lSelf.NetworkReady(aSuccess, aStartError, aDone);
    end);
end;

procedure TRdcTailnetEndpoint.NetworkReady(aSuccess: Boolean; const aStartError: string; const aDone: TRdcEndpointDone);
var
  lError: string;
begin
  if not aSuccess then
  begin
    aDone(False, Format(_('Het Tailscale-netwerk "%s" kon niet worden gestart: %s'), [FTailnetName, aStartError]));
    Exit;
  end;
  // Target offline or not in the tailnet: a clear message now, instead of a general RDP error later.
  if not FManager.CheckTarget(FTailnetId, FTarget, lError, FResolved) then
  begin
    aDone(False, lError);
    Exit;
  end;
  try
    // Port 0: the operating system picks a free port; the bridge returns it.
    FPort := FManager.AddForward(FTailnetId, FLocalAddress + ':0', FTarget);
  except
    on E: Exception do
    begin
      aDone(False, E.Message);
      Exit;
    end;
  end;
  TRdcLog.Write(Format('Tailscale-forward %s:%d -> %s = %s', [FLocalAddress, FPort, FTarget, FResolved.Text]));
  aDone(True, '');
end;

function TRdcTailnetEndpoint.IsAlive: Boolean;
begin
  Result := FManager.IsRunning(FTailnetId);
end;

function TRdcTailnetEndpoint.Revalidate(out aError: string): Boolean;
begin
  Result := FManager.CheckTarget(FTailnetId, FTarget, aError, FResolved);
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

function TRdcTailnetEndpoint.StatusName(const aDisplayName: string): string;
begin
  // The status shows which device the tailnet picked: "Verbinden met srv01 via Tailscale: srv01.tail1234.ts.net
  // (100.64.0.10)...".
  if FResolved.Text = '' then
    Result := ''
  else
    Result := Format(_('%s via Tailscale: %s'), [aDisplayName, FResolved.Text]);
end;

function TRdcTailnetEndpoint.PendingLoginUrl: string;
var
  lStatus: TRdcTailnetStatus;
begin
  Result := '';
  if FManager.TryStatus(FTailnetId, lStatus) then
    Result := lStatus.AuthUrl;
end;

function TRdcTailnetEndpoint.LoginStatusText(const aUrl: string): string;
begin
  Result := Format(_('Inloggen bij Tailscale-netwerk "%s": de login-pagina is in de browser geopend.'#13#10#13#10'%s'), [FTailnetName, aUrl]);
end;

function TRdcTailnetEndpoint.AllowProcess(aPid: Cardinal; out aError: string): Boolean;
begin
  Result := (FPort > 0) and FManager.AllowPid(FTailnetId, FPort, aPid, aError);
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

function TRdcTailscaleRouteProvider.FindDef(aServer: TRdcServer): TRdcTailnetDef;
begin
  Result := nil;
  if aServer.RdcFile <> nil then
    Result := aServer.RdcFile.FindTailnet(aServer.EffectiveRoute.TailnetId);
end;

function TRdcTailscaleRouteProvider.TargetHost(aServer: TRdcServer): string;
begin
  Result := Trim(aServer.EffectiveRoute.TailnetHost);
  if Result = '' then
    Result := aServer.Name;
end;

procedure TRdcTailscaleRouteProvider.DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lIds: TArray<string>;
  lTailnet: TRdcTailnetDef;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if aFile <> nil then
    for lTailnet in aFile.Tailnets do
    begin
      lIds := lIds + [lTailnet.Id];
      lCaptions := lCaptions + [lTailnet.Name];
    end;
  aFields.AddChoice('tailnetId', _('Tailscale-netwerk'), lIds, lCaptions, _('Het Tailscale-netwerk waarlangs verbonden wordt (beheer via Bestand > Tailscale-netwerken).'));
  aFields.AddText('tailnetHost', _('Adres in het tailnet'),
    _('Naam of adres van de server in het tailnet: de machinenaam uit de Tailscale-console of het 100.x-adres. Leeg = de servernaam.'));
  aFields.AddHint(_('Adres in het tailnet: de machinenaam (MagicDNS) of het 100.x-adres van de server; leeg = de servernaam. Netwerken beheer je via Bestand > Tailscale-netwerken.'));
end;

function TRdcTailscaleRouteProvider.CredentialContext(aServer: TRdcServer): TRdcCredentialContext;
var
  lDef: TRdcTailnetDef;
  lNetworkName: string;
begin
  // The device (and so the vault key) is only known once the network runs and resolved the target: the endpoint
  // gives the context then. Nothing to approve in advance (group connect).
  lDef := FindDef(aServer);
  lNetworkName := aServer.EffectiveRoute.TailnetId;
  if lDef <> nil then
    lNetworkName := lDef.Name;
  Result.HostText := Format(_('%s (via Tailscale-netwerk "%s")'), [TargetHost(aServer), lNetworkName]);
  Result.Hosts := [];
end;

function TRdcTailscaleRouteProvider.ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean;
begin
  aError := '';
  // The gatewaySettings from the .rdg do not apply through Tailscale ("gateway via tailnet" is not built).
  aSettings.GatewayEnabled := False;
  Result := True;
end;

function TRdcTailscaleRouteProvider.EndpointKey(aServer: TRdcServer; aPort: Integer; out aKey, aError: string): Boolean;
var
  lDef: TRdcTailnetDef;
  lHost: string;
begin
  aKey := '';
  aError := '';
  lDef := FindDef(aServer);
  if lDef = nil then
  begin
    aError := _('De route "Via Tailscale-netwerk" verwijst naar een netwerk dat niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een netwerk.');
    Exit(False);
  end;
  if (FManager = nil) or not TRdcTsBridge.Available then
  begin
    aError := Format(_('Verbinden via Tailscale is niet beschikbaar: %s'), [TRdcTsBridge.LoadError]);
    Exit(False);
  end;
  lHost := TargetHost(aServer);
  if Pos('@', lHost) > 0 then
  begin
    aError := Format(_('"%s" is een e-mailadres (het Tailscale-account), geen apparaat. Vul in Eigenschappen > Route bij "Adres in het tailnet" de machinenaam in (adminconsole > Machines, bijv. thuis-pc) of het 100.x-adres.'), [lHost]);
    Exit(False);
  end;
  aKey := Id + '|' + LowerCase(lDef.Id) + '|' + LowerCase(RdcTailnetTarget(lHost, aPort));
  Result := True;
end;

function TRdcTailscaleRouteProvider.CreateEndpoint(aServer: TRdcServer; aPort: Integer; const aSecrets: IRdcSecretAccess; out aError: string): TRdcRouteEndpoint;
var
  lDef: TRdcTailnetDef;
  lEndpoint: TRdcTailnetEndpoint;
  lKey: string;
begin
  Result := nil;
  if not EndpointKey(aServer, aPort, lKey, aError) then
    Exit;
  lDef := FindDef(aServer);
  lEndpoint := TRdcTailnetEndpoint.Create(lKey);
  try
    // The config holds secrets: built straight into the endpoint, which wipes it (Acquire or the destructor).
    if not RdcBuildTailnetConfig(lDef, aSecrets, '', lEndpoint.FConfig, aError) then
    begin
      aError := Format(_('Tailscale-netwerk "%s": %s'), [lDef.Name, aError]);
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
    lEndpoint.FTarget := RdcTailnetTarget(TargetHost(aServer), aPort);
  except
    lEndpoint.Free;
    raise;
  end;
  TRdcLog.Write(Format('%s: via Tailscale "%s" naar %s', [aServer.Caption, lDef.Name, lEndpoint.FTarget]));
  Result := lEndpoint;
end;

initialization
  GProvider := TRdcTailscaleRouteProvider.Create;
  TRdcRouteRegistry.Register(GProvider);

end.
