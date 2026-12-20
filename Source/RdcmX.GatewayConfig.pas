unit RdcmX.GatewayConfig;

{
  What a connection through an RD Gateway sends to the RDP control (issue #50), without the control itself so the
  rules can be tested:
  - Route Direct: the gatewaySettings of the .rdg (RDCMan compatible). No gateway password is passed: Windows asks.
  - Route Gateway: a definition from the file's list. With "own credentials" the password comes from the vault, bound
    to the gateway's id and host:port.
  - A smart-card gateway never gets the server's credentials (no credential sharing, no password).
  - "Automatically detect" is not offered: with the profile usage method "default" the control follows the gateway
    policy of this PC and may connect directly, and a route that names a gateway must never silently skip it. Old
    definitions with that value connect through the gateway (Always).
}

interface

uses
  RdcmX.Credentials, RdcmX.Model;

const
  // GatewayCredsSource of the control: 0 = password (NTLM), 1 = smart card, 4 = choose later.
  cRdcGatewayCredsSource: array[TRdcGatewayLogonMethod] of Cardinal = (0, 1, 4);
  cRdcGatewayCredsSmartCard = 1;

type
  TRdcGatewayConnect = record
    Enabled: Boolean;
    /// <summary>host or host:port.</summary>
    HostName: string;
    /// <summary>Not through the gateway for local addresses (TSC_PROXY_MODE_DETECT).</summary>
    BypassLocal: Boolean;
    CredSharing: Boolean;
    CredsSource: Cardinal;
    UserName: string;
    Domain: string;
    /// <summary>Only for route Gateway with own credentials, from the vault. Wipe after use.</summary>
    Password: string;
    procedure Wipe;
  end;

/// <summary>The .rdg gatewaySettings of AServer (route Direct).</summary>
function RdcGatewayFromRdg(AServer: TRdcServer): TRdcGatewayConnect;
/// <summary>A gateway definition (route Gateway); ASecrets may be nil (then Windows asks for a separate password).</summary>
function RdcGatewayFromDef(AGateway: TRdcGatewayDef; const ASecrets: IRdcSecretAccess): TRdcGatewayConnect;

implementation

uses
  System.SysUtils,
  mvr.Core.Lang;

procedure TRdcGatewayConnect.Wipe;
begin
  WipeString(Password);
  Password := '';
end;

procedure NeverShareWithSmartCard(var AConnect: TRdcGatewayConnect);
begin
  // A smart-card gateway authenticates with the card: the server's password must not go to it.
  if AConnect.CredsSource = cRdcGatewayCredsSmartCard then
  begin
    AConnect.CredSharing := False;
    AConnect.Wipe;
  end;
end;

function RdcGatewayFromRdg(AServer: TRdcServer): TRdcGatewayConnect;
var
  lGateway: TRdcGatewaySettings;
begin
  Result := Default(TRdcGatewayConnect);
  lGateway := AServer.EffectiveGateway;
  Result.Enabled := lGateway.Enabled and (Trim(lGateway.HostName) <> '');
  if not Result.Enabled then
    Exit;
  Result.HostName := Trim(lGateway.HostName);
  Result.BypassLocal := lGateway.LocalBypass;
  Result.CredSharing := lGateway.CredSharing;
  Result.CredsSource := cRdcGatewayCredsSource[lGateway.LogonMethod];
  Result.UserName := RdcExpandUserVariables(lGateway.UserName);
  Result.Domain := RdcExpandUserVariables(lGateway.Domain);
  NeverShareWithSmartCard(Result);
end;

function RdcGatewayFromDef(AGateway: TRdcGatewayDef; const ASecrets: IRdcSecretAccess): TRdcGatewayConnect;
var
  lPassword: string;
  lTarget: string;
begin
  Result := Default(TRdcGatewayConnect);
  if (AGateway = nil) or (Trim(AGateway.HostName) = '') then
    Exit;
  Result.Enabled := True;
  Result.HostName := AGateway.Address;
  Result.BypassLocal := AGateway.Usage = guBypassLocal;
  Result.CredsSource := cRdcGatewayCredsSource[AGateway.AuthMethod];
  case AGateway.CredsMode of
    gcmSession:
      Result.CredSharing := True;
    gcmSeparate:
      begin
        Result.UserName := RdcExpandUserVariables(AGateway.UserName);
        Result.Domain := RdcExpandUserVariables(AGateway.Domain);
        // Without a stored password (or when the vault stays locked) Windows asks for it itself. The password is bound
        // to id and host:port: a file that changed the host does not get it.
        lTarget := TRdcPasswordVault.GatewayTarget(AGateway.Id, AGateway.Address);
        if (ASecrets <> nil) and ASecrets.HasSecret(lTarget) and ASecrets.LoadSecret(lTarget, Format(_('Gateway "%s" gebruikt een wachtwoord uit de wachtwoordkluis.'), [AGateway.Name]), lPassword) then
        try
          Result.Password := lPassword;
        finally
          WipeString(lPassword);
        end;
      end;
    gcmAsk:
      Result.CredSharing := False;
    gcmSmartCard:
      Result.CredsSource := cRdcGatewayCredsSmartCard;
  end;
  NeverShareWithSmartCard(Result);
end;

end.
