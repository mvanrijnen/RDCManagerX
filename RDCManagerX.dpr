program RDCManagerX;

uses
  // First: restricts DLL loading by name to System32 before any other unit initializes (DLL planting).
  mvr.Win.DllSearch in '3thParty\mvrCommon\src\win\mvr.Win.DllSearch.pas',
  Vcl.Forms,
  MSTSCLib_TLB in 'Source\Imports\MSTSCLib_TLB.pas',
  RdcmX.AdLdap in 'Source\RdcmX.AdLdap.pas',
  RdcmX.AdSync in 'Source\RdcmX.AdSync.pas',
  RdcmX.AppSettings in 'Source\RdcmX.AppSettings.pas',
  RdcmX.Credentials in 'Source\RdcmX.Credentials.pas',
  RdcmX.Crypto in 'Source\RdcmX.Crypto.pas',
  RdcmX.Lang in 'Source\RdcmX.Lang.pas',
  RdcmX.Log in 'Source\RdcmX.Log.pas',
  RdcmX.Model in 'Source\RdcmX.Model.pas',
  RdcmX.SessionHost in 'Source\RdcmX.SessionHost.pas',
  RdcmX.SessionBase in 'Source\RdcmX.SessionBase.pas',
  RdcmX.ConPty in 'Source\RdcmX.ConPty.pas',
  RdcmX.PinnedDll in 'Source\RdcmX.PinnedDll.pas',
  RdcmX.AdminShell in 'Source\RdcmX.AdminShell.pas',
  RdcmX.WebView2 in 'Source\RdcmX.WebView2.pas',
  RdcmX.Terminal.Commands in 'Source\RdcmX.Terminal.Commands.pas',
  RdcmX.Terminal.Session in 'Source\RdcmX.Terminal.Session.pas',
  RdcmX.Ping in 'Source\RdcmX.Ping.pas',
  RdcmX.PuttyImport in 'Source\RdcmX.PuttyImport.pas',
  RdcmX.Tailscale in 'Source\RdcmX.Tailscale.pas',
  RdcmX.UI.Tailnets in 'Source\RdcmX.UI.Tailnets.pas' {frmTailnets},
  RdcmX.UI.Gateways in 'Source\RdcmX.UI.Gateways.pas' {frmGateways},
  RdcmX.UI.WireGuards in 'Source\RdcmX.UI.WireGuards.pas' {frmWireGuards},
  RdcmX.UI.HostApproval in 'Source\RdcmX.UI.HostApproval.pas',
  RdcmX.Rdp.Session in 'Source\RdcmX.Rdp.Session.pas',
  RdcmX.NetSafety in 'Source\RdcmX.NetSafety.pas',
  RdcmX.Routes in 'Source\RdcmX.Routes.pas',
  RdcmX.Route.Direct in 'Source\RdcmX.Route.Direct.pas',
  RdcmX.Route.Gateway in 'Source\RdcmX.Route.Gateway.pas',
  RdcmX.Route.Tailscale in 'Source\RdcmX.Route.Tailscale.pas',
  RdcmX.Route.WireGuard in 'Source\RdcmX.Route.WireGuard.pas',
  RdcmX.WireGuard in 'Source\RdcmX.WireGuard.pas',
  RdcmX.Redirections in 'Source\RdcmX.Redirections.pas',
  RdcmX.Sessions in 'Source\RdcmX.Sessions.pas',
  RdcmX.Shortcuts in 'Source\RdcmX.Shortcuts.pas',
  RdcmX.Storage in 'Source\RdcmX.Storage.pas',
  RdcmX.Storage.Json in 'Source\RdcmX.Storage.Json.pas',
  RdcmX.Storage.Rdg in 'Source\RdcmX.Storage.Rdg.pas',
  RdcmX.Storage.Sidecar in 'Source\RdcmX.Storage.Sidecar.pas',
  RdcmX.UI.CredentialPrompt in 'Source\RdcmX.UI.CredentialPrompt.pas' {frmCredentialPrompt},
  RdcmX.UI.Icons in 'Source\RdcmX.UI.Icons.pas',
  RdcmX.UI.AdminShell in 'Source\RdcmX.UI.AdminShell.pas',
  RdcmX.UI.Main in 'Source\RdcmX.UI.Main.pas' {frmMain},
  RdcmX.UI.MasterPassword in 'Source\RdcmX.UI.MasterPassword.pas' {frmMasterPassword},
  RdcmX.UI.Options in 'Source\RdcmX.UI.Options.pas' {frmOptions},
  RdcmX.UI.Profiles in 'Source\RdcmX.UI.Profiles.pas' {frmProfiles},
  RdcmX.UI.Properties in 'Source\RdcmX.UI.Properties.pas' {frmProperties},
  RdcmX.UI.PuttyImport in 'Source\RdcmX.UI.PuttyImport.pas',
  RdcmX.UI.SearchBox in 'Source\RdcmX.UI.SearchBox.pas',
  RdcmX.UI.TreeView in 'Source\RdcmX.UI.TreeView.pas',
  RdcmX.UI.SshUserPrompt in 'Source\RdcmX.UI.SshUserPrompt.pas',
  RdcmX.UI.SectionPage in 'Source\RdcmX.UI.SectionPage.pas',
  RdcmX.UI.SessionPanes in 'Source\RdcmX.UI.SessionPanes.pas',
  RdcmX.UI.SessionWindow in 'Source\RdcmX.UI.SessionWindow.pas',
  RdcmX.UI.TabStrip in 'Source\RdcmX.UI.TabStrip.pas',
  RdcmX.UI.Theme in 'Source\RdcmX.UI.Theme.pas',
  RdcmX.UpdateCheck in 'Source\RdcmX.UpdateCheck.pas',
  RdcmX.WakeOnLan in 'Source\RdcmX.WakeOnLan.pas',
  RdcmX.XmlTree in 'Source\RdcmX.XmlTree.pas';

{$R *.res}
// Versie yyyy.mm.dd.xxx: Source\Version.rc wordt bij elke build gegenereerd door Tools\NextVersion.ps1 (Tools\Version.targets).
{$R 'Version.res' 'Source\Version.rc'}
{$R 'TsBridge.res' 'Source\TsBridge.rc'}
{$R 'Lang.res' 'Source\Lang.rc'}
{$R 'Terminal.res' 'Source\Terminal.rc'}

begin
  {$IFDEF DEBUG}
  ReportMemoryLeaksOnShutdown := True;
  {$ENDIF}
  TRdcLog.Initialize(RdcStartupDebugLog);
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'RDCManagerX';
  // Thema vóór het eerste venster: later wisselen maakt alle vensters (en dus RDP-sessies) opnieuw aan.
  ApplyStartupTheme;
  // Language before the first window as well: forms translate their DFM texts while loading.
  ApplyStartupLanguage;
  // Started through UAC for one local shell as administrator: only that shell's window (RdcmX.UI.AdminShell).
  if not RdcRunAdminShellIfRequested then
  begin
    Application.CreateForm(TfrmMain, frmMain);
    Application.Run;
  end;
end.
