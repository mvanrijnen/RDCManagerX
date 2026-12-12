unit RdcmX.Route.WireGuard;

{
  Route WireGuard (issue #8): RDCManagerX opens a plain WireGuard tunnel itself (tsbridge.dll, wireguard-go with a
  userspace network stack; no driver or admin rights) and the session connects to a local forward (127.0.0.2:<port>)
  to the target inside the tunnel. Works like the Tailscale route:
  - One endpoint per session: the tunnel (refcounted in the shared TRdcTailnetManager, id "wg:<id>") and the forward.
    It lives until the session is released, so a reconnect reuses the forward.
  - The target must lie inside the tunnel's AllowedIPs; a name is resolved only by the DNS server(s) of the tunnel.
  - The credentials are asked once the target is resolved: the vault approval is bound to the tunnel server's public
    key and the target address inside the tunnel.
  - Terminal tabs (SSH) use the same forward: AllowProcess lets the ssh.exe child process in.
}

interface

uses
  RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes, RdcmX.Tailscale;

type
  TRdcWireGuardRouteProvider = class(TRdcRouteProvider)
  private
    FManager: TRdcTailnetManager;
    function FindDef(aServer: TRdcServer): TRdcWireGuardDef;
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
    /// <summary>Of the main form (the same manager as the Tailscale route); must outlive every session.</summary>
    property Manager: TRdcTailnetManager read FManager write FManager;
  end;

/// <summary>The registered WireGuard route (for the main form's wiring).</summary>
function RdcWireGuardRoute: TRdcWireGuardRouteProvider;

implementation

uses
  System.SysUtils,
  mvr.Core.CallbackGuard,
  mvr.Core.Lang,
  RdcmX.Log, RdcmX.WireGuard;

type
  TRdcWireGuardEndpoint = class(TRdcRouteEndpoint)
  private
    FManager: TRdcTailnetManager;
    FConfig: TRdcTailnetConfig;
    FNetId: string;
    FTunnelName: string;
    FServerPublicKey: string;
    FTarget: string;
    FResolved: TRdcResolvedTarget;
    FGuard: ICallbackGuard;
    FAcquired: Boolean;
    procedure TunnelReady(aSuccess: Boolean; const aStartError: string; const aDone: TRdcEndpointDone);
  public
    destructor Destroy; override;
    procedure Open(const aDone: TRdcEndpointDone); override;
    function IsAlive: Boolean; override;
    function Revalidate(out aError: string): Boolean; override;
    function CredentialContext: TRdcCredentialContext; override;
    function OpeningText: string; override;
    function StatusName(const aDisplayName: string): string; override;
    function AllowProcess(aPid: Cardinal; out aError: string): Boolean; override;
  end;

var
  GProvider: TRdcWireGuardRouteProvider;

function RdcWireGuardRoute: TRdcWireGuardRouteProvider;
begin
  Result := GProvider;
end;

{ TRdcWireGuardEndpoint }

destructor TRdcWireGuardEndpoint.Destroy;
begin
  if FGuard <> nil then
    FGuard.Invalidate;
  FConfig.Wipe;
  if FAcquired and (FManager <> nil) then
  begin
    if FPort > 0 then
      FManager.RemoveForward(FNetId, FPort);
    FManager.Release(FNetId);
  end;
  inherited Destroy;
end;

procedure TRdcWireGuardEndpoint.Open(const aDone: TRdcEndpointDone);
var
  lGuard: ICallbackGuard;
  lSelf: TRdcWireGuardEndpoint;
begin
  FGuard := NewCallbackGuard;
  lGuard := FGuard;
  lSelf := Self;
  FAcquired := True;
  // Acquire wipes FConfig (the keys); the result comes through the message queue.
  FManager.Acquire(FConfig,
    procedure(aSuccess: Boolean; const aStartError: string)
    begin
      if lGuard.IsValid then
        lSelf.TunnelReady(aSuccess, aStartError, aDone);
    end);
end;

procedure TRdcWireGuardEndpoint.TunnelReady(aSuccess: Boolean; const aStartError: string; const aDone: TRdcEndpointDone);
var
  lError: string;
