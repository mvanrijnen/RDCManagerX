unit RdcmX.TailnetAudit;

(*
  Security check of a Tailscale network (issue #47): judges the facts tsbridge reports (TsNetSecurityCheck, see
  Bridge\tsbridge\secaudit.go) and turns them into findings for the report. No VCL, so the tests cover it.

  What the node can see: the packet filter rules for this node itself (who may connect TO the RDCManagerX node; it
  needs none, and a rule from every device on every port means the tailnet very likely still has the default
  allow-all policy), its tags, tailnet lock, shared-in devices, exit nodes and subnet routers, and optional port
  probes from this node to the file's own targets on this network.

  This finds known mistakes only; it is never a statement that a tailnet is safe. The last finding always says so.

  Facts JSON (from the bridge):
    {"self":"rdpclient-pc.tail1234.ts.net","selfTags":["tag:rdpclient"],"inboundKnown":true,
     "inbound":[{"src":["*"],"ports":["0-65535"],"anySource":true,"allPorts":true}],"tailnetLock":"off",
     "peers":12,"sharedPeers":[],"exitNodes":["router.tail1234.ts.net"],
     "subnetRouters":[{"name":"router.tail1234.ts.net","routes":["192.168.1.0/24"]}],
     "probes":[{"target":"srv01","name":"srv01.tail1234.ts.net","port":445,"open":true}]}
*)

interface

uses
  System.SysUtils,
  RdcmX.Model;

type
  TRdcAuditLevel = (alWarning, alOk, alInfo, alUnknown);

  TRdcAuditFinding = record
    Level: TRdcAuditLevel;
    Text: string;
  end;

const
  /// <summary>Ports probed on the targets: services an RDP client never needs (SSH, RPC, SMB, WinRM).</summary>
  cRdcAuditProbePorts: array[0..4] of Integer = (22, 135, 445, 5985, 5986);
  /// <summary>At most this many targets are probed (the bridge refuses more).</summary>
  cRdcAuditMaxTargets = 16;

/// <summary>The targets on Tailscale network ATailnetId in AFile (address in the tailnet, or the host name), unique,
/// at most cRdcAuditMaxTargets. AExpected gets 'target:port' for ports a server itself uses (an SSH server's port),
/// so a probe that finds them open is no finding.</summary>
procedure RdcTailnetAuditTargets(AFile: TRdcFile; const ATailnetId: string; out ATargets, AExpected: TArray<string>);
/// <summary>Request JSON for TsNetSecurityCheck; no targets = no probes.</summary>
function RdcTailnetAuditRequest(const ATargets: TArray<string>): string;
/// <summary>Findings from the facts JSON; unreadable JSON gives one alUnknown finding. The last finding is always the
/// reminder that this is no guarantee.</summary>
function RdcEvaluateTailnetFacts(const AFactsJson: string; const AExpected: TArray<string>; AProbed: Boolean): TArray<TRdcAuditFinding>;
/// <summary>Caption of a level ("Waarschuwing", "In orde", ...).</summary>
function RdcAuditLevelText(ALevel: TRdcAuditLevel): string;
/// <summary>The findings as plain text (one block per finding), for the report and the clipboard.</summary>
function RdcAuditReportText(const AFindings: TArray<TRdcAuditFinding>): string;

implementation

uses
  System.Generics.Collections,
  System.JSON,
  System.StrUtils,
  mvr.Core.Lang;

function PortName(APort: Integer): string;
begin
  case APort of
    22: Result := 'SSH';
    135: Result := 'RPC';
    445: Result := 'SMB';
    5985: Result := 'WinRM HTTP';
    5986: Result := 'WinRM HTTPS';
  else
    Result := IntToStr(APort);
  end;
end;

procedure RdcTailnetAuditTargets(AFile: TRdcFile; const ATailnetId: string; out ATargets, AExpected: TArray<string>);
var
  lExpected: TList<string>;
  lHost: string;
  lNode: TRdcNode;
  lRoute: TRdcxRouteSettings;
  lServers: TList<TRdcNode>;
  lTargets: TList<string>;
