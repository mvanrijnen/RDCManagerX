unit RdcmX.Route.SshJump;

{
  Route "Via SSH jump host" (issue #49): the session connects to a local forward (127.0.0.2:<port>) that tsbridge.dll
  tunnels over SSH to the target, as the jump host reaches it (default port 3389). Works like the WireGuard route:
  - One endpoint per session: the SSH connection (refcounted in the shared TRdcTailnetManager, id "ssh:<id>") and the
    forward. It lives until the session is released, so a reconnect reuses the forward; the bridge reconnects the SSH
    connection itself when it was lost (same host key rules).
  - Opening: first the jump host's key (TsSshProbeHostKey, background thread). Known in known_hosts: go on. Unknown:
    the user sees the fingerprint and approves it (default No; OnApproveHostKey); the bridge then adds it to
    known_hosts. Changed: refused, never overridable here.
  - Then the secret (password or key passphrase): from the vault (bound to id + host:port + user), else asked
    (OnAskSecret; "remember" unchecked by default). Agent: no secret.
  - The account password for the RDP server is asked once the target is checked: the vault approval is bound to the
    jump host's key and the target.
  - Terminal tabs (SSH) use the same forward: AllowProcess lets the ssh.exe child process in.
}

interface

uses
  System.Classes, System.Generics.Collections, System.SysUtils,
  RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes, RdcmX.Tailscale;

type
  /// <summary>Approve an unknown host key: True = accept (and add to known_hosts). Main thread; may show a dialog.</summary>
  TRdcSshApproveHostKey = reference to function(const AJumpName, AAddress, AKeyType, AFingerprint: string): Boolean;
  /// <summary>Ask the password or key passphrase of a jump host. False = cancelled. ARemember: store it in the vault.
  /// ACanRemember is False when the vault cannot store secrets.</summary>
  TRdcSshAskSecret = reference to function(const ATitle, APrompt: string; ACanRemember: Boolean; out ASecret: string; out ARemember: Boolean): Boolean;

  TRdcSshJumpRouteProvider = class(TRdcRouteProvider)
  private
    FManager: TRdcTailnetManager;
    // Per jump host connection (manager id): one endpoint at a time asks the host key question and the secret; the
    // others wait and then follow its outcome (a group connect asks once, not once per server).
    FGates: TObjectDictionary<string, TList<TThreadProcedure>>;
    FGateOutcome: TDictionary<string, string>;
    FOnApproveHostKey: TRdcSshApproveHostKey;
    FOnAskSecret: TRdcSshAskSecret;
    function FindDef(AServer: TRdcServer): TRdcSshJumpDef;
    function TargetHost(AServer: TRdcServer): string;
    function GateEnter(const ANetId: string; const AWait: TThreadProcedure): Boolean;
    procedure GateLeave(const ANetId: string);
  public
    destructor Destroy; override;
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
    /// <summary>Of the main form (the same manager as the tunnel routes); must outlive every session.</summary>
    property Manager: TRdcTailnetManager read FManager write FManager;
    property OnApproveHostKey: TRdcSshApproveHostKey read FOnApproveHostKey write FOnApproveHostKey;
    property OnAskSecret: TRdcSshAskSecret read FOnAskSecret write FOnAskSecret;
  end;

/// <summary>The registered SSH jump host route (for the main form's wiring).</summary>
function RdcSshJumpRoute: TRdcSshJumpRouteProvider;

implementation

uses
  mvr.Core.CallbackGuard,
  mvr.Core.Lang,
  RdcmX.Log, RdcmX.SshJump;

type
  TRdcSshJumpEndpoint = class(TRdcRouteEndpoint)
  private
    FProvider: TRdcSshJumpRouteProvider;
    FManager: TRdcTailnetManager;
    FSecrets: IRdcSecretAccess;
    FDef: TRdcSshJumpDef; // copy: the file may change while the endpoint opens
    FConfig: TRdcTailnetConfig;
    FNetId: string;
    FTarget: string;
    FHostKey: string;
    FResolved: TRdcResolvedTarget;
    FGuard: ICallbackGuard;
    FAcquired: Boolean;
    FSecretFromVault: Boolean;
    procedure HostKeyProbed(const AJson, AProbeError: string; AFollower: Boolean; const ADone: TRdcEndpointDone);
    /// <summary>False: not started, ADone was called and this endpoint is gone.</summary>
    function ContinueAfterKey(const AFingerprint: string; const ADone: TRdcEndpointDone): Boolean;
    procedure TargetChecked(ASuccess: Boolean; const AError: string; const AResolved: TRdcResolvedTarget; const ADone: TRdcEndpointDone);
    function ObtainSecret(out AError: string): Boolean;
    procedure ConnectionReady(ASuccess: Boolean; const AStartError: string; const ADone: TRdcEndpointDone);
  public
    destructor Destroy; override;
    procedure Open(const ADone: TRdcEndpointDone); override;
    function IsAlive: Boolean; override;
    function Revalidate(out AError: string): Boolean; override;
    function CredentialContext: TRdcCredentialContext; override;
    function OpeningText: string; override;
    function StatusName(const ADisplayName: string): string; override;
    function AllowProcess(APid: Cardinal; out AError: string): Boolean; override;
  end;

var
  GProvider: TRdcSshJumpRouteProvider;

function RdcSshJumpRoute: TRdcSshJumpRouteProvider;
begin
  Result := GProvider;
end;

{ TRdcSshJumpEndpoint }

destructor TRdcSshJumpEndpoint.Destroy;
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
  FDef.Free;
  inherited Destroy;
end;

procedure TRdcSshJumpEndpoint.Open(const ADone: TRdcEndpointDone);
var
  lConfig: TRdcTailnetConfig;
  lGuard: ICallbackGuard;
  lSelf: TRdcSshJumpEndpoint;
begin
  FGuard := NewCallbackGuard;
  lGuard := FGuard;
  lSelf := Self;
  // The probe only needs host, port and user (no secrets).
  lConfig := Default(TRdcTailnetConfig);
  lConfig.SshHost := FConfig.SshHost;
  lConfig.SshPort := FConfig.SshPort;
  lConfig.SshUser := FConfig.SshUser;
  TThread.CreateAnonymousThread(
    procedure
    var
      lJson: string;
      lProbeError: string;
    begin
      try
        lJson := TRdcTsBridge.SshProbeHostKey(lConfig);
      except
        on E: Exception do
          lProbeError := E.Message;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if lGuard.IsValid then
            lSelf.HostKeyProbed(lJson, lProbeError, False, ADone);
        end);
    end).Start;
