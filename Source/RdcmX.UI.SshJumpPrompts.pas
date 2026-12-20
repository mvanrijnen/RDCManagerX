unit RdcmX.UI.SshJumpPrompts;

{
  Dialogs of the SSH jump host route (issue #49), built at runtime (no DFM) like RdcmX.UI.SshUserPrompt:
  - RdcApproveSshHostKey: an unknown host key, with its fingerprint, like ssh's "Are you sure you want to continue
    connecting?". The default button is Cancel; only "Trust" accepts the key (the bridge then adds it to known_hosts).
  - RdcAskSshJumpSecret: the password or key passphrase, with "Remember in the password vault" (never checked by
    default, disabled when the vault cannot store secrets).
}

interface

/// <summary>True = the user trusts this key.</summary>
function RdcApproveSshHostKey(const AJumpName, AAddress, AKeyType, AFingerprint: string): Boolean;
/// <summary>False on Cancel. The caller wipes ASecret.</summary>
function RdcAskSshJumpSecret(const ATitle, APrompt: string; ACanRemember: Boolean; out ASecret: string; out ARemember: Boolean): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.UITypes,
  Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  mvr.Core.Lang;

function NewDialog(const ACaption: string; AWidth: Integer): TForm;
begin
  Result := TForm.CreateNew(Application);
  Result.Caption := ACaption;
  Result.Position := poMainFormCenter;
  Result.BorderStyle := bsDialog;
  Result.Font.Name := 'Segoe UI';
  Result.Font.Size := 9;
  Result.ShowHint := True;
  Result.ClientWidth := Result.ScaleValue(AWidth);
end;

function AddLabel(AForm: TForm; const AText: string; var ATop: Integer; AHeight: Integer): TLabel;
begin
  Result := TLabel.Create(AForm);
  Result.Parent := AForm;
  Result.AutoSize := False;
  Result.WordWrap := True;
  Result.ShowAccelChar := False;
  Result.SetBounds(AForm.ScaleValue(12), ATop, AForm.ClientWidth - AForm.ScaleValue(24), AForm.ScaleValue(AHeight));
  Result.Caption := AText;
  Inc(ATop, AForm.ScaleValue(AHeight + 8));
end;

function AddButton(AForm: TForm; const ACaption: string; AResult: TModalResult; ALeft, ATop, AWidth: Integer): TButton;
begin
  Result := TButton.Create(AForm);
  Result.Parent := AForm;
  Result.Caption := ACaption;
  Result.ModalResult := AResult;
  Result.SetBounds(ALeft, ATop, AForm.ScaleValue(AWidth), AForm.ScaleValue(26));
end;

function RdcApproveSshHostKey(const AJumpName, AAddress, AKeyType, AFingerprint: string): Boolean;
var
  lCancel: TButton;
  lFingerprint: TEdit;
  lForm: TForm;
  lTop: Integer;
  lTrust: TButton;
begin
  lForm := NewDialog(Format(_('Onbekende hostsleutel: %s'), [AJumpName]), 520);
  try
    lTop := lForm.ScaleValue(12);
    AddLabel(lForm, Format(_('RDCManagerX kent de hostsleutel van SSH-jumphost "%s" (%s) nog niet: hij staat niet in je known_hosts.'), [AJumpName, AAddress]), lTop, 34);
    AddLabel(lForm, Format(_('Sleuteltype: %s'), [AKeyType]), lTop, 16);
    lFingerprint := TEdit.Create(lForm);
    lFingerprint.Parent := lForm;
    lFingerprint.ReadOnly := True;
    lFingerprint.Font.Name := 'Consolas';
    lFingerprint.Text := AFingerprint;
    lFingerprint.Hint := _('De vingerafdruk van de hostsleutel (SHA256). Vergelijk hem met wat de beheerder van de jumphost opgeeft (ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub).');
    lFingerprint.SetBounds(lForm.ScaleValue(12), lTop, lForm.ClientWidth - lForm.ScaleValue(24), lForm.ScaleValue(24));
    Inc(lTop, lForm.ScaleValue(34));
    AddLabel(lForm, _('Vertrouw hem alleen als deze vingerafdruk klopt met die van de jumphost (vraag het de beheerder, of kijk op de server zelf). Een onbekende sleutel kan betekenen dat iemand zich als de jumphost voordoet.' + #13#10 +
      'Na "Vertrouwen" wordt de sleutel aan known_hosts toegevoegd en volgt deze vraag niet meer; een latere wijziging van de sleutel wordt dan geweigerd.'), lTop, 84);
    lTrust := AddButton(lForm, _('Vertrouwen'), mrYes, lForm.ClientWidth - lForm.ScaleValue(12 + 92 + 8 + 92), lTop, 92);
    lTrust.Hint := _('De sleutel vertrouwen, aan known_hosts toevoegen en verbinden.');
    lCancel := AddButton(lForm, _('Annuleren'), mrCancel, lForm.ClientWidth - lForm.ScaleValue(12 + 92), lTop, 92);
    lCancel.Cancel := True;
    lCancel.Default := True;
    lForm.ClientHeight := lTop + lForm.ScaleValue(38);
    lForm.ActiveControl := lCancel;
    Result := lForm.ShowModal = mrYes;
  finally
    lForm.Free;
  end;
end;

function RdcAskSshJumpSecret(const ATitle, APrompt: string; ACanRemember: Boolean; out ASecret: string; out ARemember: Boolean): Boolean;
var
  lCancel: TButton;
  lEdit: TEdit;
  lForm: TForm;
  lOk: TButton;
  lRemember: TCheckBox;
  lTop: Integer;
begin
  ASecret := '';
  ARemember := False;
  lForm := NewDialog(ATitle, 420);
  try
    lTop := lForm.ScaleValue(12);
    AddLabel(lForm, APrompt, lTop, 34);
    lEdit := TEdit.Create(lForm);
    lEdit.Parent := lForm;
    lEdit.PasswordChar := '*';
    lEdit.Hint := _('Wordt alleen naar de jumphost gestuurd, nadat de hostsleutel is gecontroleerd. Nooit in het bestand of de log.');
    lEdit.SetBounds(lForm.ScaleValue(12), lTop, lForm.ClientWidth - lForm.ScaleValue(24), lForm.ScaleValue(24));
    Inc(lTop, lForm.ScaleValue(34));
    lRemember := TCheckBox.Create(lForm);
    lRemember.Parent := lForm;
    lRemember.SetBounds(lForm.ScaleValue(12), lTop, lForm.ClientWidth - lForm.ScaleValue(24), lForm.ScaleValue(20));
    lRemember.Caption := _('Onthouden in de wachtwoordkluis');
    lRemember.Checked := False;
    lRemember.Enabled := ACanRemember;
    if ACanRemember then
      lRemember.Hint := _('Bewaart het wachtwoord in de wachtwoordkluis van deze pc, gebonden aan deze jumphost en gebruiker.')
    else
      lRemember.Hint := _('Zet "Wachtwoorden onthouden" aan in Bestand > Opties om wachtwoorden te kunnen bewaren.');
    Inc(lTop, lForm.ScaleValue(34));
    lOk := AddButton(lForm, _('Verbinden'), mrOk, lForm.ClientWidth - lForm.ScaleValue(12 + 84 + 8 + 84), lTop, 84);
    lOk.Default := True;
    lCancel := AddButton(lForm, _('Annuleren'), mrCancel, lForm.ClientWidth - lForm.ScaleValue(12 + 84), lTop, 84);
    lCancel.Cancel := True;
    lForm.ClientHeight := lTop + lForm.ScaleValue(38);
    lForm.ActiveControl := lEdit;
    Result := lForm.ShowModal = mrOk;
    if Result then
    begin
      ASecret := lEdit.Text;
      ARemember := lRemember.Checked and ACanRemember;
    end;
    lEdit.Text := StringOfChar(' ', Length(lEdit.Text));
  finally
    lForm.Free;
  end;
end;

end.
