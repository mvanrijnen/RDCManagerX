unit RdcmX.Credentials;

{
  Onthouden wachtwoorden: een kluis met hoofdwachtwoord, opgeslagen in Windows Referentiebeheer. Alleen actief als
  "Onthouden van wachtwoorden toestaan" in Opties aan staat.

  Twee lagen versleuteling:
  1. Kluis: uit het hoofdwachtwoord wordt met PBKDF2-HMAC-SHA256 (cVaultIterations rondes, willekeurige salt) een
     256-bits sleutel afgeleid. Elk wachtwoord wordt met AES-256-GCM versleuteld (unieke nonce; de doelnaam is
     "authenticated data", zodat een item niet ongemerkt naar een ander account/een andere server te verplaatsen is).
  2. Windows Referentiebeheer: Windows versleutelt de opgeslagen gegevens nog eens met DPAPI (Windows-account).
  Het hoofdwachtwoord wordt nergens opgeslagen; alleen een controlewaarde (een bekende tekst, versleuteld met de
  sleutel) waarmee een ingevoerd hoofdwachtwoord gecontroleerd wordt. Zonder hoofdwachtwoord zijn de items ook
  voor software onder hetzelfde Windows-account waardeloos. Wie het hoofdwachtwoord vergeet, kan de kluis alleen
  leegmaken (Reset).

  Zolang de kluis ontgrendeld is, staat de sleutel versleuteld in het geheugen (CryptProtectMemory) en wordt hij
  alleen kort ontsleuteld voor gebruik; Lock wist hem. Wachtwoorden en sleutels worden na gebruik overschreven.

  Opslag (IRdcBlobStore): TRdcWindowsBlobStore = Referentiebeheer (generic credentials, persist LOCAL_MACHINE);
  de tests gebruiken een geheugenopslag. Items:
  - 'RDCManagerX:vault': versie(1) + iteraties(4) + salt(16) + versleutelde controlewaarde.
  - 'RDCManagerX:account:<domein\gebruiker>' / 'RDCManagerX:server:<host>:<gebruiker>': versie(1) + versleuteld
    wachtwoord. Per account; lokale accounts per server (zie TargetFor).
    Account passwords are bound to approved hosts: the encrypted payload holds the password plus the list of host keys
    (DirectHostKey/TailnetHostKey/ViaGatewayHostKey) it may be sent to, so the list is confidential and bound to the
    target name (AAD). A file pointing the same account at another host does not get the password without asking
    (LoadApproved). Payload: #0 #3, then length-prefixed UTF-8 password, count, 12 bytes per host (start of the SHA-256
    of its key): Credential Manager takes at most 2560 bytes per item, which is room for about 200 hosts; beyond that
    the oldest approvals are dropped (asked again). Payload #0 #2 (length-prefixed full host keys) is still read.
    Items from before this (plain UTF-8 password) have an empty list: their first use per host asks too.
  - 'RDCManagerX:tailnet:<id>:authkey' / ':statekey' en 'RDCManagerX:gateway:<id>': zelfde formaat, voor de auth key
    en state-sleutel van een Tailscale-netwerk en het wachtwoord van een gateway. Vallen onder hetzelfde
    hoofdwachtwoord (opnieuw versleutelen, kluis legen).
}

interface

uses
  Winapi.Windows,
  System.SysUtils,
  RdcmX.Model;

const
  cRdcVaultTarget = 'RDCManagerX:vault';
  cRdcMinMasterPasswordLength = 16;

