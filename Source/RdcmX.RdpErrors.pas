unit RdcmX.RdpErrors;

{
  Disconnect reasons of the RDP control that come from the RD Gateway (issue #50), so the tab says the gateway is the
  problem and not the server. The values are 0x3000000 + n, as the RDP client logs them (event 1026); the list comes
  from Microsoft's table of RDP client disconnect codes (TechNet wiki, as reproduced in Velociraptor's
  Windows.EventLogs.RDPClientActivity). ONZEKER: not yet checked against a real gateway; GetErrorDescription of the
  control still gives the detailed text, this only adds where to look.
}

interface

type
  TRdcGatewayErrorKind = (gekNone, gekUnreachable, gekCertificate, gekDenied, gekEnded, gekOther);

/// <summary>Which kind of gateway problem a disconnect reason is; gekNone when it is not a gateway reason.</summary>
function RdcGatewayErrorKind(AReason: Integer): TRdcGatewayErrorKind;
/// <summary>The text for the tab: the gateway, what to check, the control's description and the codes.</summary>
function RdcGatewayErrorText(AKind: TRdcGatewayErrorKind; const AGateway, ADescription: string; AReason, AExtended: Integer): string;

implementation

uses
  System.SysUtils,
  mvr.Core.Lang;

const
  cGatewayBase = $3000000;

function RdcGatewayErrorKind(AReason: Integer): TRdcGatewayErrorKind;
begin
  if (AReason <= cGatewayBase) or (AReason > cGatewayBase + 255) then
    Exit(gekNone);
  case AReason - cGatewayBase of
    9, 10, 12, 13, 15, 34, 74:   // send/receive error, address unreachable, unavailable, low on resources, full, HTTPS blocked
      Result := gekUnreachable;
    3, 5, 6, 7, 40, 42:          // certificate: name mismatch, expired, revoked, untrusted, none configured
      Result := gekCertificate;
    27, 28, 31, 32, 41, 43, 55, 56, 57: // CAP/RAP, restricted, proxy auth, not a trusted gateway, wrong auth method
      Result := gekDenied;
    24, 25:                      // the gateway (administrator) ended the connection
      Result := gekEnded;
    16, 35, 36, 37, 52, 53, 59:  // client/gateway incompatible, cookies, policy exchange
      Result := gekOther;
  else
    Result := gekNone;
  end;
end;

function RdcGatewayErrorText(AKind: TRdcGatewayErrorKind; const AGateway, ADescription: string; AReason, AExtended: Integer): string;
var
  lAdvice: string;
begin
  case AKind of
    gekUnreachable:
      lAdvice := _('De gateway is niet bereikbaar of overbelast: controleer de naam en poort (Bestand > RDP-gateways of het tabblad Route) en of je netwerk HTTPS (poort 443) naar de gateway toelaat.');
    gekCertificate:
      lAdvice := _('Het certificaat van de gateway wordt niet vertrouwd, is verlopen of past niet bij de gatewaynaam. Gebruik de naam die in het certificaat staat, of laat de beheerder het certificaat vervangen.');
    gekDenied:
      lAdvice := _('De gateway laat je niet door: je account of deze server valt niet onder het beleid van de gateway (CAP/RAP), of de aanmeldmethode klopt niet (wachtwoord of smartcard). Vraag de gatewaybeheerder om toegang; soms helpt de volledige servernaam (FQDN) in plaats van de korte naam.');
    gekEnded:
      lAdvice := _('De gateway (of de beheerder ervan) heeft de verbinding beëindigd.');
  else
    lAdvice := _('Controleer de gateway-instellingen, of vraag de gatewaybeheerder.');
  end;
  Result := Format(_('Probleem met de RD Gateway %s, niet met de server.'), [AGateway]) + #13#10#13#10 + lAdvice;
  if ADescription <> '' then
    Result := Result + #13#10#13#10 + ADescription;
  Result := Result + #13#10#13#10 + Format(_('(code %d, uitgebreid %d)'), [AReason, AExtended]);
end;

end.