end;

procedure TRdcSshJumpEndpoint.HostKeyProbed(const AJson, AProbeError: string; AFollower: Boolean; const ADone: TRdcEndpointDone);
const
  cCancelled = '*';
var
  lGuard: ICallbackGuard;
  lInfo: TRdcSshHostKeyInfo;
  lNetId: string;
  lOutcome: string;
  lProvider: TRdcSshJumpRouteProvider;
  lSelf: TRdcSshJumpEndpoint;
begin
  if AProbeError <> '' then
  begin
    ADone(False, Format(_('SSH-jumphost "%s": %s'), [FDef.Name, AProbeError]));
    Exit;
  end;
  lInfo := TRdcSshHostKeyInfo.FromJson(AJson);
  case lInfo.Status of
    shkError:
      begin
        ADone(False, Format(_('SSH-jumphost "%s": %s'), [FDef.Name, lInfo.Error]));
        Exit;
      end;
    shkChanged:
      begin
        ADone(False, Format(_('De hostsleutel van SSH-jumphost "%s" (%s) is GEWIJZIGD en past niet bij known_hosts (%s). Dat kan een aanval zijn: er is niets verstuurd. Klopt de wijziging (nieuwe server), verwijder dan de oude regel uit %%USERPROFILE%%\.ssh\known_hosts.'), [FDef.Name, FDef.Address, lInfo.Fingerprint]));
        Exit;
      end;
  end;
  // Another endpoint of this connection is asking: wait for it, then follow its answer.
  lGuard := FGuard;
  lSelf := Self;
  // ADone(False) frees this endpoint: from here on only locals after a call that may lead to it (#78).
  lNetId := FNetId;
  lProvider := FProvider;
  if not lProvider.GateEnter(lNetId,
    procedure
    begin
      if lGuard.IsValid then
        lSelf.HostKeyProbed(AJson, AProbeError, True, ADone);
    end) then
    Exit;
  try
    if not AFollower then
      lProvider.FGateOutcome.Remove(lNetId);
    if not lProvider.FGateOutcome.TryGetValue(lNetId, lOutcome) then
      lOutcome := '';
    if lOutcome = cCancelled then
    begin
      ADone(False, Format(_('SSH-jumphost "%s": geannuleerd.'), [FDef.Name]));
      Exit;
    end;
    if lInfo.Status = shkUnknown then
    begin
      // A follower takes the leader's decision on this exact key; another key is asked again.
      if lOutcome = '-' + lInfo.Fingerprint then
      begin
        ADone(False, Format(_('De hostsleutel van SSH-jumphost "%s" is niet goedgekeurd; er is niet verbonden.'), [FDef.Name]));
        Exit;
      end;
      if lOutcome <> '+' + lInfo.Fingerprint then
      begin
        if not Assigned(lProvider.OnApproveHostKey) or not lProvider.OnApproveHostKey(FDef.Name, FDef.Address, lInfo.KeyType, lInfo.Fingerprint) then
        begin
          lProvider.FGateOutcome.AddOrSetValue(lNetId, '-' + lInfo.Fingerprint);
          ADone(False, Format(_('De hostsleutel van SSH-jumphost "%s" is niet goedgekeurd; er is niet verbonden.'), [FDef.Name]));
          Exit;
        end;
        TRdcLog.Write(Format('SSH-jumphost "%s": hostsleutel %s goedgekeurd door de gebruiker', [FDef.Name, lInfo.Fingerprint]));
        lProvider.FGateOutcome.AddOrSetValue(lNetId, '+' + lInfo.Fingerprint);
      end;
      FConfig.SshApprovedHostKey := lInfo.Fingerprint;
    end;
    // No connection started: the secret was cancelled (or not available). The waiting endpoints do not ask again.
    if not ContinueAfterKey(lInfo.Fingerprint, ADone) then
      lProvider.FGateOutcome.AddOrSetValue(lNetId, cCancelled);
  finally
    lProvider.GateLeave(lNetId);
  end;
