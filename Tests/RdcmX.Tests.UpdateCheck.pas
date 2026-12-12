unit RdcmX.Tests.UpdateCheck;

{
  Tests for the update check as RDCManagerX uses it (mvr.Core.UpdateCheck, mvr.Core.Version from mvrCommon): parsing
  the GitHub answer of this repository and comparing versions yyyy.mm.dd.xxx. No network.
}

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  mvr.Core.UpdateCheck,
  mvr.Core.Version;

type
  [TestFixture]
  TUpdateCheckTests = class
  public
    [Test]
    procedure ParsesTagAndReleasePage;
    [Test]
    procedure ForeignPageUrlIsReplaced;
    [Test]
    procedure InvalidTagsAreRefused;
    [Test]
    procedure VersionsCompareNumerically;
    [Test]
    procedure DownloadMayOnlyEndAtGitHub;
  end;

implementation

const
  cRepo: TGitHubRepo = (Owner: 'mvanrijnen'; Name: 'RDCManagerX');
  cReleasesUrl = 'https://github.com/mvanrijnen/RDCManagerX/releases';

procedure TUpdateCheckTests.ParsesTagAndReleasePage;
var
  lRelease: TReleaseInfo;
begin
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"tag_name":"v2026.11.26.067","html_url":"https://github.com/mvanrijnen/RDCManagerX/releases/tag/v2026.11.26.067","name":"x"}', cRepo, lRelease));
  Assert.AreEqual('2026.11.26.067', lRelease.Version);
  Assert.AreEqual('https://github.com/mvanrijnen/RDCManagerX/releases/tag/v2026.11.26.067', lRelease.PageUrl);
end;

procedure TUpdateCheckTests.ForeignPageUrlIsReplaced;
var
  lRelease: TReleaseInfo;
begin
  // The page from the answer is opened in the browser: only the release page of this repository.
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"tag_name":"v2026.11.26.067","html_url":"https://evil.example/RDCManagerX/releases/tag/v2026.11.26.067"}', cRepo, lRelease));
  Assert.AreEqual(cReleasesUrl + '/latest', lRelease.PageUrl);
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"tag_name":"v2026.11.26.067","html_url":"https://github.com/mvanrijnen/RDCManagerX/releases/tag/v2026.11.26.067/../../x"}', cRepo, lRelease));
  Assert.AreEqual(cReleasesUrl + '/latest', lRelease.PageUrl);
  Assert.IsTrue(TUpdateCheck.ParseRelease('{"tag_name":"v2026.11.26.067"}', cRepo, lRelease));
  Assert.AreEqual(cReleasesUrl + '/latest', lRelease.PageUrl);
end;

procedure TUpdateCheckTests.InvalidTagsAreRefused;
var
  lRelease: TReleaseInfo;
begin
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"tag_name":"v2026.11.26.0x7"}', cRepo, lRelease), 'not numeric');
  Assert.IsFalse(TUpdateCheck.ParseRelease('{"message":"Not Found"}', cRepo, lRelease));
  Assert.IsFalse(TUpdateCheck.ParseRelease('not json', cRepo, lRelease));
  Assert.IsFalse(TUpdateCheck.ParseRelease('[1,2]', cRepo, lRelease));
end;

procedure TUpdateCheckTests.VersionsCompareNumerically;
begin
  Assert.IsTrue(TAppVersion.Compare('2026.11.26.067', '2026.11.26.059') > 0);
  Assert.IsTrue(TAppVersion.Compare('2026.11.26.067', '2026.11.27.001') < 0);
  Assert.IsTrue(TAppVersion.Compare('2026.12.01.001', '2026.11.30.120') > 0);
  Assert.AreEqual(0, TAppVersion.Compare('2026.11.26.067', '2026.11.26.67'));
  Assert.IsTrue(TAppVersion.Compare('2027.01.01.001', '2026.12.31.999') > 0);
  Assert.IsTrue(TAppVersion.IsVersion('2026.11.26.067'));
  Assert.IsFalse(TAppVersion.IsVersion('versie 2026.11.26.067'));
end;

procedure TUpdateCheckTests.DownloadMayOnlyEndAtGitHub;
begin
  // Where GitHub's redirects for the version.json asset may end.
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://github.com/mvanrijnen/RDCManagerX/releases/download/v2026.11.26.074/version.json'));
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://release-assets.githubusercontent.com/github-production-release-asset/1/2?sp=r'));
  Assert.IsTrue(TUpdateCheck.IsAllowedDownloadUrl('https://objects.githubusercontent.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('http://objects.githubusercontent.com/x'), 'http');
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://githubusercontent.com.evil.tld/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evilgithubusercontent.com/x'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://evil.tld/github.com'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl('https://user@evil.tld/'));
  Assert.IsFalse(TUpdateCheck.IsAllowedDownloadUrl(''));
end;

initialization
  TDUnitX.RegisterTestFixture(TUpdateCheckTests);

end.
