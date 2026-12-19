unit RdcmX.UI.Options;

{
  Opties-dialoog (Bestand > Opties...): app-instellingen per gebruiker (settings.json), niet per bestand.
  De dialoog werkt op een TRdcOptions-record; het hoofdvenster past de gekozen waarden toe.
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.SysUtils, System.UITypes,
  Vcl.Controls, Vcl.Dialogs, Vcl.ExtCtrls, Vcl.Forms, Vcl.Graphics, Vcl.Samples.Spin, Vcl.StdCtrls,
  mvr.Core.Lang,
  mvr.UI.Theme;

type
  TRdcOptions = record
    /// <summary>UI language; applies at the next start.</summary>
    Language: TUiLanguage;
    RecentServerCount: Integer;
    Theme: TUiTheme;
    AutoSave: Boolean;
    RememberPasswords: Boolean;
    AutoLockMinutes: Integer;
    /// <summary>Bereikbaarheid controleren elke zoveel seconden.</summary>
    PingIntervalSec: Integer;
    /// <summary>Daily check for a newer release on GitHub.</summary>
    CheckForUpdates: Boolean;
    /// <summary>While searching, show Connected, Recent and Favorites in full.</summary>
    SearchShowsShortcuts: Boolean;
    /// <summary>Terminal tabs copy a mouse selection at once (like PuTTY).</summary>
    TerminalCopyOnSelect: Boolean;
  end;

  TfrmOptions = class(TForm)
    lblLanguage: TLabel;
    cbLanguage: TComboBox;
    lblRecentCount: TLabel;
    seRecentCount: TSpinEdit;
    lblRecentHint: TLabel;
    lblTheme: TLabel;
    cbTheme: TComboBox;
    lblThemeHint: TLabel;
    chkAutoSave: TCheckBox;
    lblAutoSaveHint: TLabel;
    chkRememberPasswords: TCheckBox;
    lblRememberHint: TLabel;
    lblAutoLock: TLabel;
    seAutoLock: TSpinEdit;
    btnChangeMasterPassword: TButton;
    lblPingInterval: TLabel;
    sePingInterval: TSpinEdit;
    chkCheckForUpdates: TCheckBox;
    chkSearchShowsShortcuts: TCheckBox;
    chkTerminalCopyOnSelect: TCheckBox;
    pnlButtons: TPanel;
    btnOk: TButton;
    btnCancel: TButton;
    procedure FormShow(Sender: TObject);
    procedure btnChangeMasterPasswordClick(Sender: TObject);
    procedure chkRememberPasswordsClick(Sender: TObject);
  private
    FChangeMasterPassword: TProc;
    FVaultExists: Boolean;
    procedure UpdateMasterPasswordButton;
    procedure ChangeMasterPassword;
    procedure FocusFirstField;
    procedure LoadOptions(const AOptions: TRdcOptions);
    procedure SaveOptions(var AOptions: TRdcOptions);
  protected
    procedure DoCreate; override;
  public
    /// <summary>AChangeMasterPassword: wijzigt het hoofdwachtwoord (knop; alleen als de kluis bestaat).</summary>
    class function Execute(var AOptions: TRdcOptions; AVaultExists: Boolean; const AChangeMasterPassword: TProc): Boolean; static;
  end;

implementation

{$R *.dfm}

const
  // Order of the items in cbLanguage (the DFM): system, English, Dutch.
  cLanguageByItem: array[0..2] of TUiLanguage = (TUiLanguage.System, TUiLanguage.English, TUiLanguage.Dutch);

function LanguageItemIndex(ALanguage: TUiLanguage): Integer;
begin
  for Result := Low(cLanguageByItem) to High(cLanguageByItem) do
    if cLanguageByItem[Result] = ALanguage then
      Exit;
  Result := 0;
end;

procedure TfrmOptions.DoCreate;
begin
  // Translate the DFM texts before OnCreate runs.
  TranslateComponent(Self);
  inherited;
end;

class function TfrmOptions.Execute(var AOptions: TRdcOptions; AVaultExists: Boolean; const AChangeMasterPassword: TProc): Boolean;
var
  lForm: TfrmOptions;
begin
  lForm := TfrmOptions.Create(Application);
  try
    lForm.FVaultExists := AVaultExists;
    lForm.FChangeMasterPassword := AChangeMasterPassword;
    lForm.LoadOptions(AOptions);
    lForm.UpdateMasterPasswordButton;
    Result := lForm.ShowModal = mrOk;
    if Result then
      lForm.SaveOptions(AOptions);
  finally
    lForm.Free;
  end;
end;

procedure TfrmOptions.FormShow(Sender: TObject);
begin
  FocusFirstField;
end;

procedure TfrmOptions.btnChangeMasterPasswordClick(Sender: TObject);
begin
  ChangeMasterPassword;
end;

procedure TfrmOptions.chkRememberPasswordsClick(Sender: TObject);
begin
  UpdateMasterPasswordButton;
end;

procedure TfrmOptions.UpdateMasterPasswordButton;
begin
  // Alleen met een bestaande kluis, en niet als het onthouden net wordt uitgezet (dan wordt de kluis gewist).
  btnChangeMasterPassword.Enabled := FVaultExists and chkRememberPasswords.Checked and Assigned(FChangeMasterPassword);
end;

procedure TfrmOptions.ChangeMasterPassword;
begin
  if Assigned(FChangeMasterPassword) then
    FChangeMasterPassword();
end;

procedure TfrmOptions.FocusFirstField;
begin
  ActiveControl := cbLanguage;
end;

procedure TfrmOptions.LoadOptions(const AOptions: TRdcOptions);
begin
  cbLanguage.ItemIndex := LanguageItemIndex(AOptions.Language);
  seRecentCount.Value := AOptions.RecentServerCount;
  cbTheme.ItemIndex := Ord(AOptions.Theme);
  chkAutoSave.Checked := AOptions.AutoSave;
  chkRememberPasswords.Checked := AOptions.RememberPasswords;
  seAutoLock.Value := AOptions.AutoLockMinutes;
  sePingInterval.Value := AOptions.PingIntervalSec;
  chkCheckForUpdates.Checked := AOptions.CheckForUpdates;
  chkSearchShowsShortcuts.Checked := AOptions.SearchShowsShortcuts;
  chkTerminalCopyOnSelect.Checked := AOptions.TerminalCopyOnSelect;
end;

procedure TfrmOptions.SaveOptions(var AOptions: TRdcOptions);
begin
  if (cbLanguage.ItemIndex >= Low(cLanguageByItem)) and (cbLanguage.ItemIndex <= High(cLanguageByItem)) then
    AOptions.Language := cLanguageByItem[cbLanguage.ItemIndex];
  AOptions.RecentServerCount := seRecentCount.Value;
  if cbTheme.ItemIndex >= 0 then
    AOptions.Theme := TUiTheme(cbTheme.ItemIndex);
  AOptions.AutoSave := chkAutoSave.Checked;
  AOptions.RememberPasswords := chkRememberPasswords.Checked;
  AOptions.AutoLockMinutes := seAutoLock.Value;
  AOptions.PingIntervalSec := sePingInterval.Value;
  AOptions.CheckForUpdates := chkCheckForUpdates.Checked;
  AOptions.SearchShowsShortcuts := chkSearchShowsShortcuts.Checked;
  AOptions.TerminalCopyOnSelect := chkTerminalCopyOnSelect.Checked;
end;

end.