end;

function TRdcSshJumpEndpoint.ContinueAfterKey(const AFingerprint: string; const ADone: TRdcEndpointDone): Boolean;
var
  lError: string;
  lGuard: ICallbackGuard;
  lSelf: TRdcSshJumpEndpoint;
begin
  FHostKey := AFingerprint;
  // Already connected or connecting for another session: that connection is used, no secret needed.
  if not FManager.IsStartingOrRunning(FNetId) and not ObtainSecret(lError) then
  begin
    ADone(False, lError);
    Exit(False);
  end;
  Result := True;
  lGuard := FGuard;
  lSelf := Self;
  FAcquired := True;
  // Acquire wipes FConfig (the secret); the result comes through the message queue.
  FManager.Acquire(FConfig,
    procedure(ASuccess: Boolean; const AStartError: string)
    begin
      if lGuard.IsValid then
        lSelf.ConnectionReady(ASuccess, AStartError, ADone);
    end);
end;

function TRdcSshJumpEndpoint.ObtainSecret(out AError: string): Boolean;
var
  lPrompt: string;
  lRemember: Boolean;
  lSecret: string;
  lTarget: string;
  lTitle: string;
begin
  AError := '';
  if not RdcSshJumpNeedsSecret(FDef) then
    Exit(True);
  lTarget := RdcSshJumpSecretTarget(FDef);
  try
    if (FSecrets <> nil) and FSecrets.HasSecret(lTarget) and FSecrets.LoadSecret(lTarget, Format(_('SSH-jumphost "%s" gebruikt een wachtwoord uit de wachtwoordkluis.'), [FDef.Name]), lSecret) then
    begin
      RdcSshJumpSetSecret(FDef, FConfig, lSecret);
      FSecretFromVault := True;
      Exit(True);
    end;
    if FDef.AuthMethod = sjaKey then
    begin
      lTitle := Format(_('Wachtwoordzin voor SSH-jumphost "%s"'), [FDef.Name]);
      lPrompt := Format(_('Wachtwoordzin van sleutelbestand %s (voor %s@%s):'), [FDef.KeyFile, FDef.UserName, FDef.Address]);
    end
    else
    begin
      lTitle := Format(_('Wachtwoord voor SSH-jumphost "%s"'), [FDef.Name]);
      lPrompt := Format(_('Wachtwoord van %s@%s:'), [FDef.UserName, FDef.Address]);
    end;
    if not Assigned(FProvider.OnAskSecret) or not FProvider.OnAskSecret(lTitle, lPrompt, (FSecrets <> nil) and FSecrets.CanStoreSecrets, lSecret, lRemember) then
    begin
      AError := Format(_('SSH-jumphost "%s": geannuleerd.'), [FDef.Name]);
      Exit(False);
    end;
    if lRemember and (FSecrets <> nil) and FSecrets.CanStoreSecrets then
      FSecrets.SaveSecret(lTarget, Format('SSH %s@%s', [FDef.UserName, FDef.Address]), lSecret, Format(_('Het wachtwoord voor SSH-jumphost "%s" wordt in de wachtwoordkluis opgeslagen.'), [FDef.Name]));
    RdcSshJumpSetSecret(FDef, FConfig, lSecret);
    Result := True;
  finally
    WipeString(lSecret);
  end;
