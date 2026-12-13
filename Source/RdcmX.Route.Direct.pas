unit RdcmX.Route.Direct;

{
  Route Direct (the default): connect to the server by its own name, optionally through the RD Gateway from the
  RDCMan gatewaySettings in the .rdg. That gateway's password is never passed: Windows asks for it when needed.
}

interface

implementation

uses
  System.SysUtils,
  mvr.Core.Lang,
  RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session, RdcmX.Routes;

type
  TRdcDirectRouteProvider = class(TRdcRouteProvider)
  public
    function Id: string; override;
    function Caption: string; override;
    function SortOrder: Integer; override;
    function ReachesTargetDirectly: Boolean; override;
    procedure DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields); override;
    function CredentialContext(AServer: TRdcServer): TRdcCredentialContext; override;
    function ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean; override;
  end;

const
  // GatewayCredsSource of the control: 0 = password (NTLM), 1 = smart card, 4 = choose later.
  cGatewayCredsSource: array[TRdcGatewayLogonMethod] of Cardinal = (0, 1, 4);

function TRdcDirectRouteProvider.Id: string;
begin
  Result := cRdcRouteDirect;
end;

function TRdcDirectRouteProvider.Caption: string;
begin
  Result := _('Direct (eventueel via de gateway hieronder)');
end;

function TRdcDirectRouteProvider.SortOrder: Integer;
begin
  Result := 0;
end;

function TRdcDirectRouteProvider.ReachesTargetDirectly: Boolean;
begin
  Result := True;
end;

procedure TRdcDirectRouteProvider.DescribeFields(AFile: TRdcFile; const AFields: IRdcRouteFields);
begin
  // RDCMan gateway (gatewaySettings in the .rdg).
  AFields.UseSection(TRdcGatewaySettings);
  AFields.AddCheck('enabled', _('Gateway gebruiken (RDCMan-instelling, bij Direct)'),
    _('RDCMan-gatewayinstelling (staat in de .rdg): bij route Direct via deze gateway verbinden.'));
  AFields.AddText('hostName', _('Gatewayserver'), _('Naam van de RD Gateway-server, bijv. rdg.voorbeeld.nl.'));
  AFields.AddChoice('logonMethod', _('Aanmeldmethode'), cRdcGatewayLogonMethodNames, [_('Wachtwoord vragen (NTLM)'), _('Smartcard'), _('Later kiezen')],
    _('Hoe je je bij de gateway aanmeldt: wachtwoord (NTLM), smartcard, of later kiezen.'));
  AFields.AddCheck('localBypass', _('Gateway overslaan voor lokale adressen'), _('Servers in het lokale netwerk rechtstreeks benaderen, niet via de gateway.'));
  AFields.AddCheck('credSharing', _('Zelfde aanmeldgegevens gebruiken als voor de server'),
    _('Voor de gateway dezelfde gebruikersnaam en hetzelfde wachtwoord gebruiken als voor de server.'));
  AFields.AddText('userName', _('Gebruikersnaam gateway'), _('Gebruikersnaam voor de gateway (als de aanmeldgegevens niet gedeeld worden).'));
  AFields.AddText('domain', _('Domein gateway'), _('Domein van de gateway-gebruiker.'));
  AFields.AddHint(_('Deze gateway staat in de .rdg (RDCMan kan hem ook gebruiken); het wachtwoord wordt niet opgeslagen. Een gateway uit de lijst (route "Via RDP-gateway") kan dat wel, in de wachtwoordkluis.'));
end;

function TRdcDirectRouteProvider.CredentialContext(AServer: TRdcServer): TRdcCredentialContext;
var
  lGateway: TRdcGatewaySettings;
begin
  Result := RdcDirectCredentialContext(AServer);
  // gatewaySettings from the .rdg (as in ApplyRdpSettings): an enabled gateway is in the path.
  lGateway := AServer.EffectiveGateway;
  if lGateway.Enabled and (Trim(lGateway.HostName) <> '') then
    RdcAddGatewayHost(Result, AServer, Trim(lGateway.HostName));
end;

function TRdcDirectRouteProvider.ApplyRdpSettings(AServer: TRdcServer; var ASettings: TRdpConnectionSettings; const ASecrets: IRdcSecretAccess; out AError: string): Boolean;
var
  lGateway: TRdcGatewaySettings;
begin
  AError := '';
  // The gatewaySettings from the .rdg (RDCMan compatible), as always.
  lGateway := AServer.EffectiveGateway;
  ASettings.GatewayEnabled := lGateway.Enabled and (Trim(lGateway.HostName) <> '');
  ASettings.GatewayHostName := Trim(lGateway.HostName);
  ASettings.GatewayBypassLocal := lGateway.LocalBypass;
  ASettings.GatewayCredSharing := lGateway.CredSharing;
  ASettings.GatewayCredsSource := cGatewayCredsSource[lGateway.LogonMethod];
  ASettings.GatewayUserName := RdcExpandUserVariables(lGateway.UserName);
  ASettings.GatewayDomain := RdcExpandUserVariables(lGateway.Domain);
  Result := True;
end;

initialization
  TRdcRouteRegistry.Register(TRdcDirectRouteProvider.Create);

end.