begin
  if not aSuccess then
  begin
    aDone(False, Format(_('De WireGuard-tunnel "%s" kon niet worden gestart: %s'), [FTunnelName, aStartError]));
    Exit;
  end;
  if not FManager.CheckTarget(FNetId, FTarget, lError, FResolved) then
  begin
    aDone(False, lError);
    Exit;
  end;
  try
    FPort := FManager.AddForward(FNetId, FLocalAddress + ':0', FTarget);
  except
    on E: Exception do
    begin
      aDone(False, E.Message);
      Exit;
    end;
  end;
  TRdcLog.Write(Format('WireGuard-forward %s:%d -> %s = %s', [FLocalAddress, FPort, FTarget, FResolved.Text]));
  aDone(True, '');
end;

function TRdcWireGuardEndpoint.IsAlive: Boolean;
begin
  Result := FManager.IsRunning(FNetId);
end;

function TRdcWireGuardEndpoint.Revalidate(out aError: string): Boolean;
begin
  Result := FManager.CheckTarget(FNetId, FTarget, aError, FResolved);
  if Result then
    TRdcLog.Write(Format('Via WireGuard "%s", bestaande forward %s:%d -> %s = %s', [FTunnelName, FLocalAddress, FPort, FTarget, FResolved.Text]));
end;

function TRdcWireGuardEndpoint.CredentialContext: TRdcCredentialContext;
begin
  Result.HostText := Format(_('%s (via WireGuard-tunnel "%s")'), [FResolved.Text, FTunnelName]);
  if FResolved.Ip <> '' then
    Result.Hosts := [TRdcHostRef.Create(TRdcPasswordVault.WireGuardHostKey(FServerPublicKey, FResolved.Ip), Result.HostText)]
  else
    Result.Hosts := [];
end;

function TRdcWireGuardEndpoint.OpeningText: string;
begin
  Result := Format(_('Verbinden met WireGuard-tunnel "%s"...'), [FTunnelName]);
end;

function TRdcWireGuardEndpoint.StatusName(const aDisplayName: string): string;
begin
  if FResolved.Text = '' then
    Result := ''
  else
    Result := Format(_('%s via WireGuard: %s'), [aDisplayName, FResolved.Text]);
end;

function TRdcWireGuardEndpoint.AllowProcess(aPid: Cardinal; out aError: string): Boolean;
begin
  Result := (FPort > 0) and FManager.AllowPid(FNetId, FPort, aPid, aError);
end;

{ TRdcWireGuardRouteProvider }

function TRdcWireGuardRouteProvider.Id: string;
begin
  Result := cRdcRouteWireGuard;
end;

function TRdcWireGuardRouteProvider.Caption: string;
begin
  Result := _('Via WireGuard-tunnel');
end;

function TRdcWireGuardRouteProvider.SortOrder: Integer;
begin
  Result := 15;
end;

function TRdcWireGuardRouteProvider.UsesLocalEndpoint: Boolean;
begin
  Result := True;
end;

function TRdcWireGuardRouteProvider.DefersCredentials: Boolean;
begin
  Result := True;
end;

function TRdcWireGuardRouteProvider.FindDef(aServer: TRdcServer): TRdcWireGuardDef;
begin
  Result := nil;
  if aServer.RdcFile <> nil then
    Result := aServer.RdcFile.FindWireGuard(aServer.EffectiveRoute.WireGuardId);
end;

function TRdcWireGuardRouteProvider.TargetHost(aServer: TRdcServer): string;
begin
  Result := Trim(aServer.EffectiveRoute.WireGuardHost);
  if Result = '' then
    Result := aServer.Name;
end;

procedure TRdcWireGuardRouteProvider.DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lDef: TRdcWireGuardDef;
  lIds: TArray<string>;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if aFile <> nil then
    for lDef in aFile.WireGuards do
    begin
      lIds := lIds + [lDef.Id];
      lCaptions := lCaptions + [lDef.Name];
    end;
  aFields.AddChoice('wireguardId', _('WireGuard-tunnel'), lIds, lCaptions, _('De WireGuard-tunnel waarlangs verbonden wordt (beheer via Bestand > WireGuard-tunnels).'));
  aFields.AddText('wireguardHost', _('Adres in de tunnel'),
    _('IP-adres van de server binnen de tunnel (moet binnen AllowedIPs liggen), of een naam als de tunnel een DNS-server heeft. Leeg = de servernaam.'));
  aFields.AddHint(_('Adres in de tunnel: het IP-adres van de server achter de WireGuard-server, of een naam als de tunnel een DNS-server heeft; leeg = de servernaam. Tunnels beheer je via Bestand > WireGuard-tunnels.'));
