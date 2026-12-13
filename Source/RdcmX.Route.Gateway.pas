unit RdcmX.Route.Gateway;

{
  Route Gateway: through an RD Gateway from the file's list (TRdcFile.Gateways, File > RDP-gateways). With "own
  credentials" the gateway password comes from the vault, bound to the gateway's id and host:port.
  TRdpSession.ApplyGatewaySettings raises when the control does not support gateways, so this route never silently
  connects directly.
}

interface

implementation

uses
  System.SysUtils,
  mvr.Core.Lang,
  RdcmX.Credentials, RdcmX.Log, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes;

type
  TRdcGatewayRouteProvider = class(TRdcRouteProvider)
  private
    function FindGateway(AServer: TRdcServer): TRdcGatewayDef;
  public
    function Id: string; override;
    function Caption: string; override;
    function SortOrder: Integer; override;
    procedure DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields); override;
    function CredentialContext(AServer: TRdcServer): TRdcCredentialContext; override;
    function ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean; override;
  end;

const
  // GatewayCredsSource of the control: 0 = password (NTLM), 1 = smart card, 4 = choose later.
  cCredsSource: array[TRdcGatewayLogonMethod] of Cardinal = (0, 1, 4);

function TRdcGatewayRouteProvider.Id: string;
begin
  Result := cRdcRouteGateway;
end;

function TRdcGatewayRouteProvider.Caption: string;
begin
  Result := _('Via RDP-gateway uit de lijst');
end;

function TRdcGatewayRouteProvider.SortOrder: Integer;
begin
  Result := 20;
end;

function TRdcGatewayRouteProvider.FindGateway(AServer: TRdcServer): TRdcGatewayDef;
begin
  Result := nil;
  if AServer.RdcFile <> nil then
    Result := AServer.RdcFile.FindGateway(AServer.EffectiveRoute.GatewayId);
end;

procedure TRdcGatewayRouteProvider.DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lGateway: TRdcGatewayDef;
  lIds: TArray<string>;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if AFile <> nil then
    for lGateway in AFile.Gateways do
    begin
      lIds := lIds + [lGateway.Id];
      lCaptions := lCaptions + [lGateway.Name];
    end;
  AFields.AddChoice('gatewayId', _('RDP-gateway'), lIds, lCaptions, _('De RDP-gateway waarlangs verbonden wordt (beheer via Bestand > RDP-gateways).'));
  AFields.AddHint(_('Gateways beheer je via Bestand > RDP-gateways.'));
end;

function TRdcGatewayRouteProvider.CredentialContext(AServer: TRdcServer): TRdcCredentialContext;
var
  lGateway: TRdcGatewayDef;
begin
  Result := RdcDirectCredentialContext(AServer);
  lGateway := FindGateway(AServer);
  if (lGateway <> nil) and (Trim(lGateway.HostName) <> '') then
    RdcAddGatewayHost(Result, AServer, lGateway.Address);
end;

function TRdcGatewayRouteProvider.ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean;
var
  lGateway: TRdcGatewayDef;
  lPassword: string;
  lTarget: string;
begin
  AError := '';
  lGateway := FindGateway(AServer);
  if (lGateway = nil) or (Trim(lGateway.HostName) = '') then
  begin
    AError := _('De route "Via RDP-gateway" verwijst naar een gateway die niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een gateway.');
    Exit(False);
  end;
  ASettings.GatewayEnabled := True;
  ASettings.GatewayHostName := lGateway.Address;
  ASettings.GatewayAutoDetect := lGateway.Usage = guAutoDetect;
  ASettings.GatewayBypassLocal := lGateway.Usage = guBypassLocal;
  ASettings.GatewayCredsSource := cCredsSource[lGateway.AuthMethod];
  ASettings.GatewayUserName := '';
  ASettings.GatewayDomain := '';
  case lGateway.CredsMode of
    gcmSession:
      ASettings.GatewayCredSharing := True;
    gcmSeparate:
      begin
        ASettings.GatewayCredSharing := False;
        ASettings.GatewayUserName := RdcExpandUserVariables(lGateway.UserName);
        ASettings.GatewayDomain := RdcExpandUserVariables(lGateway.Domain);
        // Without a stored password (or when the vault stays locked) Windows asks for it itself. The password is bound
        // to id and host:port: a file that changed the host does not get it.
        lTarget := TRdcPasswordVault.GatewayTarget(lGateway.Id, lGateway.Address);
        if (ASecrets <> nil) and ASecrets.HasSecret(lTarget) and ASecrets.LoadSecret(lTarget, Format(_('Gateway "%s" gebruikt een wachtwoord uit de wachtwoordkluis.'), [lGateway.Name]), lPassword) then
        begin
          ASettings.GatewayPassword := lPassword;
          WipeString(lPassword);
        end;
      end;
    gcmAsk:
      ASettings.GatewayCredSharing := False;
    gcmSmartCard:
      begin
        ASettings.GatewayCredSharing := False;
        ASettings.GatewayCredsSource := cCredsSource[glmSmartCard];
      end;
  end;
  TRdcLog.Write(Format('%s: route via gateway "%s" (%s)', [AServer.Caption, lGateway.Name, lGateway.Address]));
  Result := True;
end;

initialization
  TRdcRouteRegistry.Register(TRdcGatewayRouteProvider.Create);

end.
