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
    function FindGateway(aServer: TRdcServer): TRdcGatewayDef;
  public
    function Id: string; override;
    function Caption: string; override;
    function SortOrder: Integer; override;
    procedure DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields); override;
    function CredentialContext(aServer: TRdcServer): TRdcCredentialContext; override;
    function ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean; override;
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

function TRdcGatewayRouteProvider.FindGateway(aServer: TRdcServer): TRdcGatewayDef;
begin
  Result := nil;
  if aServer.RdcFile <> nil then
    Result := aServer.RdcFile.FindGateway(aServer.EffectiveRoute.GatewayId);
end;

procedure TRdcGatewayRouteProvider.DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields);
var
  lCaptions: TArray<string>;
  lGateway: TRdcGatewayDef;
  lIds: TArray<string>;
begin
  lIds := [''];
  lCaptions := [_('(geen)')];
  if aFile <> nil then
    for lGateway in aFile.Gateways do
    begin
      lIds := lIds + [lGateway.Id];
      lCaptions := lCaptions + [lGateway.Name];
    end;
  aFields.AddChoice('gatewayId', _('RDP-gateway'), lIds, lCaptions, _('De RDP-gateway waarlangs verbonden wordt (beheer via Bestand > RDP-gateways).'));
  aFields.AddHint(_('Gateways beheer je via Bestand > RDP-gateways.'));
end;

function TRdcGatewayRouteProvider.CredentialContext(aServer: TRdcServer): TRdcCredentialContext;
var
  lGateway: TRdcGatewayDef;
begin
  Result := RdcDirectCredentialContext(aServer);
  lGateway := FindGateway(aServer);
  if (lGateway <> nil) and (Trim(lGateway.HostName) <> '') then
    RdcAddGatewayHost(Result, aServer, lGateway.Address);
end;

function TRdcGatewayRouteProvider.ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean;
var
  lGateway: TRdcGatewayDef;
  lPassword: string;
  lTarget: string;
begin
  aError := '';
  lGateway := FindGateway(aServer);
  if (lGateway = nil) or (Trim(lGateway.HostName) = '') then
  begin
    aError := _('De route "Via RDP-gateway" verwijst naar een gateway die niet (meer) in dit bestand staat. Kies in Eigenschappen > Route een gateway.');
    Exit(False);
  end;
  aSettings.GatewayEnabled := True;
  aSettings.GatewayHostName := lGateway.Address;
  aSettings.GatewayAutoDetect := lGateway.Usage = guAutoDetect;
  aSettings.GatewayBypassLocal := lGateway.Usage = guBypassLocal;
  aSettings.GatewayCredsSource := cCredsSource[lGateway.AuthMethod];
  aSettings.GatewayUserName := '';
  aSettings.GatewayDomain := '';
  case lGateway.CredsMode of
    gcmSession:
      aSettings.GatewayCredSharing := True;
    gcmSeparate:
      begin
        aSettings.GatewayCredSharing := False;
        aSettings.GatewayUserName := RdcExpandUserVariables(lGateway.UserName);
        aSettings.GatewayDomain := RdcExpandUserVariables(lGateway.Domain);
        // Without a stored password (or when the vault stays locked) Windows asks for it itself. The password is bound
        // to id and host:port: a file that changed the host does not get it.
        lTarget := TRdcPasswordVault.GatewayTarget(lGateway.Id, lGateway.Address);
        if (aSecrets <> nil) and aSecrets.HasSecret(lTarget) and aSecrets.LoadSecret(lTarget, Format(_('Gateway "%s" gebruikt een wachtwoord uit de wachtwoordkluis.'), [lGateway.Name]), lPassword) then
        begin
          aSettings.GatewayPassword := lPassword;
          WipeString(lPassword);
        end;
      end;
    gcmAsk:
      aSettings.GatewayCredSharing := False;
    gcmSmartCard:
      begin
        aSettings.GatewayCredSharing := False;
        aSettings.GatewayCredsSource := cCredsSource[glmSmartCard];
      end;
  end;
  TRdcLog.Write(Format('%s: route via gateway "%s" (%s)', [aServer.Caption, lGateway.Name, lGateway.Address]));
  Result := True;
end;

initialization
  TRdcRouteRegistry.Register(TRdcGatewayRouteProvider.Create);

end.
