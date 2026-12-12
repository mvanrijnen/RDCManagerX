object frmWireGuards: TfrmWireGuards
  ShowHint = True
  Left = 0
  Top = 0
  BorderStyle = bsDialog
  Caption = 'WireGuard-tunnels'
  ClientHeight = 640
  ClientWidth = 680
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
    Hint = 'Naam voor jezelf. Je kiest de tunnel op deze naam bij de route.'
    Left = 12
    Top = 180
    Width = 150
    Height = 15
    Caption = 'Naam'
  end
  object lblEndpoint: TLabel
    Hint =
      'Adres van de WireGuard-server: host:poort (bijv. vpn.voorbeeld.n' +
      'l:51820), uit [Peer] Endpoint.'
    Left = 12
    Top = 212
    Width = 150
    Height = 15
    Caption = 'Endpoint'
  end
  object lblServerKey: TLabel
    Hint =
      'Publieke sleutel van de WireGuard-server (44 tekens base64), uit' +
      ' [Peer] PublicKey. Alleen die server kan de tunnel afmaken.'
    Left = 12
    Top = 244
    Width = 150
    Height = 15
    Caption = 'Publieke sleutel server'
  end
  object lblAddresses: TLabel
    Hint =
      'Eigen adres(sen) in de tunnel, uit [Interface] Address (bijv. 10' +
      '.8.0.2/32). Meerdere scheiden met komma.'
    Left = 12
    Top = 276
    Width = 150
    Height = 15
    Caption = 'Tunneladres'
  end
  object lblAllowedIPs: TLabel
    Hint =
      'Wat via de tunnel bereikbaar is, uit [Peer] AllowedIPs (bijv. 10' +
      '.8.0.0/24, 192.168.10.0/24). Alleen servers binnen deze netwerke' +
      'n worden via de tunnel benaderd (0.0.0.0/0 = elk adres via de tu' +
      'nnel). De rest van deze pc gebruikt de tunnel nooit.'
    Left = 12
    Top = 308
    Width = 150
    Height = 15
    Caption = 'Bereikbare netwerken'
  end
  object lblDns: TLabel
    Hint =
      'DNS-server(s) in de tunnel, uit [Interface] DNS. Namen worden al' +
      'leen via deze servers opgezocht, nooit via de DNS van deze pc. L' +
      'eeg = servers alleen op IP-adres.'
    Left = 12
    Top = 340
    Width = 150
    Height = 15
    Caption = 'DNS in de tunnel'
  end
  object lblKeepAlive: TLabel
    Hint =
      'Om de hoeveel seconden een keepalive-pakket gaat, zodat NAT en f' +
      'irewalls de tunnel openhouden. Leeg = 25.'
    Left = 12
    Top = 372
    Width = 150
    Height = 15
    Caption = 'Keepalive (s)'
  end
  object lblMtu: TLabel
    Hint = 'MTU van de tunnel. Leeg = 1420.'
    Left = 300
    Top = 372
    Width = 40
    Height = 15
    Caption = 'MTU'
  end
  object lblLocalAddress: TLabel
    Hint =
      'Loopback-adres op deze pc waar de doorverbinding luistert (127.x' +
      '). Leeg = 127.0.0.2.'
    Left = 12
    Top = 404
    Width = 150
    Height = 15
    Caption = 'Lokaal adres'
  end
  object lblPublicKey: TLabel
    Hint =
      'De publieke sleutel van deze pc. Zet die op de WireGuard-server ' +
      'bij deze peer. De private sleutel staat alleen in de wachtwoordk' +
      'luis van deze pc.'
    Left = 12
    Top = 436
    Width = 150
    Height = 15
    Caption = 'Eigen publieke sleutel'
  end
  object lblPsk: TLabel
    Hint =
      'Optionele extra sleutel, uit [Peer] PresharedKey. Wordt alleen i' +
      'n de wachtwoordkluis bewaard.'
    Left = 12
    Top = 504
    Width = 150
    Height = 15
    Caption = 'Preshared key'
  end
  object lblHint: TLabel
    Left = 12
    Top = 536
    Width = 656
    Height = 48
    AutoSize = False
    Caption =
      'De tunnelinstellingen horen bij dit bestand; de sleutels staan a' +
      'lleen in de wachtwoordkluis van deze pc. Kies per server of groe' +
      'p de route "Via WireGuard-tunnel" in Eigenschappen > Route. Er i' +
      's geen stuurprogramma of beheerdersrecht nodig.'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clGrayText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
    ShowAccelChar = False
    WordWrap = True
  end
  object lvTunnels: TListView
    Hint =
      'WireGuard-tunnels van dit bestand. Kies er een per server of groe' +
      'p via Eigenschappen > Route.'
    Left = 12
    Top = 12
    Width = 560
    Height = 150
    Columns = <
      item
        Caption = 'Naam'
        Width = 180
      end
      item
        Caption = 'Endpoint'
        Width = 240
      end
      item
        Caption = 'Sleutel'
        Width = 115
      end>
    HideSelection = False
    ReadOnly = True
    RowSelect = True
    TabOrder = 0
    ViewStyle = vsReport
    OnSelectItem = lvTunnelsSelectItem
  end
  object btnAdd: TButton
    Hint = 'Een nieuwe, lege tunnel toevoegen.'
    Left = 584
    Top = 12
    Width = 84
    Height = 26
    Caption = 'Nieuw'
    TabOrder = 1
    OnClick = btnAddClick
  end
  object btnImport: TButton
    Hint =
      'Een tunnel overnemen uit een WireGuard-configuratiebestand (.con' +
      'f, zoals de WireGuard-app of de server het maakt). De private sl' +
      'eutel gaat naar de wachtwoordkluis.'
    Left = 584
    Top = 44
    Width = 84
    Height = 26
    Caption = 'Importeren...'
    TabOrder = 2
    OnClick = btnImportClick
  end
  object btnDelete: TButton
    Hint =
      'De geselecteerde tunnel verwijderen (alleen als geen route er no' +
      'g naar verwijst). De sleutels worden ook uit de kluis gewist.'
    Left = 584
    Top = 76
    Width = 84
    Height = 26
    Caption = 'Verwijderen'
    TabOrder = 3
    OnClick = btnDeleteClick
  end
  object edtName: TEdit
    Hint = 'Naam voor jezelf. Je kiest de tunnel op deze naam bij de route.'
    Left = 170
    Top = 176
    Width = 410
    Height = 23
    TabOrder = 4
    OnChange = FieldChange
  end
  object edtEndpoint: TEdit
    Hint =
      'Adres van de WireGuard-server: host:poort (bijv. vpn.voorbeeld.n' +
      'l:51820), uit [Peer] Endpoint.'
    Left = 170
    Top = 208
    Width = 410
    Height = 23
    TabOrder = 5
    OnChange = FieldChange
  end
  object edtServerKey: TEdit
    Hint =
      'Publieke sleutel van de WireGuard-server (44 tekens base64), uit' +
      ' [Peer] PublicKey. Alleen die server kan de tunnel afmaken.'
    Left = 170
    Top = 240
    Width = 410
    Height = 23
    TabOrder = 6
    OnChange = FieldChange
  end
  object edtAddresses: TEdit
    Hint =
      'Eigen adres(sen) in de tunnel, uit [Interface] Address (bijv. 10' +
      '.8.0.2/32). Meerdere scheiden met komma.'
    Left = 170
    Top = 272
    Width = 410
    Height = 23
    TabOrder = 7
    OnChange = FieldChange
  end
  object edtAllowedIPs: TEdit
    Hint =
      'Wat via de tunnel bereikbaar is, uit [Peer] AllowedIPs (bijv. 10' +
      '.8.0.0/24, 192.168.10.0/24). Alleen servers binnen deze netwerke' +
      'n worden via de tunnel benaderd (0.0.0.0/0 = elk adres via de tu' +
      'nnel). De rest van deze pc gebruikt de tunnel nooit.'
    Left = 170
    Top = 304
    Width = 410
    Height = 23
    TabOrder = 8
    OnChange = FieldChange
  end
  object edtDns: TEdit
    Hint =
      'DNS-server(s) in de tunnel, uit [Interface] DNS. Namen worden al' +
      'leen via deze servers opgezocht, nooit via de DNS van deze pc. L' +
      'eeg = servers alleen op IP-adres.'
    Left = 170
    Top = 336
    Width = 410
    Height = 23
    TabOrder = 9
    OnChange = FieldChange
  end
  object edtKeepAlive: TEdit
    Hint = 'Om de hoeveel seconden een keepalive-pakket gaat. Leeg = 25.'
    Left = 170
    Top = 368
    Width = 80
    Height = 23
    NumbersOnly = True
    TabOrder = 10
    OnChange = FieldChange
  end
  object edtMtu: TEdit
    Hint = 'MTU van de tunnel. Leeg = 1420.'
    Left = 350
    Top = 368
    Width = 80
    Height = 23
    NumbersOnly = True
    TabOrder = 11
    OnChange = FieldChange
  end
  object edtLocalAddress: TEdit
    Hint =
      'Loopback-adres op deze pc waar de doorverbinding luistert (127.x' +
      '). Leeg = 127.0.0.2.'
    Left = 170
    Top = 400
    Width = 160
    Height = 23
    TabOrder = 12
    OnChange = FieldChange
  end
  object edtPublicKey: TEdit
    Hint = 'De publieke sleutel van deze pc, voor de WireGuard-server.'
    Left = 170
    Top = 432
    Width = 410
    Height = 23
    ReadOnly = True
    TabOrder = 13
  end
  object btnGenerateKey: TButton
    Hint =
      'Een nieuw sleutelpaar voor deze pc maken. Zet daarna de publieke' +
      ' sleutel op de server.'
    Left = 170
    Top = 464
    Width = 130
    Height = 26
    Caption = 'Nieuwe sleutel'
    TabOrder = 14
    OnClick = btnGenerateKeyClick
  end
  object btnShowPublicKey: TButton
    Hint =
      'De publieke sleutel berekenen uit de private sleutel in de wacht' +
      'woordkluis (vraagt zo nodig het hoofdwachtwoord).'
    Left = 306
    Top = 464
    Width = 130
    Height = 26
    Caption = 'Tonen'
    TabOrder = 15
    OnClick = btnShowPublicKeyClick
  end
  object btnCopyPublicKey: TButton
    Hint = 'De publieke sleutel naar het klembord kopi'#235'ren.'
    Left = 442
    Top = 464
    Width = 138
    Height = 26
    Caption = 'Kopi'#235'ren'
    TabOrder = 16
    OnClick = btnCopyPublicKeyClick
  end
  object edtPsk: TEdit
    Hint =
      'Optionele preshared key (44 tekens base64). Wordt alleen in de w' +
      'achtwoordkluis bewaard.'
    Left = 170
    Top = 500
    Width = 320
    Height = 23
    PasswordChar = '*'
    TabOrder = 17
    OnChange = FieldChange
  end
  object btnClearPsk: TButton
    Hint = 'De opgeslagen preshared key verwijderen.'
    Left = 498
    Top = 499
    Width = 82
    Height = 26
    Caption = 'Wissen'
    TabOrder = 18
    OnClick = btnClearPskClick
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 586
    Width = 680
    Height = 54
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 19
    object btnOk: TButton
      Hint = 'Wijzigingen opslaan.'
      Left = 500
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
      Left = 590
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
end