begin
  ATargets := nil;
  AExpected := nil;
  if (AFile = nil) or (ATailnetId = '') then
    Exit;
  lServers := TList<TRdcNode>.Create;
  lTargets := TList<string>.Create;
  lExpected := TList<string>.Create;
  try
    AFile.CollectServers(lServers);
    for lNode in lServers do
    begin
      lRoute := lNode.EffectiveRoute;
      if not SameText(lRoute.RouteId, cRdcRouteTailscale) or not SameText(lRoute.TailnetId, ATailnetId) then
        Continue;
      if lNode.Settings.Protocol.IsShell or lNode.Settings.Protocol.IsPsRemoting then
        Continue; // local shells use no route; PowerShell remoting only Direct
      lHost := LowerCase(Trim(lRoute.TailnetHost));
      if lHost = '' then
        lHost := LowerCase(Trim(lNode.Name));
      if lHost = '' then
        Continue;
      if lNode.Settings.Protocol.IsSsh then
        lExpected.Add(lHost + ':' + IntToStr(lNode.EffectiveSsh.Port));
      if (lTargets.IndexOf(lHost) < 0) and (lTargets.Count < cRdcAuditMaxTargets) then
        lTargets.Add(lHost);
    end;
    ATargets := lTargets.ToArray;
    AExpected := lExpected.ToArray;
  finally
    lExpected.Free;
    lTargets.Free;
    lServers.Free;
  end;
end;

function RdcTailnetAuditRequest(const ATargets: TArray<string>): string;
var
  lObj: TJSONObject;
  lPort: Integer;
  lPorts: TJSONArray;
  lTarget: string;
  lTargets: TJSONArray;
begin
  lObj := TJSONObject.Create;
  try
    lTargets := TJSONArray.Create;
    lObj.AddPair('targets', lTargets);
    lPorts := TJSONArray.Create;
    lObj.AddPair('ports', lPorts);
    if Length(ATargets) > 0 then
    begin
      for lTarget in ATargets do
        lTargets.Add(lTarget);
      for lPort in cRdcAuditProbePorts do
        lPorts.Add(lPort);
    end;
    Result := lObj.ToJSON;
  finally
    lObj.Free;
  end;
end;

function StringsOf(AObj: TJSONObject; const AName: string): TArray<string>;
var
  lArr: TJSONArray;
  lItem: TJSONValue;
begin
  Result := nil;
  if not AObj.TryGetValue<TJSONArray>(AName, lArr) then
    Exit;
  for lItem in lArr do
    if lItem is TJSONString then
      Result := Result + [TJSONString(lItem).Value];
end;

function ShortList(const AItems: TArray<string>; AMax: Integer = 5): string;
begin
  if Length(AItems) <= AMax then
    Result := string.Join(', ', AItems)
  else
    Result := Format(_('%s en nog %d'), [string.Join(', ', Copy(AItems, 0, AMax)), Length(AItems) - AMax]);
end;

procedure Add(var AList: TArray<TRdcAuditFinding>; ALevel: TRdcAuditLevel; const AText: string);
var
  lFinding: TRdcAuditFinding;
begin
  lFinding.Level := ALevel;
  lFinding.Text := AText;
  AList := AList + [lFinding];
end;

procedure EvaluateInbound(AObj: TJSONObject; var AList: TArray<TRdcAuditFinding>);
var
  lAllPortsAny: Boolean;
  lAny: Boolean;
  lAnyPorts: TArray<string>;
  lArr: TJSONArray;
  lItem: TJSONValue;
  lPorts: TArray<string>;
  lRule: TJSONObject;
begin
  if not AObj.GetValue<Boolean>('inboundKnown', False) then
  begin
    Add(AList, alUnknown, _('De toegangsregels voor deze node konden niet worden gelezen.'));
    Exit;
  end;
  lAllPortsAny := False;
  lAny := False;
  lAnyPorts := nil;
  lPorts := nil;
  if AObj.TryGetValue<TJSONArray>('inbound', lArr) then
    for lItem in lArr do
      if lItem is TJSONObject then
      begin
        lRule := TJSONObject(lItem);
        lPorts := lPorts + StringsOf(lRule, 'ports');
        if lRule.GetValue<Boolean>('anySource', False) then
        begin
          lAny := True;
          lAnyPorts := lAnyPorts + StringsOf(lRule, 'ports');
          if lRule.GetValue<Boolean>('allPorts', False) then
            lAllPortsAny := True;
        end;
      end;
  if lAllPortsAny then
    Add(AList, alWarning, _('Elk apparaat in je tailnet mag deze node op elke poort bereiken. Waarschijnlijk staat het standaardbeleid "alles toestaan" nog aan: dan kan elk apparaat ook je doel-pc''s bereiken, op elke poort. Beperk de toegang met een ACL (zie de README).'))
  else if lAny then
    Add(AList, alWarning, Format(_('Elk apparaat in je tailnet mag deze node bereiken op poort %s. RDCManagerX heeft geen inkomende verbindingen nodig; beperk dit in de ACL.'), [ShortList(lAnyPorts)]))
  else if Length(lPorts) > 0 then
    Add(AList, alInfo, Format(_('Sommige apparaten mogen deze node bereiken (poort %s). RDCManagerX heeft geen inkomende verbindingen nodig; haal dit weg als het niet bewust zo is.'), [ShortList(lPorts)]))
  else
    Add(AList, alOk, _('Geen enkel apparaat mag deze node bereiken: de ACL laat geen inkomend verkeer naar RDCManagerX toe. Er staat dus ook geen regel "alles toestaan" die deze node raakt.'));