type
  /// <summary>A host a remembered account password would be sent to. Key goes into the approval list,
  /// Display into the question to the user.</summary>
  TRdcHostRef = record
    Key: string;
    Display: string;
    class function Create(const AKey, ADisplay: string): TRdcHostRef; static;
  end;

  /// <summary>Asks whether the remembered password may be used for these not yet approved hosts (default: no).</summary>
  TRdcApproveHostsFunc = reference to function(const AMissing: TArray<TRdcHostRef>): Boolean;

  /// <summary>Outcome of ChangeMasterPassword. crStoreError: nothing changed (a read/write failed, or another instance
  /// is changing it). crInconsistent: copying and rolling back both failed; the vault is locked, the next start
  /// finishes the change (RecoverInterruptedChange).</summary>
  TRdcChangeResult = (crOk, crWrongPassword, crStoreError, crInconsistent);

  /// <summary>rlrNone: nothing stored, vault locked or unreadable; rlrDeclined: the user did not approve a host.</summary>
  TRdcLoadResult = (rlrNone, rlrDeclined, rlrLoaded);

  /// <summary>Outcome of reading one item. rsrError (the store itself failed) is never the same as "nothing stored":
  /// nothing may be deleted or replaced because of it (#83).</summary>
  TRdcStoreRead = (rsrFound, rsrMissing, rsrError);

  /// <summary>Is there a vault? rvsUnknown: the store could not be read.</summary>
  TRdcVaultState = (rvsNone, rvsPresent, rvsUnknown);

  /// <summary>Opslag van binaire items op doelnaam (Windows Referentiebeheer, of in het geheugen voor tests).</summary>
  IRdcBlobStore = interface
    ['{6B8E0F55-3A3B-4C51-9C55-2E2C2E7E1A01}']
    function Read(const ATarget: string; out AData: TBytes): TRdcStoreRead;
    function Write(const ATarget, AUserName: string; const AData: TBytes): Boolean;
    procedure Delete(const ATarget: string);
    /// <summary>Alle doelnamen die met APrefix beginnen. False: the store could not be read.</summary>
    function Targets(const APrefix: string; out ATargets: TArray<string>): Boolean;
  end;

  /// <summary>Toegang tot de kluis voor andere schermen (beheer van Tailscale-netwerken en gateways); het
  /// hoofdvenster implementeert dit en vraagt zo nodig het hoofdwachtwoord.</summary>
  IRdcSecretAccess = interface
    ['{0E7E6C3A-5B7D-4F44-9D3C-7A1E2B9C4D10}']
    /// <summary>True als geheimen bewaard kunnen worden ("Wachtwoorden onthouden" aan en een kluis aanwezig).</summary>
    function CanStoreSecrets: Boolean;
    /// <summary>False only when there certainly is no such secret. When the store cannot be read this is True and
    /// LoadSecret fails, so a caller never replaces a secret because of a read error.</summary>
    function HasSecret(const ATarget: string): Boolean;
    /// <summary>Ontgrendelt zo nodig (AReason in de vraag om het hoofdwachtwoord). False als er niets is of bij annuleren.</summary>
    function LoadSecret(const ATarget, AReason: string; out ASecret: string): Boolean;
    function SaveSecret(const ATarget, AAccount, ASecret, AReason: string): Boolean;
    procedure DeleteSecret(const ATarget: string);
    /// <summary>Alle geheimen waarvan de doelnaam met APrefix begint (bijv. alles van één netwerk).</summary>
    procedure DeleteSecretsWithPrefix(const APrefix: string);
  end;

  TRdcWindowsBlobStore = class(TInterfacedObject, IRdcBlobStore)
  public
    function Read(const ATarget: string; out AData: TBytes): TRdcStoreRead;
    function Write(const ATarget, AUserName: string; const AData: TBytes): Boolean;
    procedure Delete(const ATarget: string);
    function Targets(const APrefix: string; out ATargets: TArray<string>): Boolean;
  end;

  TRdcPasswordVault = class
  private
    FStore: IRdcBlobStore;
    FIterations: Cardinal;
    FKey: TBytes; // versleuteld in het geheugen (CryptProtectMemory) zolang ontgrendeld
    FLastUse: TDateTime;
    FLastChangeResult: TRdcChangeResult;
    class var FChangeMutexName: string;
    class constructor CreateClass;
    function DeriveAndCheck(const AMasterPassword: string; out AKey: TBytes): Boolean;
    function KeyMatchesStore(const AKey: TBytes): Boolean;
    function WriteItem(const AKey: TBytes; const ATarget, AAccount: string; const AData: TBytes): Boolean;
    function BuildVaultItem(const AKey: TBytes; const ASalt: TBytes; AIterations: Cardinal): TBytes;
    function WriteVaultItem(const AKey: TBytes; const ASalt: TBytes; AIterations: Cardinal): Boolean;
    function SealPassword(const AKey: TBytes; const ATarget, APassword: string): TBytes;
    function SealBytes(const AKey: TBytes; const ATarget: string; const APlain: TBytes): TBytes;
    function OpenBytes(const AKey: TBytes; const ATarget: string; const AData: TBytes; out APlain: TBytes): Boolean;
    function OpenPassword(const AKey: TBytes; const ATarget: string; const AData: TBytes; out APassword: string): Boolean;
    function OpenAccount(const ATarget: string; out APassword: string; out AHostHashes: TArray<string>): Boolean;
    function SealAccount(const ATarget, AAccount, APassword: string; const AHostHashes: TArray<string>): Boolean;
    function StagedTargets(out ATargets: TArray<string>): Boolean;
    function CommitStaged: Boolean;
    procedure DeleteStaged;
    procedure RecoverInterruptedChange;
    function RecoverStaging: Boolean;
    function DoChangeMasterPassword(const AOldMasterPassword, ANewMasterPassword: string): TRdcChangeResult;
    function PasswordTargets(out ATargets: TArray<string>): Boolean;
    function UseKey: TBytes;
    procedure ReleaseKey(var AKey: TBytes);
    procedure SetKey(var AKey: TBytes);
  public
    /// <summary>AIterations: PBKDF2-rondes voor een NIEUWE kluis (tests gebruiken minder).
    /// Finishes or discards a master password change that was interrupted (see ChangeMasterPassword).</summary>
    constructor Create(const AStore: IRdcBlobStore; AIterations: Cardinal = 0);
    destructor Destroy; override;
    /// <summary>Doelnaam voor dit account op deze server: per account, lokale accounts per server.</summary>
    class function TargetFor(const AServerHost, ADomain, AUserName: string): string; static;
    /// <summary>Doelnamen voor de geheimen van Tailscale-netwerken en gateways. De definities staan in het bestand,
    /// de geheimen alleen hier, op id ÉN gebonden aan de server waarvoor ze gelden (control URL resp. gateway
    /// host:poort, als hash in de naam). Een (gemanipuleerd) bestand met hetzelfde id maar een andere server vindt
    /// het geheim dus niet en kan het niet naar een vreemde server laten sturen.</summary>
    class function TailnetAuthKeyTarget(const ATailnetId, AControlUrl: string): string; static;
    class function TailnetStateKeyTarget(const ATailnetId, AControlUrl: string): string; static;
    class function TailnetTargetPrefix(const ATailnetId: string): string; static;
    /// <summary>Key for client-side settings of a tailnet (id + hash of the control URL), as for its secrets: a file
    /// with the same id but another control server does not get them.</summary>
    class function TailnetBindingKey(const ATailnetId, AControlUrl: string): string; static;
    class function GatewayTarget(const AGatewayId, AGatewayAddress: string): string; static;
    class function GatewayTargetPrefix(const AGatewayId: string): string; static;
    /// <summary>The private key and preshared key of a WireGuard tunnel: bound to id, endpoint and the server's public
    /// key, so a file that keeps the id but points to another server does not get them.</summary>
    class function WireGuardKeyTarget(const AId, AEndpoint, AServerPublicKey: string): string; static;
    class function WireGuardPskTarget(const AId, AEndpoint, AServerPublicKey: string): string; static;
    class function WireGuardTargetPrefix(const AId: string): string; static;
    /// <summary>The password (or key passphrase, APassphrase) of an SSH jump host (issue #49): bound to id, host:port
    /// and user, so a file that keeps the id but points to another host or account does not get it.</summary>
    class function SshJumpSecretTarget(const AId, AAddress, AUser: string; APassphrase: Boolean): string; static;
    class function SshJumpTargetPrefix(const AId: string): string; static;
    /// <summary>Approval keys for the hosts an account password goes to: the RDP server on route Direct or Gateway,
    /// the device in a tailnet (its MagicDNS FQDN as resolved by the bridge, bound to the control server (hash of the
    /// normalized control URL) and the tailnet's MagicDNS suffix: another tailnet with the same names is another key,
    /// also on the same control server, and a Headscale server that claims the same suffix as well), and
    /// a server reached through an RD Gateway: the gateway sees the connection whatever credSharing says, so the
    /// combination gateway + server is a host of its own.</summary>
    class function DirectHostKey(const AHost: string): string; static;
    class function TailnetHostKey(const AControlUrl, ATailnetSuffix, ADeviceFqdn: string): string; static;
    class function ViaGatewayHostKey(const AGatewayAddress, AHost: string): string; static;
    /// <summary>A server reached through a WireGuard tunnel: bound to the tunnel server's public key (only the holder
    /// of its private key completes the handshake) and the target address inside the tunnel.</summary>
    class function WireGuardHostKey(const AServerPublicKey, ATargetIp: string): string; static;
    /// <summary>A server reached through an SSH jump host: bound to the jump host's key (SHA256 fingerprint, checked
    /// against known_hosts before anything is sent) and the target as the jump host reaches it.</summary>
    class function SshJumpHostKey(const AJumpHostKey, ATarget: string): string; static;
    /// <summary>AuthenticationLevel to use (0 = connect without warning, 1 = do not connect when server
    /// authentication fails, 2 = warn). With a password from the vault: a route that connects to the server itself
    /// (Direct, Gateway) always 1, whatever the file says; a route that connects to a local forward (ALocalEndpoint:
    /// Tailscale and other tunnel routes) at least 2 (the connection goes to 127.0.0.x, so the certificate name never
    /// matches; the route restricts the target itself). A typed password keeps the file's level.</summary>
    class function AuthenticationLevelFor(ALevel: Cardinal; AFromVault, ALocalEndpoint: Boolean): Cardinal; static;
    /// <summary>Control URL zoals die voor de binding telt (kleine letters, zonder / aan het eind; leeg = Tailscale).</summary>
    class function NormalizeControlUrl(const AControlUrl: string): string; static;
    /// <summary>Heeft het hoofdwachtwoord voldoende lengte?</summary>
    class function IsStrongEnough(const AMasterPassword: string): Boolean; static;
    /// <summary>Is AMasterPassword usable as master password? At least cRdcMinMasterPasswordLength characters, and
    /// not an obvious pattern: few different characters, a repeated block, a keyboard or alphabet run, or a common
    /// word with only digits and punctuation around it. No composition rules (they make passwords predictable, not
    /// stronger). AReason: why not (UI text).</summary>
    class function CheckMasterPassword(const AMasterPassword: string; out AReason: string): Boolean; static;
    function State: TRdcVaultState;
    /// <summary>State = rvsPresent. Not True is no reason to wipe anything: check State = rvsNone for that.</summary>
    function IsInitialized: Boolean;
    function IsUnlocked: Boolean;
    /// <summary>Nieuwe kluis met dit hoofdwachtwoord; bestaande items (ook van een oude kluis) worden gewist. Ontgrendelt.
    /// False, with nothing changed, when the store cannot be read.</summary>
    function Initialize(const AMasterPassword: string): Boolean;
    /// <summary>False bij een verkeerd hoofdwachtwoord.</summary>
    function Unlock(const AMasterPassword: string): Boolean;
    procedure Lock;
    /// <summary>Is er een wachtwoord voor deze doelnaam (zonder te ontsleutelen)? Also True when the store cannot be
    /// read (see IRdcSecretAccess.HasSecret).</summary>
    function HasPassword(const ATarget: string): Boolean;
    /// <summary>Vereist een ontgrendelde kluis. False als er niets is of het item niet te ontsleutelen is.</summary>
    function TryLoad(const ATarget: string; out APassword: string): Boolean;
    /// <summary>Vereist een ontgrendelde kluis.</summary>
    function Save(const ATarget, AAccount, APassword: string): Boolean;
    /// <summary>Saves an account password the user typed for these hosts: they are approved, together with the hosts
    /// approved before (if the existing item is readable). Requires an unlocked vault.</summary>
    function SaveAccount(const ATarget, AAccount, APassword: string; const AHosts: TArray<TRdcHostRef>): Boolean;
    /// <summary>The hosts in AHosts that are not approved for this item yet (all of them for an old item).
    /// Requires an unlocked vault; empty when there is no readable item.</summary>
    function MissingHosts(const ATarget: string; const AHosts: TArray<TRdcHostRef>): TArray<TRdcHostRef>;
    /// <summary>Adds hosts to the approval list. Requires an unlocked vault.</summary>
    function ApproveHosts(const ATarget, AAccount: string; const AHosts: TArray<TRdcHostRef>): Boolean;
    /// <summary>The account password for these hosts. Hosts not approved yet are offered to AAsk once (all in one
    /// question); approved ones are added to the list, declined means rlrDeclined and no password.</summary>
    function LoadApproved(const ATarget, AAccount: string; const AHosts: TArray<TRdcHostRef>; const AAsk: TRdcApproveHostsFunc; out APassword: string): TRdcLoadResult;
    procedure Delete(const ATarget: string);
    /// <summary>Alle items waarvan de doelnaam met APrefix begint (nooit de kluis zelf).</summary>
    procedure DeleteByPrefix(const APrefix: string);
    /// <summary>Aantal onthouden wachtwoorden.</summary>
    function Count: Integer;
    /// <summary>Kluis en alle wachtwoorden verwijderen; vergrendelt. Geeft het aantal verwijderde wachtwoorden;
    /// -1 (nothing removed) when the store cannot be read.</summary>
    function Reset: Integer;
    /// <summary>Alle wachtwoorden opnieuw versleutelen met een nieuw hoofdwachtwoord. False bij een verkeerd oud
    /// hoofdwachtwoord, or when the store refuses a write: then nothing has changed.
    /// Two phases: every item is first re-encrypted under a staging name (any failure: staging removed, old vault
    /// untouched); then the new vault item is written (the commit point) and the staged items are copied over the
    /// real ones. A crash after the commit point is finished by RecoverInterruptedChange at the next start.</summary>
    function ChangeMasterPassword(const AOldMasterPassword, ANewMasterPassword: string): Boolean;
    /// <summary>Tijdstip van het laatste gebruik (voor automatisch vergrendelen).</summary>
    property LastUse: TDateTime read FLastUse;
    /// <summary>Why the last ChangeMasterPassword returned False.</summary>
    property LastChangeResult: TRdcChangeResult read FLastChangeResult;
    /// <summary>Named mutex held during a master password change (and taken by the recovery at startup, which is
    /// skipped while another instance holds it). Tests use their own name.</summary>
    class property ChangeMutexName: string read FChangeMutexName write FChangeMutexName;
  end;

