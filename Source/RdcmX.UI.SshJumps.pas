unit RdcmX.UI.SshJumps;

{
  Management of the SSH jump hosts of one file (TRdcFile.SshJumps; sidecar or .rdcx; issue #49). The password or key
  passphrase is only in this PC's vault (TRdcPasswordVault.SshJumpSecretTarget, bound to id + host:port + user), never
  in the file.

  Works like RdcmX.UI.Gateways: on copies; on OK first the secrets (may ask for the master password), then the
  definitions. A jump host can only be deleted when no route refers to it any more.
}

interface

uses
  System.Classes, System.Generics.Collections, System.SysUtils, System.UITypes,
  Vcl.ComCtrls, Vcl.Controls, Vcl.Dialogs, Vcl.ExtCtrls, Vcl.Forms, Vcl.StdCtrls,
  RdcmX.Credentials, RdcmX.Model;

type
  TRdcSshJumpEdit = class
  public
    Def: TRdcSshJumpDef;
    IsNew: Boolean;
    /// <summary>Vault target of the secret when the dialog opened: the secret is bound to it.</summary>
    OriginalTarget: string;
    /// <summary>Secret just typed (not stored yet).</summary>
    NewSecret: string;
    HasStoredSecret: Boolean;
    ClearSecret: Boolean;
    constructor Create;
    destructor Destroy; override;
  end;

  TfrmSshJumps = class(TForm)
    lvJumps: TListView;
    btnAdd: TButton;
    btnDelete: TButton;
    lblName: TLabel;
    edtName: TEdit;
    lblHostName: TLabel;
    edtHostName: TEdit;
    lblPort: TLabel;
    edtPort: TEdit;
    lblUserName: TLabel;
    edtUserName: TEdit;
    lblAuthMethod: TLabel;
    cbAuthMethod: TComboBox;
    lblKeyFile: TLabel;
    edtKeyFile: TEdit;
    btnBrowseKey: TButton;
    chkKeyPassphrase: TCheckBox;
    lblSecret: TLabel;
    edtSecret: TEdit;
    btnClearSecret: TButton;
    lblHint: TLabel;
    pnlButtons: TPanel;
    btnOk: TButton;
    btnCancel: TButton;
    dlgKeyFile: TOpenDialog;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure lvJumpsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure btnAddClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
    procedure btnBrowseKeyClick(Sender: TObject);
    procedure btnClearSecretClick(Sender: TObject);
    procedure FieldChange(Sender: TObject);
  private
    FFile: TRdcFile;
    FSecrets: IRdcSecretAccess;
    FIdInUseElsewhere: TFunc<string, Boolean>;
    FEdits: TObjectList<TRdcSshJumpEdit>;
    FDeletedIds: TList<string>;
    FChanged: Boolean;
    FLoading: Boolean;
    procedure LoadJumps;
    procedure FillList(ASelect: TRdcSshJumpEdit);
    procedure UpdateListItem(AItem: TListItem);
    function SelectedEdit: TRdcSshJumpEdit;
    procedure ShowSelected;
    procedure UpdateControls;
    procedure StoreFields;
    procedure AddJump;
    procedure DeleteSelectedJump;
    procedure BrowseKeyFile;
    procedure ClearSelectedSecret;
    function UniqueName(const ABase: string): string;
    function ValidateAll: Boolean;
    function SaveSecrets: Boolean;
    function TargetChanged(AEdit: TRdcSshJumpEdit): Boolean;
    procedure ApplyToFile;
  protected
    /// <summary>Translates the DFM texts after loading, before OnCreate.</summary>
    procedure DoCreate; override;
  public
    /// <summary>True when something changed (and was applied to the file).</summary>
    class function Execute(AFile: TRdcFile; const ASecrets: IRdcSecretAccess; const AIdInUseElsewhere: TFunc<string, Boolean>): Boolean; static;
  end;

implementation

uses
  mvr.Core.Lang,
  RdcmX.SshJump, RdcmX.Terminal.Commands;

{$R *.dfm}

{ TRdcSshJumpEdit }

constructor TRdcSshJumpEdit.Create;
begin
  inherited Create;
  Def := TRdcSshJumpDef.Create;
end;

destructor TRdcSshJumpEdit.Destroy;
begin
  WipeString(NewSecret);
  Def.Free;
  inherited;
end;

{ TfrmSshJumps }

class function TfrmSshJumps.Execute(AFile: TRdcFile; const ASecrets: IRdcSecretAccess; const AIdInUseElsewhere: TFunc<string, Boolean>): Boolean;
var
  lForm: TfrmSshJumps;
begin
  lForm := TfrmSshJumps.Create(Application);
  try
    lForm.FFile := AFile;
    lForm.FSecrets := ASecrets;
    lForm.FIdInUseElsewhere := AIdInUseElsewhere;
    lForm.LoadJumps;
    Result := (lForm.ShowModal = mrOk) and lForm.FChanged;
    if Result then
      lForm.ApplyToFile;
  finally
    lForm.Free;
  end;
end;

procedure TfrmSshJumps.DoCreate;
begin
  // Translate the DFM texts before OnCreate runs.
  TranslateComponent(Self);
  inherited;
end;

procedure TfrmSshJumps.FormCreate(Sender: TObject);
begin
  FEdits := TObjectList<TRdcSshJumpEdit>.Create(True);
  FDeletedIds := TList<string>.Create;
end;

procedure TfrmSshJumps.FormDestroy(Sender: TObject);
begin
  FDeletedIds.Free;
  FEdits.Free;
end;

procedure TfrmSshJumps.FormShow(Sender: TObject);
begin
  ShowSelected;
end;

procedure TfrmSshJumps.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := (ModalResult <> mrOk) or (ValidateAll and SaveSecrets);
end;

procedure TfrmSshJumps.lvJumpsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  ShowSelected;
end;

procedure TfrmSshJumps.btnAddClick(Sender: TObject);
begin
  AddJump;
end;

procedure TfrmSshJumps.btnDeleteClick(Sender: TObject);
begin
  DeleteSelectedJump;
end;

procedure TfrmSshJumps.btnBrowseKeyClick(Sender: TObject);
begin
  BrowseKeyFile;
end;

procedure TfrmSshJumps.btnClearSecretClick(Sender: TObject);
begin
  ClearSelectedSecret;
end;

procedure TfrmSshJumps.FieldChange(Sender: TObject);
begin
  StoreFields;
end;

procedure TfrmSshJumps.LoadJumps;
var
  lDef: TRdcSshJumpDef;
  lEdit: TRdcSshJumpEdit;
begin
  Caption := Format(_('SSH-jumphosts - %s'), [FFile.Caption]);
  for lDef in FFile.SshJumps do
  begin
    lEdit := TRdcSshJumpEdit.Create;
    lEdit.Def.Assign(lDef);
    lEdit.OriginalTarget := RdcSshJumpSecretTarget(lDef);
    lEdit.HasStoredSecret := RdcSshJumpNeedsSecret(lDef) and FSecrets.HasSecret(lEdit.OriginalTarget);
    FEdits.Add(lEdit);
  end;
  if FEdits.Count > 0 then
    FillList(FEdits[0])
  else
    FillList(nil);
end;

procedure TfrmSshJumps.FillList(ASelect: TRdcSshJumpEdit);
var
  lEdit: TRdcSshJumpEdit;
  lItem: TListItem;
begin
  FLoading := True;
  lvJumps.Items.BeginUpdate;
  try
    lvJumps.Items.Clear;
    for lEdit in FEdits do
    begin
      lItem := lvJumps.Items.Add;
      lItem.Data := lEdit;
      lItem.SubItems.Add('');
      lItem.SubItems.Add('');
      UpdateListItem(lItem);
      if lEdit = ASelect then
        lItem.Selected := True;
    end;
  finally
    lvJumps.Items.EndUpdate;
    FLoading := False;
  end;
  if lvJumps.Selected <> nil then
    lvJumps.Selected.MakeVisible(False);
  ShowSelected;
end;

procedure TfrmSshJumps.UpdateListItem(AItem: TListItem);
var
  lEdit: TRdcSshJumpEdit;
begin
  lEdit := TRdcSshJumpEdit(AItem.Data);
  AItem.Caption := lEdit.Def.Name;
  if Trim(lEdit.Def.HostName) <> '' then
    AItem.SubItems[0] := Format('%s@%s', [lEdit.Def.UserName, lEdit.Def.Address])
  else
    AItem.SubItems[0] := '';
  AItem.SubItems[1] := RdcSshJumpAuthCaption(lEdit.Def.AuthMethod);
end;

function TfrmSshJumps.SelectedEdit: TRdcSshJumpEdit;
begin
  if lvJumps.Selected <> nil then
    Result := TRdcSshJumpEdit(lvJumps.Selected.Data)
  else
    Result := nil;
end;

procedure TfrmSshJumps.ShowSelected;
var
  lEdit: TRdcSshJumpEdit;
begin
  if FLoading then
    Exit;
  lEdit := SelectedEdit;
  FLoading := True;
  try
    if lEdit <> nil then
    begin
      edtName.Text := lEdit.Def.Name;
      edtHostName.Text := lEdit.Def.HostName;
      if lEdit.Def.Port > 0 then
        edtPort.Text := IntToStr(lEdit.Def.Port)
      else
        edtPort.Text := '';
      edtUserName.Text := lEdit.Def.UserName;
      cbAuthMethod.ItemIndex := Ord(lEdit.Def.AuthMethod);
      edtKeyFile.Text := lEdit.Def.KeyFile;
      chkKeyPassphrase.Checked := lEdit.Def.KeyPassphrase;
      edtSecret.Text := lEdit.NewSecret;
    end
    else
    begin
      edtName.Text := '';
      edtHostName.Text := '';
      edtPort.Text := '';
      edtUserName.Text := '';
      cbAuthMethod.ItemIndex := -1;
      edtKeyFile.Text := '';
      chkKeyPassphrase.Checked := False;
      edtSecret.Text := '';
    end;
  finally
    FLoading := False;
  end;
  UpdateControls;
end;

procedure TfrmSshJumps.UpdateControls;
var
  lEdit: TRdcSshJumpEdit;
  lKey: Boolean;
  lSecret: Boolean;
begin
  lEdit := SelectedEdit;
  lKey := (lEdit <> nil) and (lEdit.Def.AuthMethod = sjaKey);
  lSecret := (lEdit <> nil) and RdcSshJumpNeedsSecret(lEdit.Def);
  edtName.Enabled := lEdit <> nil;
  edtHostName.Enabled := lEdit <> nil;
  edtPort.Enabled := lEdit <> nil;
  edtUserName.Enabled := lEdit <> nil;
  cbAuthMethod.Enabled := lEdit <> nil;
  edtKeyFile.Enabled := lKey;
  btnBrowseKey.Enabled := lKey;
  chkKeyPassphrase.Enabled := lKey;
  edtSecret.Enabled := lSecret;
  if lKey then
    lblSecret.Caption := _('Wachtwoordzin')
  else
    lblSecret.Caption := _('Wachtwoord');
  btnClearSecret.Enabled := lSecret and ((lEdit.NewSecret <> '') or (lEdit.HasStoredSecret and not lEdit.ClearSecret));
  if (lEdit <> nil) and lEdit.HasStoredSecret and not lEdit.ClearSecret and TargetChanged(lEdit) then
    edtSecret.TextHint := _('jumphost of gebruiker gewijzigd: opgeslagen wachtwoord wordt gewist')
  else if (lEdit <> nil) and lEdit.HasStoredSecret and not lEdit.ClearSecret then
    edtSecret.TextHint := _('opgeslagen in de wachtwoordkluis')
  else if lSecret then
    edtSecret.TextHint := _('leeg = vragen bij verbinden')
  else
    edtSecret.TextHint := '';
  btnDelete.Enabled := lEdit <> nil;
end;

procedure TfrmSshJumps.StoreFields;
var
  lEdit: TRdcSshJumpEdit;
begin
  lEdit := SelectedEdit;
  if FLoading or (lEdit = nil) then
    Exit;
  lEdit.Def.Name := Trim(edtName.Text);
  lEdit.Def.HostName := Trim(edtHostName.Text);
  lEdit.Def.Port := StrToIntDef(Trim(edtPort.Text), 0);
  lEdit.Def.UserName := Trim(edtUserName.Text);
  if cbAuthMethod.ItemIndex >= 0 then
    lEdit.Def.AuthMethod := TRdcSshJumpAuth(cbAuthMethod.ItemIndex);
  lEdit.Def.KeyFile := Trim(edtKeyFile.Text);
  lEdit.Def.KeyPassphrase := chkKeyPassphrase.Checked;
  if edtSecret.Text <> lEdit.NewSecret then
  begin
    WipeString(lEdit.NewSecret);
    lEdit.NewSecret := edtSecret.Text;
    if lEdit.NewSecret <> '' then
      lEdit.ClearSecret := False;
  end;
  UpdateListItem(lvJumps.Selected);
  UpdateControls;
  FChanged := True;
end;

function TfrmSshJumps.UniqueName(const ABase: string): string;
var
  lEdit: TRdcSshJumpEdit;
  lNumber: Integer;
  lUsed: Boolean;
begin
  lNumber := 1;
  Result := ABase;
  repeat
    lUsed := False;
    for lEdit in FEdits do
      if SameText(lEdit.Def.Name, Result) then
        lUsed := True;
    if lUsed then
    begin
      Inc(lNumber);
      Result := Format('%s %d', [ABase, lNumber]);
    end;
  until not lUsed;
end;

procedure TfrmSshJumps.AddJump;
var
  lEdit: TRdcSshJumpEdit;
begin
  lEdit := TRdcSshJumpEdit.Create;
  lEdit.IsNew := True;
  lEdit.Def.Id := TGUID.NewGuid.ToString;
  lEdit.Def.Name := UniqueName(_('Nieuwe jumphost'));
  lEdit.Def.AuthMethod := sjaAgent;
  FEdits.Add(lEdit);
  FChanged := True;
  FillList(lEdit);
  edtName.SetFocus;
  edtName.SelectAll;
end;

procedure TfrmSshJumps.DeleteSelectedJump;
var
  lEdit: TRdcSshJumpEdit;
  lUsage: Integer;
begin
  lEdit := SelectedEdit;
  if lEdit = nil then
    Exit;
  if not lEdit.IsNew then
  begin
    lUsage := FFile.SshJumpUsageCount(lEdit.Def.Id);
    if lUsage > 0 then
    begin
      MessageDlg(Format(_('Jumphost "%s" wordt nog gebruikt door %d route(s) in dit bestand. Kies daar eerst een andere route.'), [lEdit.Def.Name, lUsage]), mtWarning, [mbOK], 0);
      Exit;
    end;
    FDeletedIds.Add(lEdit.Def.Id);
  end;
  FEdits.Remove(lEdit);
  FChanged := True;
  if FEdits.Count > 0 then
    FillList(FEdits[0])
  else
    FillList(nil);
end;

procedure TfrmSshJumps.BrowseKeyFile;
begin
  if SelectedEdit = nil then
    Exit;
  dlgKeyFile.InitialDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('USERPROFILE')) + '.ssh';
  if dlgKeyFile.Execute then
    edtKeyFile.Text := dlgKeyFile.FileName;
