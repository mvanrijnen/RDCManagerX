unit RdcmX.UI.SshUserPrompt;

{
  "Login as" for an SSH server without a user name anywhere (own section, group or defaults), like PuTTY's
  "login as:" (user request 2026-12-08): without it ssh.exe silently uses the Windows user name. Only the user name;
  ssh itself asks for a password or key passphrase in the tab. "Remember" is never checked by default. Built at
  runtime (no DFM), like RdcmX.UI.PuttyImport.
}

interface

/// <summary>False on Cancel. aUserName is validated (RdcSshIsValidUser).</summary>
function RdcAskSshUserName(const aCaption, aHost: string; out aUserName: string; out aRemember: Boolean): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.UITypes,
  Vcl.Controls, Vcl.Dialogs, Vcl.ExtCtrls, Vcl.Forms, Vcl.StdCtrls,
  mvr.Core.Lang,
  RdcmX.Terminal.Commands;

type
  TRdcSshUserForm = class(TForm)
  private
    FEdit: TEdit;
    procedure FormCloseQuery(aSender: TObject; var aCanClose: Boolean);
  end;

procedure TRdcSshUserForm.FormCloseQuery(aSender: TObject; var aCanClose: Boolean);
begin
  if (ModalResult <> mrOk) or RdcSshIsValidUser(Trim(FEdit.Text)) then
    Exit;
  aCanClose := False;
  MessageDlg(_('Ongeldige gebruikersnaam: alleen letters, cijfers en . _ - @ \ (geen spaties).'), mtWarning, [mbOK], 0);
  FEdit.SetFocus;
end;

function RdcAskSshUserName(const aCaption, aHost: string; out aUserName: string; out aRemember: Boolean): Boolean;
var
  lCancel: TButton;
  lForm: TRdcSshUserForm;
  lInfo: TLabel;
  lOk: TButton;
  lRemember: TCheckBox;
  lTop: Integer;
begin
  aUserName := '';
  aRemember := False;
  lForm := TRdcSshUserForm.CreateNew(Application);
  try
    lForm.Caption := Format(_('SSH: %s'), [aCaption]);
    lForm.Position := poMainFormCenter;
    lForm.BorderStyle := bsDialog;
    lForm.Font.Name := 'Segoe UI';
    lForm.Font.Size := 9;
    lForm.ShowHint := True;
    lForm.ClientWidth := lForm.ScaleValue(400);
    lForm.OnCloseQuery := lForm.FormCloseQuery;
    lTop := lForm.ScaleValue(12);

    lInfo := TLabel.Create(lForm);
    lInfo.Parent := lForm;
    lInfo.WordWrap := True;
    lInfo.SetBounds(lForm.ScaleValue(12), lTop, lForm.ScaleValue(376), lForm.ScaleValue(32));
    lInfo.Caption := Format(_('Aanmelden als (gebruikersnaam op %s):'), [aHost]);
    Inc(lTop, lForm.ScaleValue(36));

    lForm.FEdit := TEdit.Create(lForm);
    lForm.FEdit.Parent := lForm;
    lForm.FEdit.SetBounds(lForm.ScaleValue(12), lTop, lForm.ScaleValue(376), lForm.ScaleValue(24));
    lForm.FEdit.Hint := _('De gebruikersnaam op de SSH-server. Het wachtwoord (of de wachtzin van je sleutel) vraagt ssh daarna in het tabblad; het wordt nergens bewaard.');
    Inc(lTop, lForm.ScaleValue(34));

    lRemember := TCheckBox.Create(lForm);
    lRemember.Parent := lForm;
    lRemember.SetBounds(lForm.ScaleValue(12), lTop, lForm.ScaleValue(376), lForm.ScaleValue(20));
    lRemember.Caption := _('Gebruikersnaam onthouden');
    lRemember.Hint := _('Slaat de gebruikersnaam op bij deze server (tab SSH), zodat deze vraag niet meer komt. Een gebruikersnaam voor een hele groep stel je in bij Eigenschappen van de groep, tab SSH.');
    lRemember.Checked := False;
    Inc(lTop, lForm.ScaleValue(34));

    lOk := TButton.Create(lForm);
    lOk.Parent := lForm;
    lOk.Caption := _('Verbinden');
    lOk.ModalResult := mrOk;
    lOk.Default := True;
    lOk.SetBounds(lForm.ScaleValue(212), lTop, lForm.ScaleValue(84), lForm.ScaleValue(26));

    lCancel := TButton.Create(lForm);
    lCancel.Parent := lForm;
    lCancel.Caption := _('Annuleren');
    lCancel.ModalResult := mrCancel;
    lCancel.Cancel := True;
    lCancel.SetBounds(lForm.ScaleValue(304), lTop, lForm.ScaleValue(84), lForm.ScaleValue(26));

    lForm.ClientHeight := lTop + lForm.ScaleValue(38);
    lForm.ActiveControl := lForm.FEdit;
    Result := lForm.ShowModal = mrOk;
    if Result then
    begin
      aUserName := Trim(lForm.FEdit.Text);
      aRemember := lRemember.Checked;
    end;
  finally
    lForm.Free;
  end;
end;

end.