end;

procedure TRdcSshJumpEndpoint.ConnectionReady(ASuccess: Boolean; const AStartError: string; const ADone: TRdcEndpointDone);
var
  lGuard: ICallbackGuard;
  lSelf: TRdcSshJumpEndpoint;
begin
  if not ASuccess then
  begin
    // A remembered password or passphrase the jump host (or the key file) refused: forget it, so the next connect
    // asks (like a rejected RDP password). The texts come from ssh.go/ppk.go.
    if FSecretFromVault and (FSecrets <> nil) and (AStartError.Contains('geweigerd') or AStartError.Contains('wrong passphrase')) then
    begin
      FSecrets.DeleteSecret(RdcSshJumpSecretTarget(FDef));
      TRdcLog.Write(Format('SSH-jumphost "%s": onthouden wachtwoord geweigerd, vergeten', [FDef.Name]));
    end;
    ADone(False, Format(_('SSH-jumphost "%s": %s'), [FDef.Name, AStartError]));
    Exit;
  end;
  // The check opens a channel through the jump host (up to seconds): not on the main thread.
  lGuard := FGuard;
  lSelf := Self;
  FManager.CheckTargetAsync(FNetId, FTarget,
    procedure(AOk: Boolean; const AError: string; const AResolved: TRdcResolvedTarget)
    begin
      if lGuard.IsValid then
        lSelf.TargetChecked(AOk, AError, AResolved, ADone);
    end);
end;

procedure TRdcSshJumpEndpoint.TargetChecked(ASuccess: Boolean; const AError: string; const AResolved: TRdcResolvedTarget; const ADone: TRdcEndpointDone);
begin
  if not ASuccess then
  begin
    ADone(False, AError);
    Exit;
  end;
  FResolved := AResolved;
  try
    FPort := FManager.AddForward(FNetId, FLocalAddress + ':0', FTarget);
  except
    on E: Exception do
    begin
      ADone(False, E.Message);
      Exit;
    end;
  end;
  TRdcLog.Write(Format('SSH-jumphost-forward %s:%d -> %s via %s', [FLocalAddress, FPort, FTarget, FDef.Address]));
  ADone(True, '');
end;

function TRdcSshJumpEndpoint.IsAlive: Boolean;
begin
  Result := FManager.IsRunning(FNetId);
end;

function TRdcSshJumpEndpoint.Revalidate(out AError: string): Boolean;
begin
  // No new check of the target: that is a round trip through the jump host and this runs on the main thread. The
  // forward itself reports an unreachable target when the session connects.
  AError := '';
  Result := FManager.IsRunning(FNetId);
  if not Result then
    AError := Format(_('SSH-jumphost "%s" is niet verbonden.'), [FDef.Name]);
  if Result then
    TRdcLog.Write(Format('Via SSH-jumphost "%s", bestaande forward %s:%d -> %s', [FDef.Name, FLocalAddress, FPort, FTarget]));
end;

function TRdcSshJumpEndpoint.CredentialContext: TRdcCredentialContext;
begin
  Result.HostText := Format(_('%s (via SSH-jumphost "%s")'), [FTarget, FDef.Name]);
  if FHostKey <> '' then
    Result.Hosts := [TRdcHostRef.Create(TRdcPasswordVault.SshJumpHostKey(FHostKey, FTarget), Result.HostText)]
  else
    Result.Hosts := [];