end;

procedure TfrmSshJumps.ClearSelectedSecret;
var
  lEdit: TRdcSshJumpEdit;
begin
  lEdit := SelectedEdit;
  if lEdit = nil then
    Exit;
  WipeString(lEdit.NewSecret);
  lEdit.ClearSecret := lEdit.HasStoredSecret;
  FChanged := True;
  ShowSelected;
end;

function TfrmSshJumps.ValidateAll: Boolean;

  function Fail(AEdit: TRdcSshJumpEdit; AControl: TWinControl; const AMessage: string): Boolean;
  begin
    FillList(AEdit);
    if AControl.CanFocus then
      AControl.SetFocus;
    MessageDlg(AMessage, mtWarning, [mbOK], 0);
    Result := False;
  end;

var
  lEdit: TRdcSshJumpEdit;
  lError: string;
  lOther: TRdcSshJumpEdit;
begin
  StoreFields;
  for lEdit in FEdits do
  begin
    if lEdit.Def.Name = '' then
      Exit(Fail(lEdit, edtName, _('Elke jumphost moet een naam hebben.')));
    for lOther in FEdits do
      if (lOther <> lEdit) and SameText(lOther.Def.Name, lEdit.Def.Name) then
        Exit(Fail(lEdit, edtName, Format(_('Er zijn twee jumphosts met de naam "%s".'), [lEdit.Def.Name])));
    if not RdcSshJumpCheckDef(lEdit.Def, lError) then
      Exit(Fail(lEdit, edtHostName, Format(_('Jumphost "%s": %s'), [lEdit.Def.Name, lError])));
    if (lEdit.Def.AuthMethod = sjaKey) and not FileExists(RdcSshExpandPath(lEdit.Def.KeyFile)) then
      Exit(Fail(lEdit, edtKeyFile, Format(_('Sleutelbestand niet gevonden: %s'), [RdcSshExpandPath(lEdit.Def.KeyFile)])));
    if (lEdit.NewSecret <> '') and RdcSshJumpNeedsSecret(lEdit.Def) and not FSecrets.CanStoreSecrets then
      Exit(Fail(lEdit, edtSecret, _('Het wachtwoord kan alleen in de wachtwoordkluis worden bewaard. Zet "Wachtwoorden onthouden" aan in Opties, of laat het veld leeg (dan wordt erom gevraagd bij verbinden).')));
  end;
  Result := True;
