unit RdcmX.Tests.TailnetAudit;

(*
  Security check of a Tailscale network (issue #47): judging the bridge's facts, the probe request and the targets of
  a file. The bridge call itself needs a real tailnet and is tested by hand.
*)

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Model, RdcmX.TailnetAudit;

type
  [TestFixture]
  TTailnetAuditTests = class
  private
    function Has(const AFindings: TArray<TRdcAuditFinding>; ALevel: TRdcAuditLevel; const APart: string): Boolean;
  public
    [Test]
    procedure AllowAllIsWarning;
    [Test]
    procedure NoInboundIsOk;
    [Test]
    procedure AnySourceOnSomePortsIsWarning;
    [Test]
    procedure UntaggedNodeIsWarning;
    [Test]
    procedure OpenProbeIsWarningUnlessExpected;
    [Test]
    procedure UnreadableFactsAreUnknown;
    [Test]
    procedure LastFindingIsNoGuarantee;
    [Test]
    procedure RequestHasPortsOnlyWithTargets;
    [Test]
    procedure TargetsAreServersOnThisTailnet;
  end;

implementation

const
  cTagged = '"selfTags":["tag:rdpclient"],"tailnetLock":"on","peers":3,"sharedPeers":[],"exitNodes":[],"subnetRouters":[]';

function TTailnetAuditTests.Has(const AFindings: TArray<TRdcAuditFinding>; ALevel: TRdcAuditLevel; const APart: string): Boolean;
var
  lFinding: TRdcAuditFinding;
begin
  for lFinding in AFindings do
    if (lFinding.Level = ALevel) and lFinding.Text.Contains(APart) then
      Exit(True);
  Result := False;
end;

procedure TTailnetAuditTests.AllowAllIsWarning;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[{"src":["*"],"ports":["0-65535"],"anySource":true,"allPorts":true}],' + cTagged + '}', nil, False);
  Assert.IsTrue(Has(lFindings, alWarning, 'alles toestaan'), RdcAuditReportText(lFindings));
  Assert.IsFalse(Has(lFindings, alOk, 'Geen enkel apparaat'));
end;

procedure TTailnetAuditTests.NoInboundIsOk;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[],' + cTagged + '}', nil, False);
  Assert.IsTrue(Has(lFindings, alOk, 'Geen enkel apparaat'), RdcAuditReportText(lFindings));
  Assert.IsTrue(Has(lFindings, alOk, 'tag:rdpclient'));
  Assert.IsTrue(Has(lFindings, alOk, 'Tailnet Lock staat aan'));
  Assert.IsTrue(Has(lFindings, alInfo, 'niet getest'));
  // Unknown inbound (the bridge could not read the filter) is never reported as OK.
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":false,' + cTagged + '}', nil, False);
  Assert.IsTrue(Has(lFindings, alUnknown, 'toegangsregels'));
  Assert.IsFalse(Has(lFindings, alOk, 'Geen enkel apparaat'));
end;

procedure TTailnetAuditTests.AnySourceOnSomePortsIsWarning;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[{"src":["100.64.0.0/10"],"ports":["22"],"anySource":true,"allPorts":false}],' + cTagged + '}', nil, False);
  Assert.IsTrue(Has(lFindings, alWarning, 'poort 22'), RdcAuditReportText(lFindings));
  // One admin device only: info, not a warning.
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[{"src":["100.101.102.103/32"],"ports":["3389"],"anySource":false,"allPorts":false}],' + cTagged + '}', nil, False);
  Assert.IsTrue(Has(lFindings, alInfo, 'Sommige apparaten'), RdcAuditReportText(lFindings));
  Assert.IsFalse(Has(lFindings, alWarning, 'Elk apparaat'));
end;

procedure TTailnetAuditTests.UntaggedNodeIsWarning;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[],"selfTags":[],"tailnetLock":"off","sharedPeers":["x.other.ts.net"],"exitNodes":["router"],' +
    '"subnetRouters":[{"name":"router","routes":["192.168.1.0/24"]}]}', nil, False);
  Assert.IsTrue(Has(lFindings, alWarning, 'geen tag'), RdcAuditReportText(lFindings));
  Assert.IsTrue(Has(lFindings, alInfo, 'Tailnet Lock staat uit'));
  Assert.IsTrue(Has(lFindings, alInfo, 'x.other.ts.net'));
  Assert.IsTrue(Has(lFindings, alInfo, 'Exit nodes: router'));
  Assert.IsTrue(Has(lFindings, alInfo, '192.168.1.0/24'));