end;

function TRdcWireGuardRouteProvider.CredentialContext(aServer: TRdcServer): TRdcCredentialContext;
var
  lDef: TRdcWireGuardDef;
  lName: string;
begin
  // The vault key needs the resolved address: the endpoint gives the context once the tunnel runs.
  lDef := FindDef(aServer);
  lName := aServer.EffectiveRoute.WireGuardId;
  if lDef <> nil then
    lName := lDef.Name;
  Result.HostText := Format(_('%s (via WireGuard-tunnel "%s")'), [TargetHost(aServer), lName]);
  Result.Hosts := [];
end;

function TRdcWireGuardRouteProvider.ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean;
begin
  aError := '';
  // The gatewaySettings from the .rdg do not apply through a tunnel.
  aSettings.GatewayEnabled := False;
  Result := True;
end;

function TRdcWireGuardRouteProvider.EndpointKey(aServer: TRdcServer; aPort: Integer; out aKey, aError: string): Boolean;
var
  lDef: TRdcWireGuardDef;
begin
  aKey := '';
  aError := '';
  lDef := FindDef(aServer);
  if lDef = nil then
  begin
    aError := _('De route "Via WireGuard-tunnel" verwijst naar een tunnel die niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een tunnel.');
    Exit(False);
  end;
  if (FManager = nil) or not TRdcTsBridge.Available then
  begin
    aError := Format(_('Verbinden via WireGuard is niet beschikbaar: %s'), [TRdcTsBridge.LoadError]);
    Exit(False);
  end;
  if not TRdcTsBridge.HasWireGuard then
  begin
    aError := Format(_('Verbinden via WireGuard is niet beschikbaar: deze %s is te oud; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
    Exit(False);
  end;
  aKey := Id + '|' + LowerCase(lDef.Id) + '|' + LowerCase(RdcTailnetTarget(TargetHost(aServer), aPort));
  Result := True;
end;

function TRdcWireGuardRouteProvider.CreateEndpoint(aServer: TRdcServer; aPort: Integer; const aSecrets: IRdcSecretAccess; out aError: string): TRdcRouteEndpoint;
var
  lDef: TRdcWireGuardDef;
  lEndpoint: TRdcWireGuardEndpoint;
  lKey: string;
begin
  Result := nil;
  if not EndpointKey(aServer, aPort, lKey, aError) then
    Exit;
  lDef := FindDef(aServer);
  lEndpoint := TRdcWireGuardEndpoint.Create(lKey);
  try
    if not RdcBuildWireGuardConfig(lDef, aSecrets, lEndpoint.FConfig, aError) then
    begin
      aError := Format(_('WireGuard-tunnel "%s": %s'), [lDef.Name, aError]);
      FreeAndNil(lEndpoint);
      Exit;
    end;
    lEndpoint.FManager := FManager;
    lEndpoint.FNetId := RdcWgManagerId(lDef.Id);
    lEndpoint.FTunnelName := lDef.Name;
    lEndpoint.FServerPublicKey := Trim(lDef.ServerPublicKey);
    lEndpoint.FLocalAddress := RdcWgLocalAddress(lDef);
    lEndpoint.FTarget := RdcTailnetTarget(TargetHost(aServer), aPort);
  except
    lEndpoint.Free;
    raise;
  end;
  TRdcLog.Write(Format('%s: via WireGuard "%s" naar %s', [aServer.Caption, lDef.Name, lEndpoint.FTarget]));
  Result := lEndpoint;
end;

initialization
  GProvider := TRdcWireGuardRouteProvider.Create;
  TRdcRouteRegistry.Register(GProvider);

end.
