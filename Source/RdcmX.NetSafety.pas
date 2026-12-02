unit RdcmX.NetSafety;

{
  Small network safety checks shared by the route core and the route providers (no VCL, so the test project can use
  them): loopback addresses for local forwards, and opening login URLs from a route (only https).
}

interface

/// <summary>Local forward address: IPv4 in 127.0.0.0/8 (never 0.0.0.0 or a LAN address).</summary>
function RdcIsValidLoopbackAddress(const aAddress: string): Boolean;
/// <summary>Host part of an URL; aRest = everything after "scheme://". Lower case, up to the first / ? # : or @.</summary>
function RdcUrlHost(const aRest: string): string;
/// <summary>Contains control characters, spaces or characters that have a meaning for the shell or in HTML.</summary>
function RdcHasUnsafeUrlChars(const aText: string): Boolean;
/// <summary>Opens a login URL of a route (for example Tailscale) in the browser, but only an https address without
/// odd characters (a malicious control server could otherwise start a program through ShellExecute). False when
/// refused.</summary>
function RdcOpenAuthUrl(const aUrl: string): Boolean;

implementation

uses
  Winapi.ShellAPI, Winapi.Windows,
  System.SysUtils,
  RdcmX.Log;

function RdcIsValidLoopbackAddress(const aAddress: string): Boolean;
var
  lPart: string;
  lParts: TArray<string>;
  lValue: Integer;
begin
  lParts := aAddress.Split(['.']);
  Result := (Length(lParts) = 4) and (lParts[0] = '127');
  if Result then
    for lPart in lParts do
      if not TryStrToInt(lPart, lValue) or (lValue < 0) or (lValue > 255) or (lPart <> IntToStr(lValue)) then
        Exit(False);
end;

function RdcUrlHost(const aRest: string): string;
var
  lEnd: Integer;
begin
  // No IPv6 notation needed here.
  lEnd := Length(aRest) + 1;
  for var lChar in ['/', '?', '#', ':', '@'] do
    if (Pos(lChar, aRest) > 0) and (Pos(lChar, aRest) < lEnd) then
      lEnd := Pos(lChar, aRest);
  Result := LowerCase(Copy(aRest, 1, lEnd - 1));
end;

function RdcHasUnsafeUrlChars(const aText: string): Boolean;
var
  lChar: Char;
begin
  for lChar in aText do
    if (Ord(lChar) <= 32) or CharInSet(lChar, ['"', '<', '>', '^', '`', '{', '|', '}', '\']) then
      Exit(True);
  Result := False;
end;

function RdcOpenAuthUrl(const aUrl: string): Boolean;
begin
  Result := aUrl.StartsWith('https://', True) and (RdcUrlHost(Copy(aUrl, 9, MaxInt)) <> '') and not RdcHasUnsafeUrlChars(aUrl);
  if Result then
    ShellExecute(0, 'open', PChar(aUrl), nil, nil, SW_SHOWNORMAL)
  else
    TRdcLog.Write('Login-URL geweigerd (geen https-adres).');
end;

end.