/// <summary>Inhoud van een string (bijv. een wachtwoord) overschrijven en de string leegmaken.</summary>
procedure WipeString(var AValue: string);

implementation

uses
  System.Hash,
  mvr.Core.Lang,
  RdcmX.Crypto;

const
  CRED_TYPE_GENERIC = 1;
  CRED_PERSIST_LOCAL_MACHINE = 2;
  ERROR_NOT_FOUND = 1168; // winerror.h; not in Winapi.Windows
  cTargetPrefix = 'RDCManagerX:';
  cComment = 'RDCManagerX (versleuteld met hoofdwachtwoord)';
  cFormatVersion = 1;
  cVaultIterations = 600000; // PBKDF2-HMAC-SHA256, OWASP-advies
  cVaultCheckText = 'RDCManagerX-kluis-v1';
  // Staging area of ChangeMasterPassword: never counted as a password, never loaded.
  cStagingPrefix = cTargetPrefix + '~staging:';
  cStagedVaultTarget = cStagingPrefix + 'vault';

type
  // CREDENTIALW uit wincred.h (natuurlijke uitlijning).
  TCredentialW = record
    Flags: DWORD;
    CredType: DWORD;
    TargetName: PWideChar;
    Comment: PWideChar;
    LastWritten: TFileTime;
    CredentialBlobSize: DWORD;
    CredentialBlob: PByte;
    Persist: DWORD;
    AttributeCount: DWORD;
    Attributes: Pointer;
    TargetAlias: PWideChar;
    UserName: PWideChar;
  end;
  PCredentialW = ^TCredentialW;
  TCredentialArray = array[0..(MaxInt div SizeOf(PCredentialW)) - 1] of PCredentialW;
  PCredentialArray = ^TCredentialArray;

function CredWriteW(ACredential: PCredentialW; AFlags: DWORD): BOOL; stdcall; external advapi32 name 'CredWriteW';
function CredReadW(ATargetName: PWideChar; AType: DWORD; AFlags: DWORD; out ACredential: PCredentialW): BOOL; stdcall; external advapi32 name 'CredReadW';
function CredDeleteW(ATargetName: PWideChar; AType: DWORD; AFlags: DWORD): BOOL; stdcall; external advapi32 name 'CredDeleteW';
function CredEnumerateW(AFilter: PWideChar; AFlags: DWORD; out ACount: DWORD; out ACredentials: PCredentialArray): BOOL; stdcall; external advapi32 name 'CredEnumerateW';
procedure CredFree(ABuffer: Pointer); stdcall; external advapi32 name 'CredFree';

procedure WipeString(var AValue: string);
begin
  if AValue = '' then
    Exit;
  UniqueString(AValue);
  FillChar(PChar(AValue)^, Length(AValue) * SizeOf(Char), 0);
  AValue := '';
end;

function ShortHostName(const AHost: string): string;
var
  lDot: Integer;
begin
  Result := Trim(AHost);
  lDot := Pos('.', Result);
  if lDot > 0 then
    Result := Copy(Result, 1, lDot - 1);
end;