end;

function TRdcSshJumpEndpoint.OpeningText: string;
begin
  Result := Format(_('Verbinden met SSH-jumphost "%s"...'), [FDef.Name]);
end;

function TRdcSshJumpEndpoint.StatusName(const ADisplayName: string): string;
begin
  Result := Format(_('%s via SSH-jumphost "%s"'), [ADisplayName, FDef.Name]);
end;

function TRdcSshJumpEndpoint.AllowProcess(APid: Cardinal; out AError: string): Boolean;
begin
  Result := (FPort > 0) and FManager.AllowPid(FNetId, FPort, APid, AError);
end;

{ TRdcSshJumpRouteProvider }

function TRdcSshJumpRouteProvider.Id: string;
begin
  Result := cRdcRouteSshJump;
end;

function TRdcSshJumpRouteProvider.Caption: string;
begin
  Result := _('Via SSH-jumphost');
end;

function TRdcSshJumpRouteProvider.SortOrder: Integer;
begin
  Result := 17;
end;

destructor TRdcSshJumpRouteProvider.Destroy;
begin
  FGates.Free;
  FGateOutcome.Free;
  inherited Destroy;
end;

function TRdcSshJumpRouteProvider.GateEnter(const ANetId: string; const AWait: TThreadProcedure): Boolean;
var
  lWaiters: TList<TThreadProcedure>;
begin
  if FGates = nil then
  begin
    FGates := TObjectDictionary<string, TList<TThreadProcedure>>.Create([doOwnsValues]);
    FGateOutcome := TDictionary<string, string>.Create;
  end;
  if FGates.TryGetValue(ANetId, lWaiters) then
  begin
    lWaiters.Add(AWait);
    Exit(False);
  end;
  FGates.Add(ANetId, TList<TThreadProcedure>.Create);
  Result := True;
end;

procedure TRdcSshJumpRouteProvider.GateLeave(const ANetId: string);
var
  lWaiter: TThreadProcedure;
  lWaiters: TArray<TThreadProcedure>;
  lList: TList<TThreadProcedure>;
begin
  if not FGates.TryGetValue(ANetId, lList) then
    Exit;
  lWaiters := lList.ToArray;
  FGates.Remove(ANetId);
  // Through the queue, not nested: the next one may show a dialog of its own.
  for lWaiter in lWaiters do
    TThread.ForceQueue(nil, lWaiter);
end;

function TRdcSshJumpRouteProvider.UsesLocalEndpoint: Boolean;
begin
  Result := True;
end;

function TRdcSshJumpRouteProvider.DefersCredentials: Boolean;
begin
  Result := True;
end;

function TRdcSshJumpRouteProvider.FindDef(AServer: TRdcServer): TRdcSshJumpDef;
begin
  Result := nil;
  if AServer.RdcFile <> nil then
    Result := AServer.RdcFile.FindSshJump(AServer.EffectiveRoute.SshJumpId);
end;

function TRdcSshJumpRouteProvider.TargetHost(AServer: TRdcServer): string;
begin
  Result := Trim(AServer.EffectiveRoute.SshJumpHost);
  if Result = '' then
    Result := AServer.Name;
end;

procedure TRdcSshJumpRouteProvider.DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lDef: TRdcSshJumpDef;
  lIds: TArray<string>;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if AFile <> nil then
    for lDef in AFile.SshJumps do
    begin
      lIds := lIds + [lDef.Id];
      lCaptions := lCaptions + [lDef.Name];
    end;
  AFields.AddChoice('sshJumpId', _('SSH-jumphost'), lIds, lCaptions, _('De SSH-jumphost (bastion) waarlangs verbonden wordt (beheer via Bestand > SSH-jumphosts).'));
  AFields.AddText('sshJumpHost', _('Adres vanaf de jumphost'),
    _('Naam of IP-adres van de server zoals de jumphost hem bereikt (de jumphost zoekt de naam op). Leeg = de servernaam.'));
  AFields.AddHint(_('De verbinding loopt via een SSH-tunnel naar de jumphost, die doorverbindt naar de server (poort van de server, standaard 3389). Jumphosts beheer je via Bestand > SSH-jumphosts.'));
end;

