unit RdcmX.Tests.LocalLogons;

{
  User name and domain only on this PC, per server, group or file (issue #66): the nearest local value wins over the
  file, and entries follow renames and moves like the favorites.
}

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.AppSettings, RdcmX.LocalLogons, RdcmX.Model;

type
  [TestFixture]
  TLocalLogonTests = class
  private
    FFile: TRdcFile;
    FGroup: TRdcGroup;
    FServer: TRdcServer;
    FLogons: TRdcLocalLogons;
    FOld: IRdcLocalLogons;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure NearestLocalValueWinsOverFile;
    [Test]
    procedure LocalValueWinsOverLocalProfileReference;
    [Test]
    procedure FollowsRenameAndMove;
    [Test]
    procedure ResolvesAgainAfterReopen;
    [Test]
    procedure RemovedNodesAndUnsavedFilesAreDropped;
  end;

implementation

procedure TLocalLogonTests.Setup;
begin
  FOld := RdcLocalLogons;
  FFile := TRdcFile.Create('Team');
  FFile.FileName := 'C:\Data\team.rdg';
  FGroup := TRdcGroup(FFile.Add(TRdcGroup.Create('Servers')));
  FServer := TRdcServer(FGroup.Add(TRdcServer.Create('srv01')));
  // The shared file has a user name of its own on the server.
  FServer.Settings.Logon.Inherit := False;
  FServer.Settings.Logon.FillDefaults;
  FServer.Settings.Logon.UserName := 'fileuser';
  FServer.Settings.Logon.Domain := 'CONTOSO';
  FLogons := TRdcLocalLogons.Create;
  RdcLocalLogons := FLogons;
end;

procedure TLocalLogonTests.TearDown;
begin
  RdcLocalLogons := FOld;
  FLogons.Free;
  FFile.Free;
end;

procedure TLocalLogonTests.NearestLocalValueWinsOverFile;
var
  lDomain: string;
  lSource: TRdcNode;
  lRaw: string;
  lUser: string;
begin
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('fileuser', lUser);
  // Local on the group: wins over the server's own value in the file.
  FLogons.Store(FGroup, 'HOME\me');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('HOME', lDomain);
  Assert.AreEqual('me', lUser);
  Assert.IsTrue(FServer.LocalLogonSource(lSource, lRaw));
  Assert.AreSame(TObject(FGroup), TObject(lSource));
  // Local on the server itself: nearest wins.
  FLogons.Store(FServer, 'adm@example.org');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('adm@example.org', lUser);
  // On the file root: only used where nothing nearer is set.
  FLogons.Store(FFile, 'ROOT\other');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('adm@example.org', lUser);
  FLogons.Store(FServer, '');
  FLogons.Store(FGroup, '');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('ROOT', lDomain);
  Assert.AreEqual('other', lUser);
  FLogons.Store(FFile, '');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('fileuser', lUser);
  // The file itself never changes.
  Assert.AreEqual('fileuser', FServer.Settings.Logon.UserName);
  Assert.AreEqual('CONTOSO', FServer.Settings.Logon.Domain);
end;

procedure TLocalLogonTests.LocalValueWinsOverLocalProfileReference;
var
  lDomain: string;
  lUser: string;
begin
  FServer.Settings.Logon.ProfileName := 'Beheer';
  FServer.Settings.Logon.ProfileScope := psLocal;
  Assert.IsFalse(FServer.ResolveLogon(lDomain, lUser), 'undefined local profile: the prompt asks');
  FLogons.Store(FServer, 'me');
  Assert.IsTrue(FServer.ResolveLogon(lDomain, lUser));
  Assert.AreEqual('me', lUser);
  Assert.AreEqual('', lDomain);
end;

procedure TLocalLogonTests.FollowsRenameAndMove;
var
  lOther: TRdcGroup;
  lStored: TArray<TRdcStoredLocalLogon>;
begin
  FLogons.Store(FServer, 'HOME\me');
  lStored := FLogons.SaveTo;
  Assert.AreEqual<Integer>(1, Length(lStored));
  Assert.AreEqual('Team\Servers\srv01', lStored[0].Path);
  Assert.AreEqual('C:\Data\team.rdg', lStored[0].FileName);
  FServer.DisplayName := 'Web';
  lOther := TRdcGroup(FFile.Add(TRdcGroup.Create('Other')));
  lOther.Add(FGroup.Extract(FServer));
  FFile.FileName := 'C:\Data\team2.rdg'; // save as
  lStored := FLogons.SaveTo;
  Assert.AreEqual('Team\Other\Web', lStored[0].Path);
  Assert.AreEqual('C:\Data\team2.rdg', lStored[0].FileName);
end;

procedure TLocalLogonTests.ResolvesAgainAfterReopen;
var
  lDomain: string;
  lReopened: TRdcFile;
  lServer: TRdcServer;
  lUser: string;
begin
  FLogons.Store(FServer, 'HOME\me');
  FLogons.FileClosing(FFile);
  Assert.IsFalse(FServer.ResolveLogon(lDomain, lUser) and (lUser = 'me'), 'released on close');
  lReopened := TRdcFile.Create('Team');
  try
    lReopened.FileName := 'c:\data\TEAM.rdg';
    lServer := TRdcServer(TRdcGroup(lReopened.Add(TRdcGroup.Create('Servers'))).Add(TRdcServer.Create('srv01')));
    FLogons.FileOpened(lReopened);
    Assert.IsTrue(lServer.ResolveLogon(lDomain, lUser));
    Assert.AreEqual('me', lUser);
    FLogons.FileClosing(lReopened);
  finally
    lReopened.Free;
  end;
  // Another file with the same structure is not linked.
  lReopened := TRdcFile.Create('Team');
  try
    lReopened.FileName := 'C:\Data\elsewhere.rdg';
    lServer := TRdcServer(TRdcGroup(lReopened.Add(TRdcGroup.Create('Servers'))).Add(TRdcServer.Create('srv01')));
    FLogons.FileOpened(lReopened);
    Assert.IsFalse(lServer.ResolveLogon(lDomain, lUser) and (lUser = 'me'));
    FLogons.FileClosing(lReopened);
  finally
    lReopened.Free;
  end;
  Assert.AreEqual<Integer>(1, Length(FLogons.SaveTo), 'unresolved entries are kept');
end;

procedure TLocalLogonTests.RemovedNodesAndUnsavedFilesAreDropped;
var
  lLogon: string;
  lUnsaved: TRdcFile;
begin
  FLogons.Store(FServer, 'me');
  FLogons.Store(FFile, 'root');
  FLogons.NodeRemoved(FGroup);
  Assert.AreEqual<Integer>(1, Length(FLogons.SaveTo), 'the server below the removed group goes, the file root stays');
  lUnsaved := TRdcFile.Create('New');
  try
    FLogons.Store(lUnsaved, 'me');
    Assert.AreEqual<Integer>(1, Length(FLogons.SaveTo), 'an unsaved file is not written');
    FLogons.FileClosing(lUnsaved);
    Assert.IsFalse(FLogons.Find(lUnsaved, lLogon));
  finally
    lUnsaved.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLocalLogonTests);

end.