function Utf8(const AText: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(AText);
end;

const
  cAccountPayloadMarker = 0;
  cAccountPayloadVersion = 3;
  cAccountPayloadFullKeys = 2; // older items: the host keys in full
  cHostHashSize = 12;
  cMaxBlobSize = 5 * 512;      // CRED_MAX_CREDENTIAL_BLOB_SIZE
  cSealOverhead = 1 + cRdcNonceSize + cRdcTagSize;

/// <summary>What the approval list holds for a host key: the first cHostHashSize bytes of its SHA-256, as hex (96 bits:
/// nobody finds another host name with the same value).</summary>
function HostHash(const AKey: string): string;
begin
  Result := Copy(THashSHA2.GetHashString(LowerCase(AKey), THashSHA2.TSHA2Version.SHA256), 1, 2 * cHostHashSize);
end;

procedure AppendBytes(var ABuffer: TBytes; const AData: TBytes);
var
  lLength: Cardinal;
  lOffset: Integer;
begin
  lLength := Length(AData);
  lOffset := Length(ABuffer);
  SetLength(ABuffer, lOffset + SizeOf(Cardinal) + Integer(lLength));
  Move(lLength, ABuffer[lOffset], SizeOf(Cardinal));
  if lLength > 0 then
    Move(AData[0], ABuffer[lOffset + SizeOf(Cardinal)], lLength);
end;

function ReadBytes(const ABuffer: TBytes; var AOffset: Integer; out AData: TBytes): Boolean;
var
  lLength: Cardinal;
begin
  AData := nil;
  Result := AOffset + SizeOf(Cardinal) <= Length(ABuffer);
  if not Result then
    Exit;
  Move(ABuffer[AOffset], lLength, SizeOf(Cardinal));
  Inc(AOffset, SizeOf(Cardinal));
  Result := Int64(AOffset) + lLength <= Length(ABuffer);
  if Result then
  begin
    AData := Copy(ABuffer, AOffset, lLength);
    Inc(AOffset, lLength);
  end;
end;

function EncodeAccountPayload(const APassword: string; const AHostHashes: TArray<string>): TBytes;
var
  lByte: Integer;
  lCount: Cardinal;
  lFirst: Integer;
  lIndex: Integer;
  lOffset: Integer;
  lPassword: TBytes;
  lRoom: Integer;
begin
  Result := TBytes.Create(cAccountPayloadMarker, cAccountPayloadVersion);
  lPassword := TEncoding.UTF8.GetBytes(APassword);
  try
    AppendBytes(Result, lPassword);
  finally
    WipeBytes(lPassword);
  end;
  // Newest approvals last: when the item is full the oldest ones are dropped.
  lRoom := (cMaxBlobSize - cSealOverhead - Length(Result) - SizeOf(Cardinal)) div cHostHashSize;
  lFirst := 0;
  if Length(AHostHashes) > lRoom then
    lFirst := Length(AHostHashes) - lRoom;
  if lFirst > Length(AHostHashes) then
    lFirst := Length(AHostHashes);
  lCount := Length(AHostHashes) - lFirst;
  lOffset := Length(Result);
  SetLength(Result, lOffset + SizeOf(Cardinal) + Integer(lCount) * cHostHashSize);
  Move(lCount, Result[lOffset], SizeOf(Cardinal));
  Inc(lOffset, SizeOf(Cardinal));
  for lIndex := lFirst to High(AHostHashes) do
    for lByte := 0 to cHostHashSize - 1 do
    begin
      Result[lOffset] := StrToInt('$' + Copy(AHostHashes[lIndex], 1 + 2 * lByte, 2));
      Inc(lOffset);
    end;
end;

function DecodeAccountPayload(const APlain: TBytes; out APassword: string; out AHostHashes: TArray<string>): Boolean;
var
  lByte: Integer;
  lCount: Cardinal;
  lData: TBytes;
  lHash: string;
  lIndex: Cardinal;
  lOffset: Integer;
begin
  APassword := '';
  AHostHashes := [];
  Result := False;
  try
    if (Length(APlain) < 2) or (APlain[0] <> cAccountPayloadMarker) then
    begin
      // Old item: the whole payload is the password, nothing approved yet.
      APassword := TEncoding.UTF8.GetString(APlain);
      Exit(APassword <> '');
    end;
    if not (APlain[1] in [cAccountPayloadVersion, cAccountPayloadFullKeys]) then
      Exit;
    lOffset := 2;
    if not ReadBytes(APlain, lOffset, lData) then
      Exit;
    APassword := TEncoding.UTF8.GetString(lData);
    WipeBytes(lData);
    if lOffset + SizeOf(Cardinal) > Length(APlain) then
      Exit;
    Move(APlain[lOffset], lCount, SizeOf(Cardinal));
    Inc(lOffset, SizeOf(Cardinal));
    if lCount > 10000 then
      Exit;
    if (APlain[1] = cAccountPayloadVersion) and (lOffset + Integer(lCount) * cHostHashSize > Length(APlain)) then
      Exit;
    for lIndex := 1 to lCount do
      if APlain[1] = cAccountPayloadFullKeys then
      begin
        if not ReadBytes(APlain, lOffset, lData) then
          Exit;
        AHostHashes := AHostHashes + [HostHash(TEncoding.UTF8.GetString(lData))];
      end
      else
      begin
        lHash := '';
        for lByte := 0 to cHostHashSize - 1 do
          lHash := lHash + IntToHex(APlain[lOffset + lByte], 2);
        Inc(lOffset, cHostHashSize);
        AHostHashes := AHostHashes + [LowerCase(lHash)];
      end;
    Result := APassword <> '';
  finally
    // A payload that breaks off halfway must not leave the password behind.
    if not Result then
    begin
      WipeString(APassword);
      AHostHashes := [];
    end;
  end;
end;

function IsApproved(const AHashes: TArray<string>; const AKey: string): Boolean;
var
  lApproved: string;
  lHash: string;
begin
  lHash := HostHash(AKey);
  for lApproved in AHashes do
    if lApproved = lHash then
      Exit(True);
  Result := False;
end;

{ TRdcHostRef }

class function TRdcHostRef.Create(const AKey, ADisplay: string): TRdcHostRef;
begin
  Result.Key := AKey;
  Result.Display := ADisplay;
end;

function TargetAad(const ATarget: string): TBytes;
begin
  // Referentiebeheer vergelijkt doelnamen zonder hoofdlettergevoeligheid (en Enumerate kan een andere schrijfwijze
  // teruggeven): de AAD is daarom de doelnaam in kleine letters.
  Result := Utf8(LowerCase(ATarget));
end;

{ TRdcWindowsBlobStore }

function StoreReadError: TRdcStoreRead;
begin
  // Any other error (no logon session, a damaged credential file, access denied) says nothing about what is stored.
  if GetLastError = ERROR_NOT_FOUND then
    Result := rsrMissing
  else
    Result := rsrError;
end;

function TRdcWindowsBlobStore.Read(const ATarget: string; out AData: TBytes): TRdcStoreRead;
var
  lCredential: PCredentialW;
begin
  AData := nil;
  if not CredReadW(PWideChar(ATarget), CRED_TYPE_GENERIC, 0, lCredential) then
    Exit(StoreReadError);
  Result := rsrFound;
  try
    SetLength(AData, lCredential.CredentialBlobSize);
    if lCredential.CredentialBlobSize > 0 then
    begin
      Move(lCredential.CredentialBlob^, AData[0], lCredential.CredentialBlobSize);
      FillChar(lCredential.CredentialBlob^, lCredential.CredentialBlobSize, 0);
    end;
  finally
    CredFree(lCredential);
  end;
end;

function TRdcWindowsBlobStore.Write(const ATarget, AUserName: string; const AData: TBytes): Boolean;
var
  lCredential: TCredentialW;
begin
  FillChar(lCredential, SizeOf(lCredential), 0);
  lCredential.CredType := CRED_TYPE_GENERIC;
  lCredential.TargetName := PWideChar(ATarget);
  lCredential.Comment := PWideChar(cComment);
  lCredential.CredentialBlobSize := Length(AData);
  if Length(AData) > 0 then
    lCredential.CredentialBlob := @AData[0];
  lCredential.Persist := CRED_PERSIST_LOCAL_MACHINE;
  lCredential.UserName := PWideChar(AUserName);
  Result := CredWriteW(@lCredential, 0);
end;

procedure TRdcWindowsBlobStore.Delete(const ATarget: string);
begin
  CredDeleteW(PWideChar(ATarget), CRED_TYPE_GENERIC, 0);
end;

function TRdcWindowsBlobStore.Targets(const APrefix: string; out ATargets: TArray<string>): Boolean;
var
  lCount: DWORD;
  lCredentials: PCredentialArray;
  lIndex: Integer;
begin
  ATargets := [];
  if not CredEnumerateW(PWideChar(APrefix + '*'), 0, lCount, lCredentials) then
    Exit(StoreReadError = rsrMissing);
  Result := True;
  try
    for lIndex := 0 to Integer(lCount) - 1 do
      ATargets := ATargets + [string(lCredentials[lIndex].TargetName)];
  finally
    CredFree(lCredentials);
  end;
end;

{ TRdcPasswordVault }

function ConvertSidToStringSidW(ASid: PSID; out AStringSid: PWideChar): BOOL; stdcall; external advapi32 name 'ConvertSidToStringSidW';

function CurrentUserSid: string;
var
  lBuffer: TBytes;
  lSize: DWORD;
  lText: PWideChar;
  lToken: THandle;
begin
  Result := '';
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, lToken) then
    Exit;
  try
    lSize := 0;
    GetTokenInformation(lToken, TokenUser, nil, 0, lSize);
    if lSize = 0 then
      Exit;
    SetLength(lBuffer, lSize);
    if not GetTokenInformation(lToken, TokenUser, @lBuffer[0], lSize, lSize) then
      Exit;
    if ConvertSidToStringSidW(PTokenUser(@lBuffer[0]).User.Sid, lText) then
    begin
      Result := lText;
      LocalFree(HLOCAL(lText));
    end;
  finally
    CloseHandle(lToken);
  end;
end;

class constructor TRdcPasswordVault.CreateClass;
var
  lSid: string;
begin
  // Global and per user: the same user on the console and over RDP (two logon sessions) shares one Credential
  // Manager, so a Local\ mutex would not keep them apart (third security review).
  lSid := CurrentUserSid;
  if lSid <> '' then
    FChangeMutexName := 'Global\RDCManagerX.VaultChange.' + lSid
  else
    FChangeMutexName := 'Local\RDCManagerX.VaultChange';
end;

constructor TRdcPasswordVault.Create(const AStore: IRdcBlobStore; AIterations: Cardinal);
begin
  inherited Create;
  FStore := AStore;
  if AIterations = 0 then
    FIterations := cVaultIterations
  else
    FIterations := AIterations;
  RecoverInterruptedChange;
end;

destructor TRdcPasswordVault.Destroy;
begin
  Lock;
  inherited Destroy;
end;

class function TRdcPasswordVault.TargetFor(const AServerHost, ADomain, AUserName: string): string;
var
  lDomain: string;
  lUser: string;
