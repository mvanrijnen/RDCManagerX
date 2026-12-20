object frmSshJumps: TfrmSshJumps
  ShowHint = True
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = 'SSH-jumphosts'
  ClientHeight = 560
  ClientWidth = 620
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poOwnerFormCenter
  OnCloseQuery = FormCloseQuery
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 15
  object lblName: TLabel
    Hint = 'Naam voor jezelf. Je kiest de jumphost op deze naam bij de route.'
    Left = 12
    Top = 182
    Width = 32
    Height = 15
    Caption = 'Naam'
  end
  object lblHostName: TLabel
    Hint = 'Naam of IP-adres van de SSH-jumphost (bastion), zonder poort.'
    Left = 12
    Top = 214
    Width = 54
    Height = 15
    Caption = 'Jumphost'
  end
  object lblPort: TLabel
    Hint = 'SSH-poort van de jumphost. Leeg = 22.'
    Left = 400
    Top = 214
    Width = 27
    Height = 15
    Caption = 'Poort'
  end
  object lblUserName: TLabel
    Hint = 'Gebruikersnaam op de jumphost.'
    Left = 12
    Top = 246
    Width = 87
    Height = 15
    Caption = 'Gebruikersnaam'
  end
  object lblAuthMethod: TLabel
    Hint =
      'Hoe RDCManagerX zich aanmeldt bij de jumphost: met een wachtwoord, ee' +
      'n sleutelbestand of een sleutel in de OpenSSH-agent of Pageant.'
    Left = 12
    Top = 278
    Width = 87
    Height = 15
    Caption = 'Aanmeldmethode'
  end
  object lblKeyFile: TLabel
    Hint =
      'Private sleutel (OpenSSH-, PEM- of PuTTY .ppk-formaat). Alleen een lok' +
      'aal pad, bijv. ~\.ssh\id_ed25519.'
    Left = 12
    Top = 310
    Width = 81
    Height = 15
    Caption = 'Sleutelbestand'
  end
  object lblSecret: TLabel
    Hint =
      'Wachtwoord (of wachtwoordzin van de sleutel); wordt alleen in de wacht' +
      'woordkluis bewaard. Leeg = vragen bij verbinden.'
    Left = 12
    Top = 374
    Width = 70
    Height = 15
    Caption = 'Wachtwoord'
  end
  object lblHint: TLabel
    Left = 12
    Top = 410
    Width = 596
    Height = 86
    AutoSize = False
    Caption =
      'De jumphost-instellingen horen bij dit bestand; het wachtwoord staat alleen in de wachtwoordkluis van deze pc. De hostsleutel van de jumphost wordt gecontroleerd tegen je known_hosts (%USERPROFILE%\.ssh\known_hosts); een onbekende sleutel moet je eerst goedkeuren. Kies per server of groep de route "Via SSH-jumphost" in Eigenschappen > Route.'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clGrayText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
    ShowAccelChar = False
    WordWrap = True
  end
  object lvJumps: TListView
    Hint =
      'SSH-jumphosts van dit bestand. Kies er een per server of groep via Ei' +
      'genschappen > Route.'
    Left = 12
    Top = 12
    Width = 500
    Height = 156
    Columns = <
      item
        Caption = 'Naam'
        Width = 150
      end
      item
        Caption = 'Gebruiker en jumphost'
        Width = 210
      end
      item
        Caption = 'Aanmelden'
        Width = 115
      end>
    HideSelection = False
    ReadOnly = True
    RowSelect = True
    TabOrder = 0
    ViewStyle = vsReport
    OnSelectItem = lvJumpsSelectItem
  end
  object btnAdd: TButton
    Hint = 'Een nieuwe jumphost toevoegen.'
    Left = 526
    Top = 12
    Width = 82
    Height = 26
    Caption = 'Nieuw'
    TabOrder = 1
    OnClick = btnAddClick
  end
  object btnDelete: TButton
    Hint =
      'De geselecteerde jumphost verwijderen (alleen als geen route er nog na' +
      'ar verwijst).'
    Left = 526
    Top = 46
    Width = 82
    Height = 26
    Caption = 'Verwijderen'
    TabOrder = 2
    OnClick = btnDeleteClick
  end
  object edtName: TEdit
    Hint = 'Naam voor jezelf. Je kiest de jumphost op deze naam bij de route.'
    Left = 150
    Top = 178
    Width = 362
    Height = 23
    TabOrder = 3
    OnChange = FieldChange
  end
  object edtHostName: TEdit
    Hint = 'Naam of IP-adres van de SSH-jumphost (bastion), zonder poort.'
    Left = 150
    Top = 210
    Width = 236
    Height = 23
    TabOrder = 4
    TextHint = 'bastion.voorbeeld.nl'
    OnChange = FieldChange
  end
  object edtPort: TEdit
    Hint = 'SSH-poort van de jumphost. Leeg = 22.'
    Left = 440
    Top = 210
    Width = 72
    Height = 23
    NumbersOnly = True
    TabOrder = 5
    TextHint = '22'
    OnChange = FieldChange
  end
  object edtUserName: TEdit
    Hint = 'Gebruikersnaam op de jumphost.'
    Left = 150
    Top = 242
    Width = 362
    Height = 23
    TabOrder = 6
    OnChange = FieldChange
  end
  object cbAuthMethod: TComboBox
    Hint =
      'Hoe RDCManagerX zich aanmeldt bij de jumphost: met een wachtwoord, ee' +
      'n sleutelbestand of een sleutel in de OpenSSH-agent of Pageant.'
    Left = 150
    Top = 274
    Width = 362
    Height = 23
    Style = csDropDownList
    TabOrder = 7
    OnChange = FieldChange
    Items.Strings = (
      'Wachtwoord'
      'Sleutelbestand'
      'OpenSSH-agent (ssh-add)'
      'Pageant (PuTTY)')
  end
  object edtKeyFile: TEdit
    Hint =
      'Private sleutel (OpenSSH-, PEM- of PuTTY .ppk-formaat). Alleen een lok' +
      'aal pad, bijv. ~\.ssh\id_ed25519.'
    Left = 150
    Top = 306
    Width = 362
    Height = 23
    TabOrder = 8
    TextHint = '~\.ssh\id_ed25519'
    OnChange = FieldChange
  end
  object btnBrowseKey: TButton
    Hint = 'Het sleutelbestand kiezen.'
    Left = 526
    Top = 305
    Width = 82
    Height = 26
    Caption = 'Bladeren...'
    TabOrder = 9
    OnClick = btnBrowseKeyClick
  end
  object chkKeyPassphrase: TCheckBox
    Hint =
      'Het sleutelbestand is beveiligd met een wachtwoordzin; die wordt gevr' +
      'aagd bij verbinden of komt uit de wachtwoordkluis.'
    Left = 150
    Top = 340
    Width = 362
    Height = 19
    Caption = 'Sleutel heeft een wachtwoordzin'
    TabOrder = 10
    OnClick = FieldChange
  end
  object edtSecret: TEdit
    Hint =
      'Wachtwoord (of wachtwoordzin van de sleutel); wordt alleen in de wacht' +
      'woordkluis bewaard. Leeg = vragen bij verbinden.'
    Left = 150
    Top = 370
    Width = 362
    Height = 23
    PasswordChar = '*'
    TabOrder = 11
    OnChange = FieldChange
  end
  object btnClearSecret: TButton
    Hint = 'Het opgeslagen wachtwoord van deze jumphost verwijderen.'
    Left = 526
    Top = 369
    Width = 82
    Height = 26
    Caption = 'Wissen'
    TabOrder = 12
    OnClick = btnClearSecretClick
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 506
    Width = 620
    Height = 54
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 13
    object btnOk: TButton
      Hint = 'Wijzigingen opslaan.'
      Left = 440
      Top = 14
      Width = 82
      Height = 26
      Anchors = [akTop, akRight]
      Caption = 'OK'
      Default = True
      ModalResult = 1
      TabOrder = 0
    end
    object btnCancel: TButton
      Hint = 'Sluiten zonder op te slaan.'
      Left = 530
      Top = 14
      Width = 82
      Height = 26
      Anchors = [akTop, akRight]
      Cancel = True
      Caption = 'Annuleren'
      ModalResult = 2
      TabOrder = 1
    end
  end
  object dlgKeyFile: TOpenDialog
    Filter = 'Alle bestanden (*.*)|*.*'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Title = 'Sleutelbestand kiezen'
    Left = 560
    Top = 120
  end
end