end;

procedure EvaluateProbes(AObj: TJSONObject; const AExpected: TArray<string>; AProbed: Boolean; var AList: TArray<TRdcAuditFinding>);
var
  lArr: TJSONArray;
  lError: string;
  lItem: TJSONValue;
  lKey: string;
  lOpen: TDictionary<string, string>;
  lOpenCount: Integer;
  lPair: TPair<string, string>;
  lPort: Integer;
  lProbe: TJSONObject;
  lTarget: string;
  lTested: TList<string>;
begin
  if not AProbed then
  begin
    Add(AList, alInfo, _('Poorten op de doel-pc''s zijn niet getest.'));
    Exit;
  end;
  if not AObj.TryGetValue<TJSONArray>('probes', lArr) or (lArr.Count = 0) then
  begin
    Add(AList, alInfo, _('Er zijn geen servers in dit bestand die dit netwerk gebruiken; er zijn geen poorten getest.'));
    Exit;
  end;
  lOpen := TDictionary<string, string>.Create;
  lTested := TList<string>.Create;
  try
    lOpenCount := 0;
    for lItem in lArr do
    begin
      if not (lItem is TJSONObject) then
        Continue;
      lProbe := TJSONObject(lItem);
      lTarget := lProbe.GetValue<string>('target', '');
      lError := lProbe.GetValue<string>('error', '');
      if lError <> '' then
      begin
        Add(AList, alUnknown, Format(_('%s: niet getest (%s).'), [lTarget, lError]));
        Continue;
      end;
      if lTested.IndexOf(lTarget) < 0 then
        lTested.Add(lTarget);
      lPort := lProbe.GetValue<Integer>('port', 0);
      lKey := LowerCase(lTarget) + ':' + IntToStr(lPort);
      if not lProbe.GetValue<Boolean>('open', False) or (IndexStr(lKey, AExpected) >= 0) then
        Continue;
      Inc(lOpenCount);
      if lOpen.ContainsKey(lTarget) then
        lOpen[lTarget] := lOpen[lTarget] + ', ' + Format('%d (%s)', [lPort, PortName(lPort)])
      else
        lOpen.Add(lTarget, Format('%d (%s)', [lPort, PortName(lPort)]));
    end;
    for lPair in lOpen do
      Add(AList, alWarning, Format(_('%s is vanaf deze node bereikbaar op poort %s. De ACL staat meer toe dan RDP; beperk hem tot de poorten die nodig zijn (of zet de dienst uit als niemand hem gebruikt).'), [lPair.Key, lPair.Value]));
    if (lOpenCount = 0) and (lTested.Count > 0) then
      Add(AList, alOk, Format(_('Op %s is vanaf deze node geen van de geteste poorten bereikbaar (SSH, RPC, SMB, WinRM), behalve wat de server zelf gebruikt.'), [ShortList(lTested.ToArray)]));
  finally
    lTested.Free;
    lOpen.Free;
  end;
end;

procedure EvaluateRouters(AObj: TJSONObject; var AList: TArray<TRdcAuditFinding>);
var
  lArr: TJSONArray;
  lItem: TJSONValue;
  lRouters: TArray<string>;