begin
  lDomain := Trim(ADomain);
  lUser := Trim(AUserName);
  if Pos('@', lUser) > 0 then
    Result := cTargetPrefix + 'account:' + LowerCase(lUser)
  else if (lDomain = '') or (lDomain = '.') or SameText(lDomain, ShortHostName(AServerHost)) or SameText(lDomain, Trim(AServerHost)) then
    Result := cTargetPrefix + 'server:' + LowerCase(Trim(AServerHost)) + ':' + LowerCase(lUser)
  else
    Result := cTargetPrefix + 'account:' + LowerCase(lDomain + '\' + lUser);
end;

function BindingHash(const AValue: string): string;
begin
  // Eerste 16 hex-tekens van SHA-256: genoeg om servers te onderscheiden, kort genoeg voor een doelnaam.
  Result := Copy(THashSHA2.GetHashString(AValue, THashSHA2.TSHA2Version.SHA256), 1, 16);
end;

class function TRdcPasswordVault.NormalizeControlUrl(const AControlUrl: string): string;
begin
  Result := LowerCase(Trim(AControlUrl));
  while Result.EndsWith('/') do
    Result := Copy(Result, 1, Length(Result) - 1);
end;

class function TRdcPasswordVault.TailnetTargetPrefix(const ATailnetId: string): string;
begin
  Result := cTargetPrefix + 'tailnet:' + LowerCase(Trim(ATailnetId)) + ':';
end;

class function TRdcPasswordVault.TailnetBindingKey(const ATailnetId, AControlUrl: string): string;
begin
  Result := LowerCase(Trim(ATailnetId)) + ':' + BindingHash(NormalizeControlUrl(AControlUrl));
end;

class function TRdcPasswordVault.TailnetAuthKeyTarget(const ATailnetId, AControlUrl: string): string;
begin
  Result := TailnetTargetPrefix(ATailnetId) + BindingHash(NormalizeControlUrl(AControlUrl)) + ':authkey';
end;

class function TRdcPasswordVault.TailnetStateKeyTarget(const ATailnetId, AControlUrl: string): string;
begin
  Result := TailnetTargetPrefix(ATailnetId) + BindingHash(NormalizeControlUrl(AControlUrl)) + ':statekey';
end;

class function TRdcPasswordVault.GatewayTargetPrefix(const AGatewayId: string): string;
begin
  Result := cTargetPrefix + 'gateway:' + LowerCase(Trim(AGatewayId)) + ':';
end;

class function TRdcPasswordVault.GatewayTarget(const AGatewayId, AGatewayAddress: string): string;
begin
  Result := GatewayTargetPrefix(AGatewayId) + BindingHash(LowerCase(Trim(AGatewayAddress)));
end;

class function TRdcPasswordVault.WireGuardTargetPrefix(const AId: string): string;
begin
  Result := cTargetPrefix + 'wireguard:' + LowerCase(Trim(AId)) + ':';
end;

class function TRdcPasswordVault.WireGuardKeyTarget(const AId, AEndpoint, AServerPublicKey: string): string;
begin
  // The public key is case-sensitive base64: not lowercased.
  Result := WireGuardTargetPrefix(AId) + BindingHash(LowerCase(Trim(AEndpoint)) + '|' + Trim(AServerPublicKey)) + ':privatekey';
end;

class function TRdcPasswordVault.WireGuardPskTarget(const AId, AEndpoint, AServerPublicKey: string): string;
begin
  Result := WireGuardTargetPrefix(AId) + BindingHash(LowerCase(Trim(AEndpoint)) + '|' + Trim(AServerPublicKey)) + ':psk';
end;

class function TRdcPasswordVault.SshJumpTargetPrefix(const AId: string): string;
begin
  Result := cTargetPrefix + 'sshjump:' + LowerCase(Trim(AId)) + ':';
end;

class function TRdcPasswordVault.SshJumpSecretTarget(const AId, AAddress, AUser: string; APassphrase: Boolean): string;
const
  cKinds: array[Boolean] of string = (':password', ':passphrase');
begin
  // The user name is case-sensitive on most SSH servers: not lowercased.
  Result := SshJumpTargetPrefix(AId) + BindingHash(LowerCase(Trim(AAddress)) + '|' + Trim(AUser)) + cKinds[APassphrase];
end;

class function TRdcPasswordVault.SshJumpHostKey(const AJumpHostKey, ATarget: string): string;
begin
  // The fingerprint is case-sensitive base64: not lowercased.
  Result := 'ssh:' + BindingHash(Trim(AJumpHostKey)) + ':' + LowerCase(Trim(ATarget));
end;

class function TRdcPasswordVault.WireGuardHostKey(const AServerPublicKey, ATargetIp: string): string;
begin
  Result := 'wg:' + BindingHash(Trim(AServerPublicKey)) + ':' + LowerCase(Trim(ATargetIp));
end;

class function TRdcPasswordVault.DirectHostKey(const AHost: string): string;
begin
  Result := 'host:' + LowerCase(Trim(AHost));
end;

class function TRdcPasswordVault.TailnetHostKey(const AControlUrl, ATailnetSuffix, ADeviceFqdn: string): string;
begin
  // 'ts3:' so approvals of older keys are asked once again. The control URL hash is in it because a foreign file can
  // point to its own Headscale server, which can claim any MagicDNS suffix and device name (third security review).
  Result := 'ts3:' + BindingHash(NormalizeControlUrl(AControlUrl)) + ':' + LowerCase(Trim(ATailnetSuffix).Trim(['.'])) + ':' + LowerCase(Trim(ADeviceFqdn).Trim(['.']));
end;

class function TRdcPasswordVault.ViaGatewayHostKey(const AGatewayAddress, AHost: string): string;
begin
  Result := 'via:' + LowerCase(Trim(AGatewayAddress)) + '|' + LowerCase(Trim(AHost));
end;

class function TRdcPasswordVault.AuthenticationLevelFor(ALevel: Cardinal; AFromVault, ALocalEndpoint: Boolean): Cardinal;
begin
  Result := ALevel;
  if not AFromVault then
    Exit;
  if ALocalEndpoint then
  begin
    if Result = 0 then
      Result := 2;
  end
  else
    Result := 1;
end;

class function TRdcPasswordVault.IsStrongEnough(const AMasterPassword: string): Boolean;
var
  lReason: string;
begin
  Result := CheckMasterPassword(AMasterPassword, lReason);
end;

function DistinctChars(const AText: string): Integer;
var
  lChar: Char;
  lSeen: string;
begin
  lSeen := '';
  for lChar in AText do
    if Pos(lChar, lSeen) = 0 then
      lSeen := lSeen + lChar;
  Result := Length(lSeen);
end;

function IsRepeatedBlock(const AText: string): Boolean;
var
  lBlock: Integer;
  lIndex: Integer;
  lSame: Boolean;
begin
  // "Welkom01Welkom01", "abcabcabcabc": the text is one shorter block over and over.
  for lBlock := 1 to Length(AText) div 2 do
    if Length(AText) mod lBlock = 0 then
    begin
      lSame := True;
      for lIndex := lBlock + 1 to Length(AText) do
        if AText[lIndex] <> AText[lIndex - lBlock] then
        begin
          lSame := False;
          Break;
        end;
      if lSame then
        Exit(True);
    end;
  Result := False;
end;

function IsMostlyRun(const AText: string): Boolean;
const
  cRuns: array[0..3] of string = ('abcdefghijklmnopqrstuvwxyz', '01234567890', 'qwertyuiopasdfghjklzxcvbnm', 'azertyuiopqsdfghjklmwxcvbn');
var
  lAlnum: string;
  lChar: Char;
  lIndex: Integer;
  lNext: Integer;
  lRun: string;
  lSteps: Integer;
begin
  // "1234567890123456", "qwertyuiopasdfgh", "zyxwvuts...": most neighbouring characters are next to each other in
  // the alphabet, the digits or a keyboard row (both directions).
  lAlnum := '';
  for lChar in LowerCase(AText) do
    if CharInSet(lChar, ['a'..'z', '0'..'9']) then
      lAlnum := lAlnum + lChar;
  if Length(lAlnum) < 2 then
    Exit(False);
  lSteps := 0;
  for lIndex := 1 to Length(lAlnum) - 1 do
    for lRun in cRuns do
    begin
      lNext := Pos(lAlnum[lIndex], lRun);
      if (lNext > 0) and (((lNext < Length(lRun)) and (lRun[lNext + 1] = lAlnum[lIndex + 1])) or ((lNext > 1) and (lRun[lNext - 1] = lAlnum[lIndex + 1]))) then
      begin
        Inc(lSteps);
        Break;
      end;
    end;
  Result := lSteps * 10 >= (Length(lAlnum) - 1) * 7;
end;

function IsCommonWordWithPadding(const AText: string): Boolean;
const
  cWords: array[0..13] of string = ('wachtwoord', 'hoofdwachtwoord', 'password', 'masterpassword', 'welkom', 'welcome',
    'geheim', 'secret', 'rdcmanagerx', 'rdcmanager', 'administrator', 'admin', 'letmein', 'qwerty');
var
  lChar: Char;
  lLetters: string;
  lWord: string;
begin
  // "Wachtwoord2026!!!", "P@ssword12345678" after removing digits and punctuation (and the usual @/$/0 for a/s/o).
  lLetters := '';
  for lChar in LowerCase(AText) do
    case lChar of
      'a'..'z': lLetters := lLetters + lChar;
      '@': lLetters := lLetters + 'a';
      '$': lLetters := lLetters + 's';
    end;
  for lWord in cWords do
    if lLetters = lWord then
      Exit(True);
  Result := False;
end;

class function TRdcPasswordVault.CheckMasterPassword(const AMasterPassword: string; out AReason: string): Boolean;
begin
  AReason := '';
  if Length(AMasterPassword) < cRdcMinMasterPasswordLength then
    AReason := Format(_('Het hoofdwachtwoord moet minimaal %d tekens lang zijn.'), [cRdcMinMasterPasswordLength])
  else if (DistinctChars(AMasterPassword) < 6) or IsRepeatedBlock(AMasterPassword) then
    AReason := _('Het hoofdwachtwoord herhaalt steeds dezelfde tekens. Kies iets minder voorspelbaars, bijvoorbeeld een zin van een paar woorden.')
  else if IsMostlyRun(AMasterPassword) then
    AReason := _('Het hoofdwachtwoord is een reeks van het toetsenbord of het alfabet. Kies iets minder voorspelbaars, bijvoorbeeld een zin van een paar woorden.')
  else if IsCommonWordWithPadding(AMasterPassword) then
    AReason := _('Het hoofdwachtwoord is een veelgebruikt woord met cijfers of tekens erbij. Kies iets minder voorspelbaars, bijvoorbeeld een zin van een paar woorden.');
  Result := AReason = '';
end;

function TRdcPasswordVault.State: TRdcVaultState;
var
  lData: TBytes;
begin
  Result := rvsNone;
  case FStore.Read(cRdcVaultTarget, lData) of
    rsrFound:
      if (Length(lData) > 5) and (lData[0] = cFormatVersion) then
        Result := rvsPresent;
    rsrError:
      Result := rvsUnknown;
  end;
end;

function TRdcPasswordVault.IsInitialized: Boolean;
begin
  Result := State = rvsPresent;
end;

function TRdcPasswordVault.IsUnlocked: Boolean;
begin
  Result := Length(FKey) = cRdcKeySize;
end;

procedure TRdcPasswordVault.SetKey(var AKey: TBytes);
begin
  Lock;
  FKey := Copy(AKey);
  WipeBytes(AKey);
  TRdcCrypto.ProtectMemory(FKey);
  FLastUse := Now;
end;

function TRdcPasswordVault.UseKey: TBytes;
begin
  // Kort ontsleutelde kopie; altijd met ReleaseKey opruimen.
  Result := Copy(FKey);
  TRdcCrypto.UnprotectMemory(Result);
  FLastUse := Now;
end;

procedure TRdcPasswordVault.ReleaseKey(var AKey: TBytes);
begin
  WipeBytes(AKey);
end;

procedure TRdcPasswordVault.Lock;
begin
  WipeBytes(FKey);
end;

function TRdcPasswordVault.BuildVaultItem(const AKey: TBytes; const ASalt: TBytes; AIterations: Cardinal): TBytes;
var
  lSealed: TBytes;
begin
  lSealed := TRdcCrypto.Encrypt(AKey, Utf8(cVaultCheckText), Utf8(cRdcVaultTarget));
  SetLength(Result, 1 + SizeOf(Cardinal) + cRdcSaltSize + Length(lSealed));
  Result[0] := cFormatVersion;
  Move(AIterations, Result[1], SizeOf(Cardinal));
  Move(ASalt[0], Result[1 + SizeOf(Cardinal)], cRdcSaltSize);
  Move(lSealed[0], Result[1 + SizeOf(Cardinal) + cRdcSaltSize], Length(lSealed));
end;

function TRdcPasswordVault.WriteVaultItem(const AKey: TBytes; const ASalt: TBytes; AIterations: Cardinal): Boolean;
begin
  Result := FStore.Write(cRdcVaultTarget, 'RDCManagerX', BuildVaultItem(AKey, ASalt, AIterations));
end;

function TRdcPasswordVault.KeyMatchesStore(const AKey: TBytes): Boolean;
var
  lCheck: TBytes;
  lData: TBytes;
begin
  // Cheap check (no PBKDF2): does the vault item in the store still belong to this key?
  Result := (FStore.Read(cRdcVaultTarget, lData) = rsrFound) and (Length(lData) >= 1 + SizeOf(Cardinal) + cRdcSaltSize + cRdcNonceSize + cRdcTagSize) and (lData[0] = cFormatVersion)
    and TRdcCrypto.TryDecrypt(AKey, Copy(lData, 1 + SizeOf(Cardinal) + cRdcSaltSize, MaxInt), Utf8(cRdcVaultTarget), lCheck)
    and (TEncoding.UTF8.GetString(lCheck) = cVaultCheckText);
end;

function TRdcPasswordVault.DeriveAndCheck(const AMasterPassword: string; out AKey: TBytes): Boolean;
var
  lCheck: TBytes;
  lData: TBytes;
  lIterations: Cardinal;
  lSalt: TBytes;
  lSealed: TBytes;
begin
  AKey := nil;
  Result := False;
  if (FStore.Read(cRdcVaultTarget, lData) <> rsrFound) or (Length(lData) < 1 + SizeOf(Cardinal) + cRdcSaltSize + cRdcNonceSize + cRdcTagSize) or (lData[0] <> cFormatVersion) then
    Exit;
  Move(lData[1], lIterations, SizeOf(Cardinal));
  lSalt := Copy(lData, 1 + SizeOf(Cardinal), cRdcSaltSize);
  lSealed := Copy(lData, 1 + SizeOf(Cardinal) + cRdcSaltSize, MaxInt);
  AKey := TRdcCrypto.DeriveKey(AMasterPassword, lSalt, lIterations);
  Result := TRdcCrypto.TryDecrypt(AKey, lSealed, Utf8(cRdcVaultTarget), lCheck) and (TEncoding.UTF8.GetString(lCheck) = cVaultCheckText);
  if not Result then
    WipeBytes(AKey);
end;

function TRdcPasswordVault.SealBytes(const AKey: TBytes; const ATarget: string; const APlain: TBytes): TBytes;
var
  lSealed: TBytes;
begin
  lSealed := TRdcCrypto.Encrypt(AKey, APlain, TargetAad(ATarget));
  SetLength(Result, 1 + Length(lSealed));
  Result[0] := cFormatVersion;
  Move(lSealed[0], Result[1], Length(lSealed));
end;

function TRdcPasswordVault.OpenBytes(const AKey: TBytes; const ATarget: string; const AData: TBytes; out APlain: TBytes): Boolean;
begin
  APlain := nil;
  Result := (Length(AData) > 1) and (AData[0] = cFormatVersion) and TRdcCrypto.TryDecrypt(AKey, Copy(AData, 1, MaxInt), TargetAad(ATarget), APlain);
end;

function TRdcPasswordVault.SealPassword(const AKey: TBytes; const ATarget, APassword: string): TBytes;
var
  lPlain: TBytes;
begin
  lPlain := Utf8(APassword);
  try
    Result := SealBytes(AKey, ATarget, lPlain);
  finally
    WipeBytes(lPlain);
  end;
end;

function TRdcPasswordVault.OpenPassword(const AKey: TBytes; const ATarget: string; const AData: TBytes; out APassword: string): Boolean;
var
  lHostKeys: TArray<string>;
  lPlain: TBytes;
begin
  APassword := '';
  Result := OpenBytes(AKey, ATarget, AData, lPlain);
  if Result then
  begin
    Result := DecodeAccountPayload(lPlain, APassword, lHostKeys);
    WipeBytes(lPlain);
  end;
end;

function TRdcPasswordVault.PasswordTargets(out ATargets: TArray<string>): Boolean;
var
  lAll: TArray<string>;
  lTarget: string;
begin
  ATargets := [];
  Result := FStore.Targets(cTargetPrefix, lAll);
  for lTarget in lAll do
    if not SameText(lTarget, cRdcVaultTarget) and not lTarget.StartsWith(cStagingPrefix, True) then
      ATargets := ATargets + [lTarget];
end;

function TRdcPasswordVault.StagedTargets(out ATargets: TArray<string>): Boolean;
var
  lAll: TArray<string>;
  lTarget: string;
begin
  ATargets := [];
  Result := FStore.Targets(cStagingPrefix, lAll);
  for lTarget in lAll do
    if lTarget.StartsWith(cStagingPrefix, True) and not SameText(lTarget, cStagedVaultTarget) then
      ATargets := ATargets + [lTarget];
end;

procedure TRdcPasswordVault.DeleteStaged;
var
  lTarget: string;
  lTargets: TArray<string>;
begin
  // The staged vault item last: items without it count as leftovers of an aborted first phase.
  StagedTargets(lTargets);
  for lTarget in lTargets do
    FStore.Delete(lTarget);
  FStore.Delete(cStagedVaultTarget);
end;

function TRdcPasswordVault.CommitStaged: Boolean;
var
  lData: TBytes;
  lTarget: string;
  lTargets: TArray<string>;
begin
  // Copy every staged item over its real target (staging name = cStagingPrefix + real target). The staging area is
  // only removed when all copies succeeded, so a failed copy is retried at the next start.
  Result := StagedTargets(lTargets);
  for lTarget in lTargets do
    if FStore.Read(lTarget, lData) = rsrFound then
      Result := FStore.Write(Copy(lTarget, Length(cStagingPrefix) + 1, MaxInt), 'RDCManagerX', lData) and Result
    else
      Result := False;
  if Result then
    DeleteStaged;
end;

function OpenChangeMutex: THandle;
begin
  Result := CreateMutex(nil, False, PChar(TRdcPasswordVault.ChangeMutexName));
end;

function TRdcPasswordVault.WriteItem(const AKey: TBytes; const ATarget, AAccount: string; const AData: TBytes): Boolean;
const
  cWaitMs = 10000;
var
  lMutex: THandle;
  lWait: DWORD;
begin
  // Under the change mutex, and only while the store still uses our key: another instance (also in another logon
  // session of this user) may have changed the master password, and an item sealed with the old key would be lost.
  Result := False;
  lMutex := OpenChangeMutex;
  if lMutex = 0 then
    Exit;
  try
    lWait := WaitForSingleObject(lMutex, cWaitMs);
    if not (lWait in [WAIT_OBJECT_0, WAIT_ABANDONED]) then
      Exit;
    try
      // An interrupted change first: its staged items would later be copied over what is written here.
      if not RecoverStaging then
        Exit;
      if KeyMatchesStore(AKey) then
        Result := FStore.Write(ATarget, AAccount, AData)
      else
        Lock; // the master password was changed elsewhere: unlock again with the new one
    finally
      ReleaseMutex(lMutex);
    end;
  finally
    CloseHandle(lMutex);
  end;
end;

procedure TRdcPasswordVault.RecoverInterruptedChange;
var
  lMutex: THandle;
  lWait: DWORD;
begin
  // Another instance in the middle of a change (phase 1 has staged items but no staged vault item yet): leave its
  // staging area alone.
  lMutex := OpenChangeMutex;
  if lMutex = 0 then
    Exit;
  try
    lWait := WaitForSingleObject(lMutex, 0);
    if not (lWait in [WAIT_OBJECT_0, WAIT_ABANDONED]) then
      Exit;
    try
      RecoverStaging;
    finally
      ReleaseMutex(lMutex);
    end;
  finally
    CloseHandle(lMutex);
  end;
end;

function TRdcPasswordVault.RecoverStaging: Boolean;
var
  lCurrent: TBytes;
  lStaged: TBytes;
  lTargets: TArray<string>;
begin
  // True: the staging area is empty now. Under the change mutex. After a read error nothing is touched: the staging
  // area may hold the only copies that still can be decrypted.
  case FStore.Read(cStagedVaultTarget, lStaged) of
    rsrError:
      Exit(False);
    rsrMissing:
      begin
        // Leftovers without a staged vault item: an aborted first phase.
        Result := StagedTargets(lTargets);
        if Length(lTargets) > 0 then
          DeleteStaged;
        Exit;
      end;
  end;
  if FStore.Read(cRdcVaultTarget, lCurrent) = rsrError then
    Exit(False);
  // Committed (the vault item already is the new one): finish copying. Not committed: the old items are intact.
  if (Length(lCurrent) = Length(lStaged)) and (Length(lStaged) > 0) and CompareMem(@lCurrent[0], @lStaged[0], Length(lStaged)) then
    Exit(CommitStaged);
  DeleteStaged;
  Result := True;
end;

function TRdcPasswordVault.Initialize(const AMasterPassword: string): Boolean;
var
  lKey: TBytes;
  lSalt: TBytes;
begin
  if not IsStrongEnough(AMasterPassword) then
    Exit(False);
  // Oude items (ook van een eerdere kluis) zijn met de nieuwe sleutel toch niet te openen.
  if (State = rvsUnknown) or (Reset < 0) then
    Exit(False);
  lSalt := TRdcCrypto.RandomBytes(cRdcSaltSize);
  lKey := TRdcCrypto.DeriveKey(AMasterPassword, lSalt, FIterations);
  try
    Result := WriteVaultItem(lKey, lSalt, FIterations);
    if Result then
      SetKey(lKey);
  finally
    WipeBytes(lKey);
  end;
end;

function TRdcPasswordVault.Unlock(const AMasterPassword: string): Boolean;
var
  lKey: TBytes;
begin
  // A change interrupted in this run (crInconsistent): finish it now, not at the next start.
  RecoverInterruptedChange;
  Result := DeriveAndCheck(AMasterPassword, lKey);
  if Result then
    SetKey(lKey);
end;

function TRdcPasswordVault.HasPassword(const ATarget: string): Boolean;
var
  lData: TBytes;
begin
  case FStore.Read(ATarget, lData) of
    rsrFound:
      Result := (Length(lData) > 1) and (lData[0] = cFormatVersion);
    rsrError:
      Result := True;
  else
    Result := False;
  end;
  WipeBytes(lData);
end;

function TRdcPasswordVault.TryLoad(const ATarget: string; out APassword: string): Boolean;
var
  lData: TBytes;
  lKey: TBytes;
begin
  APassword := '';
  if not IsUnlocked or (FStore.Read(ATarget, lData) <> rsrFound) then
    Exit(False);
  lKey := UseKey;
  try
    Result := OpenPassword(lKey, ATarget, lData, APassword);
  finally
    ReleaseKey(lKey);
    WipeBytes(lData);
  end;
end;

function TRdcPasswordVault.Save(const ATarget, AAccount, APassword: string): Boolean;
var
  lKey: TBytes;
begin
  if not IsUnlocked or (APassword = '') then
    Exit(False);
  lKey := UseKey;
  try
    Result := WriteItem(lKey, ATarget, AAccount, SealPassword(lKey, ATarget, APassword));
  finally
    ReleaseKey(lKey);
  end;
end;

function TRdcPasswordVault.OpenAccount(const ATarget: string; out APassword: string; out AHostHashes: TArray<string>): Boolean;
var
  lData: TBytes;
  lKey: TBytes;
  lPlain: TBytes;
begin
  APassword := '';
  AHostHashes := [];
  if not IsUnlocked or (FStore.Read(ATarget, lData) <> rsrFound) then
    Exit(False);
  lKey := UseKey;
  try
    Result := OpenBytes(lKey, ATarget, lData, lPlain) and DecodeAccountPayload(lPlain, APassword, AHostHashes);
  finally
    WipeBytes(lPlain);
    ReleaseKey(lKey);
  end;
end;

function TRdcPasswordVault.SealAccount(const ATarget, AAccount, APassword: string; const AHostHashes: TArray<string>): Boolean;
var
  lKey: TBytes;
  lPlain: TBytes;
begin
  if not IsUnlocked or (APassword = '') then
    Exit(False);
  lKey := UseKey;
  lPlain := EncodeAccountPayload(APassword, AHostHashes);
  try
    Result := WriteItem(lKey, ATarget, AAccount, SealBytes(lKey, ATarget, lPlain));
  finally
    WipeBytes(lPlain);
    ReleaseKey(lKey);
  end;
end;

function TRdcPasswordVault.SaveAccount(const ATarget, AAccount, APassword: string; const AHosts: TArray<TRdcHostRef>): Boolean;
var
  lData: TBytes;
  lHost: TRdcHostRef;
  lKeys: TArray<string>;
  lOldPassword: string;
begin
  // Not over an item that exists but cannot be read now: its approved hosts would be gone.
  if not IsUnlocked or (APassword = '') or (FStore.Read(ATarget, lData) = rsrError) then
    Exit(False);
  if not OpenAccount(ATarget, lOldPassword, lKeys) then
    lKeys := [];
  WipeString(lOldPassword);
  for lHost in AHosts do
    if not IsApproved(lKeys, lHost.Key) then
      lKeys := lKeys + [HostHash(lHost.Key)];
  Result := SealAccount(ATarget, AAccount, APassword, lKeys);
end;

function TRdcPasswordVault.MissingHosts(const ATarget: string; const AHosts: TArray<TRdcHostRef>): TArray<TRdcHostRef>;
var
  lHost: TRdcHostRef;
  lKeys: TArray<string>;
  lPassword: string;
begin
  Result := [];
  if not OpenAccount(ATarget, lPassword, lKeys) then
    Exit;
  WipeString(lPassword);
  for lHost in AHosts do
    if not IsApproved(lKeys, lHost.Key) then
      Result := Result + [lHost];
end;

function TRdcPasswordVault.ApproveHosts(const ATarget, AAccount: string; const AHosts: TArray<TRdcHostRef>): Boolean;
var
  lHost: TRdcHostRef;
  lKeys: TArray<string>;
  lPassword: string;
begin
  if not OpenAccount(ATarget, lPassword, lKeys) then
    Exit(False);
  try
    for lHost in AHosts do
      if not IsApproved(lKeys, lHost.Key) then
        lKeys := lKeys + [HostHash(lHost.Key)];
    Result := SealAccount(ATarget, AAccount, lPassword, lKeys);
  finally
    WipeString(lPassword);
  end;
end;

function TRdcPasswordVault.LoadApproved(const ATarget, AAccount: string; const AHosts: TArray<TRdcHostRef>; const AAsk: TRdcApproveHostsFunc; out APassword: string): TRdcLoadResult;
var
  lHost: TRdcHostRef;
  lKeys: TArray<string>;
  lMissing: TArray<TRdcHostRef>;
begin
  if not OpenAccount(ATarget, APassword, lKeys) then
    Exit(rlrNone);
  // No host to bind to (e.g. a tailnet device without MagicDNS name): never released, the user types it.
  if Length(AHosts) = 0 then
  begin
    WipeString(APassword);
    Exit(rlrDeclined);
  end;
  lMissing := [];
  for lHost in AHosts do
    if not IsApproved(lKeys, lHost.Key) then
      lMissing := lMissing + [lHost];
  if Length(lMissing) = 0 then
    Exit(rlrLoaded);
  // Never without a question: a file can name any host for this account.
  if not Assigned(AAsk) or not AAsk(lMissing) then
  begin
    WipeString(APassword);
    Exit(rlrDeclined);
  end;
  for lHost in lMissing do
    lKeys := lKeys + [HostHash(lHost.Key)];
  SealAccount(ATarget, AAccount, APassword, lKeys);
  Result := rlrLoaded;
end;

procedure TRdcPasswordVault.Delete(const ATarget: string);
begin
  FStore.Delete(ATarget);
end;

procedure TRdcPasswordVault.DeleteByPrefix(const APrefix: string);
var
  lTarget: string;
  lTargets: TArray<string>;
begin
  // Alleen eigen items, en nooit de kluis zelf.
  if not APrefix.StartsWith(cTargetPrefix, True) or (Length(APrefix) <= Length(cTargetPrefix)) then
    Exit;
  FStore.Targets(APrefix, lTargets);
  for lTarget in lTargets do
    if lTarget.StartsWith(APrefix, True) and not SameText(lTarget, cRdcVaultTarget) then
      FStore.Delete(lTarget);
end;

function TRdcPasswordVault.Count: Integer;
var
  lTargets: TArray<string>;
begin
  PasswordTargets(lTargets);
  Result := Length(lTargets);
end;

function TRdcPasswordVault.Reset: Integer;
var
  lTarget: string;
  lTargets: TArray<string>;
begin
  if not PasswordTargets(lTargets) then
    Exit(-1);
  Lock;
  Result := 0;
  for lTarget in lTargets do
  begin
    FStore.Delete(lTarget);
    Inc(Result);
  end;
  FStore.Delete(cRdcVaultTarget);
  DeleteStaged;
end;

function TRdcPasswordVault.ChangeMasterPassword(const AOldMasterPassword, ANewMasterPassword: string): Boolean;
const
  cWaitMs = 10000;
var
  lMutex: THandle;
  lWait: DWORD;
begin
  // One change at a time, and no recovery by another instance while it runs.
  FLastChangeResult := crStoreError;
  lMutex := OpenChangeMutex;
  if lMutex = 0 then
    Exit(False);
  try
    lWait := WaitForSingleObject(lMutex, cWaitMs);
    if not (lWait in [WAIT_OBJECT_0, WAIT_ABANDONED]) then
      Exit(False);
    try
      FLastChangeResult := DoChangeMasterPassword(AOldMasterPassword, ANewMasterPassword);
    finally
      ReleaseMutex(lMutex);
    end;
  finally
    CloseHandle(lMutex);
  end;
  Result := FLastChangeResult = crOk;
end;

function TRdcPasswordVault.DoChangeMasterPassword(const AOldMasterPassword, ANewMasterPassword: string): TRdcChangeResult;
var
  lCommitted: Boolean;
  lData: TBytes;
  lIndex: Integer;
  lNewKey: TBytes;
  lNewVault: TBytes;
  lOk: Boolean;
  lOldData: TArray<TBytes>;
  lOldKey: TBytes;
  lOldVault: TBytes;
  lPlain: TArray<TBytes>;
  lSalt: TBytes;
  lTargets: TArray<string>;
begin
  if not IsStrongEnough(ANewMasterPassword) then
    Exit(crWrongPassword);
  // First finish an earlier change that was interrupted after its commit point: the staging area then holds the only
  // items that match the vault key (#84).
  if (State = rvsUnknown) or not RecoverStaging then
    Exit(crStoreError);
  if not DeriveAndCheck(AOldMasterPassword, lOldKey) then
    Exit(crWrongPassword);
  Result := crStoreError;
  lCommitted := False;
  try
    // Nothing is changed until everything is read and decrypted. An item that cannot be READ aborts (a store error
    // is not a reason to throw a password away); an item that cannot be DECRYPTED under the old key is worthless
    // and dropped after the commit.
    if FStore.Read(cRdcVaultTarget, lOldVault) <> rsrFound then
      Exit;
    if not PasswordTargets(lTargets) then
      Exit;
    SetLength(lPlain, Length(lTargets));
    SetLength(lOldData, Length(lTargets));
    for lIndex := 0 to High(lTargets) do
    begin
      if FStore.Read(lTargets[lIndex], lData) <> rsrFound then
        Exit;
      lOldData[lIndex] := lData;
      if not OpenBytes(lOldKey, lTargets[lIndex], lData, lPlain[lIndex]) then
        lPlain[lIndex] := nil;
    end;
    lSalt := TRdcCrypto.RandomBytes(cRdcSaltSize);
    lNewKey := TRdcCrypto.DeriveKey(ANewMasterPassword, lSalt, FIterations);
    lNewVault := BuildVaultItem(lNewKey, lSalt, FIterations);

    // Phase 1: stage everything; any failed write leaves the vault as it was.
    lOk := True;
    for lIndex := 0 to High(lTargets) do
      if lOk and (lPlain[lIndex] <> nil) then
        lOk := FStore.Write(cStagingPrefix + lTargets[lIndex], 'RDCManagerX', SealBytes(lNewKey, lTargets[lIndex], lPlain[lIndex]));
    lOk := lOk and FStore.Write(cStagedVaultTarget, 'RDCManagerX', lNewVault);
    if not lOk then
      Exit;

    // Phase 2: the vault item switches to the new key (commit point), then the staged items replace the old ones.
    if not FStore.Write(cRdcVaultTarget, 'RDCManagerX', lNewVault) then
      Exit;
    lCommitted := True;
    if not CommitStaged then
    begin
      // Roll back: old items first, the old vault item last. If that fails too, the staging area stays and the next
      // start finishes the change (RecoverInterruptedChange), so the items always match one vault key.
      lOk := True;
      for lIndex := 0 to High(lTargets) do
        if lOldData[lIndex] <> nil then
          lOk := FStore.Write(lTargets[lIndex], 'RDCManagerX', lOldData[lIndex]) and lOk;
      if lOk and FStore.Write(cRdcVaultTarget, 'RDCManagerX', lOldVault) then
      begin
        DeleteStaged;
        Exit(crStoreError); // back as it was; the key in memory still matches
      end;
      // Store and memory no longer agree on the key: do not keep working with the old key.
      Lock;
      Exit(crInconsistent);
    end;
    for lIndex := 0 to High(lTargets) do
      if lPlain[lIndex] = nil then
        FStore.Delete(lTargets[lIndex]); // undecryptable under the old key: worthless
    SetKey(lNewKey);
    Result := crOk;
  finally
    if not lCommitted then
      DeleteStaged;
    for lIndex := 0 to High(lPlain) do
      WipeBytes(lPlain[lIndex]);
    WipeBytes(lOldKey);
    WipeBytes(lNewKey);
  end;
end;

end.