end;

function TfrmSshJumps.TargetChanged(AEdit: TRdcSshJumpEdit): Boolean;
begin
  Result := not AEdit.IsNew and (RdcSshJumpSecretTarget(AEdit.Def) <> AEdit.OriginalTarget);
end;

function TfrmSshJumps.SaveSecrets: Boolean;
var
  lEdit: TRdcSshJumpEdit;
begin
  // Another host, port, user or method: the stored secret belongs to the old one and is wiped (it must never go to
  // another server or account).
  for lEdit in FEdits do
    if TargetChanged(lEdit) then
    begin
      if lEdit.HasStoredSecret and (lEdit.NewSecret = '') then
        if MessageDlg(Format(_('Jumphost "%s" is gewijzigd (server, poort, gebruiker of aanmeldmethode).'#13#10#13#10'Het opgeslagen wachtwoord hoort bij de oude instellingen en wordt gewist. Doorgaan?'), [lEdit.Def.Name]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
        begin
          FillList(lEdit);
          Exit(False);
        end;
      FSecrets.DeleteSecretsWithPrefix(TRdcPasswordVault.SshJumpTargetPrefix(lEdit.Def.Id));
      lEdit.HasStoredSecret := False;
      lEdit.OriginalTarget := RdcSshJumpSecretTarget(lEdit.Def);
    end;
  for lEdit in FEdits do
    if (lEdit.NewSecret <> '') and RdcSshJumpNeedsSecret(lEdit.Def) then
    begin
      if not FSecrets.SaveSecret(RdcSshJumpSecretTarget(lEdit.Def), Format('SSH %s@%s', [lEdit.Def.UserName, lEdit.Def.Address]), lEdit.NewSecret, Format(_('Het wachtwoord voor SSH-jumphost "%s" wordt in de wachtwoordkluis opgeslagen.'), [lEdit.Def.Name])) then
      begin
        FillList(lEdit);
        MessageDlg(Format(_('Het wachtwoord voor SSH-jumphost "%s" kon niet in de wachtwoordkluis worden opgeslagen.'), [lEdit.Def.Name]), mtWarning, [mbOK], 0);
        Exit(False);
      end;
      WipeString(lEdit.NewSecret);
      lEdit.HasStoredSecret := True;
      lEdit.ClearSecret := False;
    end
    else if lEdit.ClearSecret or (not RdcSshJumpNeedsSecret(lEdit.Def) and lEdit.HasStoredSecret) then
    begin
      // Wiped, or no secret needed any more (agent, key without passphrase).
      FSecrets.DeleteSecretsWithPrefix(TRdcPasswordVault.SshJumpTargetPrefix(lEdit.Def.Id));
      lEdit.HasStoredSecret := False;
      lEdit.ClearSecret := False;
    end;
  Result := True;
end;

procedure TfrmSshJumps.ApplyToFile;
var
  lDef: TRdcSshJumpDef;
  lEdit: TRdcSshJumpEdit;
  lId: string;
  lIndex: Integer;
begin
  for lId in FDeletedIds do
  begin
    for lIndex := FFile.SshJumps.Count - 1 downto 0 do
      if SameText(FFile.SshJumps[lIndex].Id, lId) then
        FFile.SshJumps.Delete(lIndex);
    if not (Assigned(FIdInUseElsewhere) and FIdInUseElsewhere(lId)) then
      FSecrets.DeleteSecretsWithPrefix(TRdcPasswordVault.SshJumpTargetPrefix(lId));
  end;
  for lEdit in FEdits do
  begin
    lDef := FFile.FindSshJump(lEdit.Def.Id);
    if lDef = nil then
    begin
      lDef := TRdcSshJumpDef.Create;
      FFile.SshJumps.Add(lDef);
    end;
    lDef.Assign(lEdit.Def);
  end;
end;

end.