end;

procedure TTailnetAuditTests.OpenProbeIsWarningUnlessExpected;
const
  cProbes = '"probes":[{"target":"srv01","port":445,"open":true},{"target":"srv01","port":22,"open":true},{"target":"srv02","port":445,"open":false},' +
    '{"target":"srv03","error":"not in the tailnet"}]';
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[],' + cTagged + ',' + cProbes + '}', ['srv01:22'], True);
  Assert.IsTrue(Has(lFindings, alWarning, '445 (SMB)'), RdcAuditReportText(lFindings));
  Assert.IsFalse(Has(lFindings, alWarning, '22 (SSH)'), 'the SSH server''s own port is expected');
  Assert.IsTrue(Has(lFindings, alUnknown, 'srv03'));
  // Nothing open: OK for the targets tested.
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[],' + cTagged + ',"probes":[{"target":"srv02","port":445,"open":false}]}', nil, True);
  Assert.IsTrue(Has(lFindings, alOk, 'srv02'), RdcAuditReportText(lFindings));
end;

procedure TTailnetAuditTests.UnreadableFactsAreUnknown;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('not json', nil, False);
  Assert.AreEqual(alUnknown, lFindings[0].Level);
  Assert.IsFalse(Has(lFindings, alOk, ''));
end;

procedure TTailnetAuditTests.LastFindingIsNoGuarantee;
var
  lFindings: TArray<TRdcAuditFinding>;
begin
  lFindings := RdcEvaluateTailnetFacts('{"inboundKnown":true,"inbound":[],' + cTagged + '}', nil, False);
  Assert.IsTrue(lFindings[High(lFindings)].Text.Contains('geen garantie'));
  Assert.Contains(RdcAuditReportText(lFindings), RdcAuditLevelText(alOk) + ': ');
end;

procedure TTailnetAuditTests.RequestHasPortsOnlyWithTargets;
begin
  Assert.AreEqual('{"targets":[],"ports":[]}', RdcTailnetAuditRequest(nil));
  Assert.AreEqual('{"targets":["srv01"],"ports":[22,135,445,5985,5986]}', RdcTailnetAuditRequest(['srv01']));
end;

procedure TTailnetAuditTests.TargetsAreServersOnThisTailnet;
var
  lExpected: TArray<string>;
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
  lTargets: TArray<string>;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Tailnet')));
    lGroup.Settings.Route.Inherit := False;
    lGroup.Settings.Route.RouteId := cRdcRouteTailscale;
    lGroup.Settings.Route.TailnetId := 'net1';
    lGroup.Add(TRdcServer.Create('SRV01'));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv02.contoso.com')));
    lServer.Settings.Route.Inherit := False;
    lServer.Settings.Route.RouteId := cRdcRouteTailscale;
    lServer.Settings.Route.TailnetId := 'net1';
    lServer.Settings.Route.TailnetHost := 'srv02';
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('web01')));
    lServer.Settings.Protocol.Inherit := False;
    lServer.Settings.Protocol.Protocol := cRdcProtocolSsh;
    lGroup.Add(TRdcServer.Create('srv01')); // duplicate host
    lFile.Add(TRdcServer.Create('direct01')); // route Direct
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('other01')));
    lServer.Settings.Route.Inherit := False;
    lServer.Settings.Route.RouteId := cRdcRouteTailscale;
    lServer.Settings.Route.TailnetId := 'net2';
    RdcTailnetAuditTargets(lFile, 'net1', lTargets, lExpected);
    Assert.AreEqual('srv01,srv02,web01', string.Join(',', lTargets));
    Assert.AreEqual('web01:22', string.Join(',', lExpected));
    RdcTailnetAuditTargets(lFile, '', lTargets, lExpected);
    Assert.AreEqual(0, Integer(Length(lTargets)));
  finally
    lFile.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTailnetAuditTests);

end.