function TRdcSshJumpRouteProvider.CredentialContext(AServer: TRdcServer): TRdcCredentialContext;
var
  lDef: TRdcSshJumpDef;
  lName: string;
begin
  // The vault key needs the jump host's key: the endpoint gives the context once it is checked.
  lDef := FindDef(AServer);
  lName := AServer.EffectiveRoute.SshJumpId;
  if lDef <> nil then
    lName := lDef.Name;
  Result.HostText := Format(_('%s (via SSH-jumphost "%s")'), [TargetHost(AServer), lName]);
  Result.Hosts := [];
end;

function TRdcSshJumpRouteProvider.ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean;
begin
  AError := '';
  // The gatewaySettings from the .rdg do not apply through a tunnel.
  ASettings.GatewayEnabled := False;
  Result := True;
end;

function TRdcSshJumpRouteProvider.EndpointKey(AServer: TRdcServer; APort: Integer; out AKey, AError: string): Boolean;
var
  lDef: TRdcSshJumpDef;
  lHost: string;
begin
  AKey := '';
  AError := '';
  lDef := FindDef(AServer);
  if lDef = nil then
  begin
    AError := _('De route "Via SSH-jumphost" verwijst naar een jumphost die niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een jumphost.');
    Exit(False);
  end;
  if (FManager = nil) or not TRdcTsBridge.Available then
  begin
    AError := Format(_('Verbinden via een SSH-jumphost is niet beschikbaar: %s'), [TRdcTsBridge.LoadError]);
    Exit(False);
  end;
  if not TRdcTsBridge.HasSshJump then
  begin
    AError := Format(_('Verbinden via een SSH-jumphost is niet beschikbaar: deze %s is te oud; bouw hem opnieuw (Tools\build-tsbridge.cmd).'), [cTsBridgeDll]);
    Exit(False);
  end;
  if not RdcSshJumpCheckDef(lDef, AError) then
  begin
    AError := Format(_('SSH-jumphost "%s": %s'), [lDef.Name, AError]);
    Exit(False);
  end;
  lHost := TargetHost(AServer);
  if not RdcSshIsValidTargetHost(lHost) then
  begin
    AError := Format(_('"%s" is geen geldig adres voor de server achter de jumphost.'), [lHost]);
    Exit(False);
  end;
  // With the connection id: a changed jump host definition gets a new endpoint, not the old forward.
  AKey := Id + '|' + RdcSshJumpManagerId(lDef) + '|' + LowerCase(RdcTailnetTarget(lHost, APort));
  Result := True;
end;

function TRdcSshJumpRouteProvider.CreateEndpoint(AServer: TRdcServer; APort: Integer; const ASecrets: IRdcSecretAccess; out AError: string): TRdcRouteEndpoint;
var
  lDef: TRdcSshJumpDef;
  lEndpoint: TRdcSshJumpEndpoint;
  lKey: string;
begin
  Result := nil;
  if not EndpointKey(AServer, APort, lKey, AError) then
    Exit;
  lDef := FindDef(AServer);
  lEndpoint := TRdcSshJumpEndpoint.Create(lKey);
  try
    if not RdcBuildSshJumpConfig(lDef, lEndpoint.FConfig, AError) then
    begin
      AError := Format(_('SSH-jumphost "%s": %s'), [lDef.Name, AError]);
      FreeAndNil(lEndpoint);
      Exit;
    end;
    lEndpoint.FProvider := Self;
    lEndpoint.FManager := FManager;
    lEndpoint.FSecrets := ASecrets;
    lEndpoint.FDef := TRdcSshJumpDef.Create;
    lEndpoint.FDef.Assign(lDef);
    lEndpoint.FNetId := RdcSshJumpManagerId(lDef);
    lEndpoint.FLocalAddress := RdcSshJumpLocalAddress(lDef);
    lEndpoint.FTarget := RdcTailnetTarget(TargetHost(AServer), APort);
  except
    lEndpoint.Free;
    raise;
  end;
  TRdcLog.Write(Format('%s: via SSH-jumphost "%s" (%s) naar %s', [AServer.Caption, lDef.Name, lDef.Address, lEndpoint.FTarget]));
  Result := lEndpoint;
end;

initialization
  GProvider := TRdcSshJumpRouteProvider.Create;
  TRdcRouteRegistry.Register(GProvider);

end.