begin
  lRouters := nil;
  if AObj.TryGetValue<TJSONArray>('subnetRouters', lArr) then
    for lItem in lArr do
      if lItem is TJSONObject then
        lRouters := lRouters + [Format('%s (%s)', [TJSONObject(lItem).GetValue<string>('name', ''), string.Join(', ', StringsOf(TJSONObject(lItem), 'routes'))])];
  if Length(lRouters) > 0 then
    Add(AList, alInfo, Format(_('Subnet routers: %s. Een apparaat met toegang tot zo''n router bereikt ook die netwerken; controleer of de ACL dat beperkt.'), [ShortList(lRouters)]));
end;

function RdcEvaluateTailnetFacts(const AFactsJson: string; const AExpected: TArray<string>; AProbed: Boolean): TArray<TRdcAuditFinding>;
var
  lExitNodes: TArray<string>;
  lJson: TJSONValue;
  lLock: string;
  lObj: TJSONObject;
  lShared: TArray<string>;
  lTags: TArray<string>;
begin
  Result := nil;
  lJson := TJSONObject.ParseJSONValue(AFactsJson);
  try
    if not (lJson is TJSONObject) then
      Add(Result, alUnknown, _('Het resultaat van de controle kon niet worden gelezen.'))
    else
    begin
      lObj := TJSONObject(lJson);
      EvaluateInbound(lObj, Result);
      lTags := StringsOf(lObj, 'selfTags');
      if Length(lTags) = 0 then
        Add(Result, alWarning, _('Deze node heeft geen tag: hij krijgt de rechten van de gebruiker die hem aanmeldde. Gebruik een auth key met een tag (bijv. tag:rdpclient), zodat de ACL hem apart kan beperken.'))
      else
        Add(Result, alOk, Format(_('Deze node heeft een tag (%s), dus de ACL kan hem apart beperken.'), [string.Join(', ', lTags)]));
      EvaluateProbes(lObj, AExpected, AProbed, Result);
      lLock := lObj.GetValue<string>('tailnetLock', 'unknown');
      if lLock = 'on' then
        Add(Result, alOk, _('Tailnet Lock staat aan: nieuwe apparaten moeten door een vertrouwd apparaat worden ondertekend.'))
      else if lLock = 'off' then
        Add(Result, alInfo, _('Tailnet Lock staat uit: de control server kan zelf apparaten aan je tailnet toevoegen. Overweeg Tailnet Lock aan te zetten.'))
      else
        Add(Result, alUnknown, _('Of Tailnet Lock aanstaat kon niet worden vastgesteld.'));
      lShared := StringsOf(lObj, 'sharedPeers');
      if Length(lShared) > 0 then
        Add(Result, alInfo, Format(_('Apparaten die vanuit een ander tailnet met je gedeeld zijn: %s. Controleer of dat nog nodig is.'), [ShortList(lShared)]));
      lExitNodes := StringsOf(lObj, 'exitNodes');
      if Length(lExitNodes) > 0 then
        Add(Result, alInfo, Format(_('Exit nodes: %s. RDCManagerX gebruikt ze nooit, maar ze vergroten wat apparaten in je tailnet kunnen bereiken.'), [ShortList(lExitNodes)]));
      EvaluateRouters(lObj, Result);
    end;
  finally
    lJson.Free;
  end;
  Add(Result, alInfo, _('Deze controle vindt alleen bekende fouten die deze node kan zien; ze is geen garantie dat je tailnet veilig is. De ACL voor andere apparaten, MFA, auth keys en apparaatgoedkeuring staan in de adminconsole van Tailscale: controleer die zelf regelmatig (zie de controlelijst in de README).'));
end;

function RdcAuditLevelText(ALevel: TRdcAuditLevel): string;
begin
  case ALevel of
    alWarning: Result := _('Waarschuwing');
    alOk: Result := _('In orde');
    alInfo: Result := _('Info');
  else
    Result := _('Onbekend');
  end;
end;

function RdcAuditReportText(const AFindings: TArray<TRdcAuditFinding>): string;
var
  lBuilder: TStringBuilder;
  lFinding: TRdcAuditFinding;
begin
  lBuilder := TStringBuilder.Create;
  try
    for lFinding in AFindings do
    begin
      if lBuilder.Length > 0 then
        lBuilder.Append(sLineBreak);
      lBuilder.Append(RdcAuditLevelText(lFinding.Level)).Append(': ').Append(lFinding.Text).Append(sLineBreak);
    end;
    Result := lBuilder.ToString;
  finally
    lBuilder.Free;
  end;
end;

end.
