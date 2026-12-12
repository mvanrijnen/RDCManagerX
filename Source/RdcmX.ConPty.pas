unit RdcmX.ConPty;

{
  TRdcPseudoConsole: runs a console program (cmd, PowerShell, later ssh.exe) in a Windows pseudo console (ConPTY,
  Windows 10 1809+) and delivers its VT output as bytes.

  - Output: a reader thread appends the bytes to a buffer and queues one drain to the main thread (OnOutput gets
    everything collected so far). Exit: a second thread waits for the process; on the main thread the console is then
    closed, the rest of the output delivered, and OnExit fired with the exit code. ConPTY renders asynchronously, so
    the waiter first lets the output settle (no new bytes for a short while, at most a second); closing the console
    at once would drop the last lines of a program that exits quickly. Close removes what is still queued
    and delivers the buffered output synchronously, so no event arrives after Close. Destroy fires no events.
  - Input: Write sends UTF-8 to the input pipe (from the main thread).
  - Close: ClosePseudoConsole ends the attached programs; the reader thread keeps draining the output meanwhile (older
    Windows builds block in ClosePseudoConsole otherwise), then the pipes close and the threads end.
  - The program is started by full path (never through the search path); the caller picks it.
}

interface

uses
  Winapi.Windows,
  System.Classes, System.SysUtils;

type
  TRdcPtyOutputEvent = procedure(aSender: TObject; const aData: TBytes) of object;
  TRdcPtyExitEvent = procedure(aSender: TObject; aExitCode: Cardinal) of object;
  /// <summary>Called with the new process still suspended (e.g. to let it use a route's forward before it runs);
  /// False with aError ends it before it ran.</summary>
  TRdcPtyProcessCreated = reference to function(aPid: Cardinal; out aError: string): Boolean;

  TRdcPseudoConsole = class
  private
    FConsole: THandle;
    FInputWrite: THandle;
    FOutputRead: THandle;
    FProcess: THandle;
    FReader: TThread;
    FWaiter: TThread;
    FOnOutput: TRdcPtyOutputEvent;
    FOnExit: TRdcPtyExitEvent;
    FOnProcessCreated: TRdcPtyProcessCreated;
    FLock: TObject;
    FPending: TBytes;
    FLastOutputTick: UInt64;
    FClosing: Boolean;
    procedure AddOutput(const aData: TBytes; aCount: Integer; out aWasEmpty: Boolean);
    procedure DrainOutput;
    procedure DeliverExit(aExitCode: Cardinal);
    procedure CloseConsole;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Starts aApplication (full path) with aCommandLine in aDirectory, aCols x aRows cells. False with
    /// aError (system message) when it fails.</summary>
    function Start(const aApplication, aCommandLine, aDirectory: string; aCols, aRows: Integer; out aError: string): Boolean;
    procedure Write(const aText: string);
    procedure Resize(aCols, aRows: Integer);
    /// <summary>Ends the program (if still running) and frees the console. No events after this.</summary>
    procedure Close;
    function Running: Boolean;
    /// <summary>GetTickCount64 of the last output (for the waiter thread).</summary>
    function LastOutputTick: UInt64;
    property OnOutput: TRdcPtyOutputEvent read FOnOutput write FOnOutput;
    property OnExit: TRdcPtyExitEvent read FOnExit write FOnExit;
    /// <summary>Set before Start: the process is created suspended and only resumed when this returns True.</summary>
    property OnProcessCreated: TRdcPtyProcessCreated read FOnProcessCreated write FOnProcessCreated;
  end;

/// <summary>Is ConPTY available (Windows 10 1809 or later)?</summary>
function RdcConPtyAvailable: Boolean;

implementation

{$WARN SYMBOL_PLATFORM OFF}

type
  HPCON = THandle;

  TStartupInfoExW = record
    StartupInfo: TStartupInfoW;
    lpAttributeList: PProcThreadAttributeList;
  end;

const
  PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE = $00020016;

// kernel32, but only since Windows 10 1809: delayed, so the exe still starts on older Windows.
function CreatePseudoConsole(aSize: TCoord; aInput, aOutput: THandle; aFlags: DWORD; out aConsole: HPCON): HRESULT; stdcall; external kernel32 delayed;
function ResizePseudoConsole(aConsole: HPCON; aSize: TCoord): HRESULT; stdcall; external kernel32 delayed;
procedure ClosePseudoConsole(aConsole: HPCON); stdcall; external kernel32 delayed;

function RdcConPtyAvailable: Boolean;
begin
  Result := GetProcAddress(GetModuleHandle(kernel32), 'CreatePseudoConsole') <> nil;
end;

function CellSize(aCols, aRows: Integer): TCoord;
begin
  if aCols < 2 then
    aCols := 80;
  if aRows < 2 then
    aRows := 25;
  if aCols > 1000 then
    aCols := 1000;
  if aRows > 1000 then
    aRows := 1000;
  Result.X := SmallInt(aCols);
  Result.Y := SmallInt(aRows);
end;

type
  TPtyReader = class(TThread)
  private
    FPipe: THandle;
    FOwner: TRdcPseudoConsole;
  protected
    procedure Execute; override;
  public
    constructor Create(aOwner: TRdcPseudoConsole; aPipe: THandle);
  end;

  TPtyWaiter = class(TThread)
  private
    FProcess: THandle;
    FOwner: TRdcPseudoConsole;
  protected
    procedure Execute; override;
  public
    constructor Create(aOwner: TRdcPseudoConsole; aProcess: THandle);
  end;

constructor TPtyReader.Create(aOwner: TRdcPseudoConsole; aPipe: THandle);
begin
  FOwner := aOwner;
  FPipe := aPipe;
  inherited Create(False);
end;

procedure TPtyReader.Execute;
var
  lBuffer: TBytes;
  lRead: DWORD;
  lWasEmpty: Boolean;
begin
  SetLength(lBuffer, 64 * 1024);
  while not Terminated do
  begin
    if not ReadFile(FPipe, lBuffer[0], Length(lBuffer), lRead, nil) or (lRead = 0) then
      Break; // pipe closed: the console is gone
    FOwner.AddOutput(lBuffer, lRead, lWasEmpty);
    // One drain per batch: output that arrives while the main thread is busy goes along with it.
    if lWasEmpty then
      Queue(FOwner.DrainOutput);
  end;
end;

constructor TPtyWaiter.Create(aOwner: TRdcPseudoConsole; aProcess: THandle);
begin
  FOwner := aOwner;
  FProcess := aProcess;
  inherited Create(False);
end;

procedure TPtyWaiter.Execute;
const
  cQuietMs = 150;
  cMaxSettleMs = 1000;
var
  lCode: DWORD;
  lExited: UInt64;
begin
  WaitForSingleObject(FProcess, INFINITE);
  if not GetExitCodeProcess(FProcess, lCode) then
    lCode := 0;
  // Let the last output arrive (see the unit header).
  lExited := GetTickCount64;
  Sleep(cQuietMs);
  while (GetTickCount64 - FOwner.LastOutputTick < cQuietMs) and (GetTickCount64 - lExited < cMaxSettleMs) do
    Sleep(25);
  Queue(
    procedure
    begin
      FOwner.DeliverExit(lCode);
    end);
end;

{ TRdcPseudoConsole }

constructor TRdcPseudoConsole.Create;
begin
  inherited Create;
  FLock := TObject.Create;
end;

destructor TRdcPseudoConsole.Destroy;
begin
  FOnOutput := nil;
  FOnExit := nil;
  Close;
  FLock.Free;
  inherited Destroy;
end;

function TRdcPseudoConsole.Start(const aApplication, aCommandLine, aDirectory: string; aCols, aRows: Integer; out aError: string): Boolean;
var
  lAttrSize: NativeUInt;
  lCommandLine: string;
  lFlags: DWORD;
  lInputRead: THandle;
  lOutputWrite: THandle;
  lProcessInfo: TProcessInformation;
  lResult: HRESULT;
  lStartup: TStartupInfoExW;
begin
  Result := False;
  aError := '';
  if not RdcConPtyAvailable then
  begin
    aError := 'ConPTY (Windows 10 1809+) is not available';
    Exit;
  end;
  lInputRead := 0;
  lOutputWrite := 0;
  if not CreatePipe(lInputRead, FInputWrite, nil, 0) or not CreatePipe(FOutputRead, lOutputWrite, nil, 0) then
  begin
    aError := SysErrorMessage(GetLastError);
    Close;
    Exit;
  end;
  try
    lResult := CreatePseudoConsole(CellSize(aCols, aRows), lInputRead, lOutputWrite, 0, FConsole);
    if Failed(lResult) then
    begin
      FConsole := 0;
      aError := SysErrorMessage(DWORD(lResult));
      Close;
      Exit;
    end;
  finally
    // The console has its own copies now.
    CloseHandle(lInputRead);
    CloseHandle(lOutputWrite);
  end;

  FillChar(lStartup, SizeOf(lStartup), 0);
  lStartup.StartupInfo.cb := SizeOf(lStartup);
  // Without this a console child takes over our own standard handles when they are redirected (a pipe), and its
  // output never reaches the pseudo console. Empty handles: it opens the pseudo console instead.
  lStartup.StartupInfo.dwFlags := STARTF_USESTDHANDLES;
  lAttrSize := 0;
  InitializeProcThreadAttributeList(nil, 1, 0, lAttrSize);
  GetMem(lStartup.lpAttributeList, lAttrSize);
  try
    if not InitializeProcThreadAttributeList(lStartup.lpAttributeList, 1, 0, lAttrSize) then
    begin
      aError := SysErrorMessage(GetLastError);
      Close;
      Exit;
    end;
    try
      if not UpdateProcThreadAttribute(lStartup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, Pointer(FConsole), SizeOf(HPCON), nil, PNativeUInt(nil)^) then
      begin
        aError := SysErrorMessage(GetLastError);
        Close;
        Exit;
      end;
      lCommandLine := aCommandLine;
      UniqueString(lCommandLine); // CreateProcessW may write into it
      FillChar(lProcessInfo, SizeOf(lProcessInfo), 0);
      lFlags := EXTENDED_STARTUPINFO_PRESENT or CREATE_UNICODE_ENVIRONMENT;
      if Assigned(FOnProcessCreated) then
        lFlags := lFlags or CREATE_SUSPENDED;
      if not CreateProcess(PChar(aApplication), PChar(lCommandLine), nil, nil, False, lFlags, nil, PChar(aDirectory), lStartup.StartupInfo, lProcessInfo) then
      begin
        aError := SysErrorMessage(GetLastError);
        Close;
        Exit;
      end;
    finally
      DeleteProcThreadAttributeList(lStartup.lpAttributeList);
    end;
  finally
    FreeMem(lStartup.lpAttributeList);
  end;
  if Assigned(FOnProcessCreated) then
  begin
    if not FOnProcessCreated(lProcessInfo.dwProcessId, aError) then
    begin
      TerminateProcess(lProcessInfo.hProcess, 1);
      CloseHandle(lProcessInfo.hThread);
      CloseHandle(lProcessInfo.hProcess);
      Close;
      Exit;
    end;
    ResumeThread(lProcessInfo.hThread);
  end;
  CloseHandle(lProcessInfo.hThread);
  FProcess := lProcessInfo.hProcess;
  FReader := TPtyReader.Create(Self, FOutputRead);
  FWaiter := TPtyWaiter.Create(Self, FProcess);
  Result := True;
end;

procedure TRdcPseudoConsole.AddOutput(const aData: TBytes; aCount: Integer; out aWasEmpty: Boolean);
var
  lOld: Integer;
begin
  TMonitor.Enter(FLock);
  try
    lOld := Length(FPending);
    aWasEmpty := lOld = 0;
    SetLength(FPending, lOld + aCount);
    Move(aData[0], FPending[lOld], aCount);
    FLastOutputTick := GetTickCount64;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TRdcPseudoConsole.DrainOutput;
var
  lData: TBytes;
begin
  TMonitor.Enter(FLock);
  try
    lData := FPending;
    FPending := nil;
  finally
    TMonitor.Exit(FLock);
  end;
  if (Length(lData) > 0) and Assigned(FOnOutput) then
    FOnOutput(Self, lData);
end;

procedure TRdcPseudoConsole.DeliverExit(aExitCode: Cardinal);
begin
  // Close waits for the threads while it processes queued calls (TThread.WaitFor on the main thread); the program
  // ending because Close closed the console lands here then. Close is already freeing the threads: a nested Close
  // would free them under it (EThread "handle invalid"), and Close promises no events afterwards.
  if FClosing then
    Exit;
  // The program ended: close the console (delivers the rest of the output), then report.
  Close;
  if Assigned(FOnExit) then
    FOnExit(Self, aExitCode);
end;

procedure TRdcPseudoConsole.Write(const aText: string);
var
  lBytes: TBytes;
  lWritten: DWORD;
begin
  if (FInputWrite = 0) or (aText = '') then
    Exit;
  lBytes := TEncoding.UTF8.GetBytes(aText);
  WriteFile(FInputWrite, lBytes[0], Length(lBytes), lWritten, nil);
end;

procedure TRdcPseudoConsole.Resize(aCols, aRows: Integer);
begin
  if FConsole <> 0 then
    ResizePseudoConsole(FConsole, CellSize(aCols, aRows));
end;

function TRdcPseudoConsole.LastOutputTick: UInt64;
begin
  TMonitor.Enter(FLock);
  try
    Result := FLastOutputTick;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TRdcPseudoConsole.Running: Boolean;
begin
  Result := (FProcess <> 0) and (WaitForSingleObject(FProcess, 0) = WAIT_TIMEOUT);
end;

procedure TRdcPseudoConsole.Close;
begin
  if FClosing then
    Exit;
  FClosing := True;
  try
    CloseConsole;
  finally
    FClosing := False;
  end;
end;

procedure TRdcPseudoConsole.CloseConsole;
begin
  // Closing a tab ends its program at once, like closing a console window. Without this ClosePseudoConsole only sends
  // CTRL_CLOSE_EVENT, and ssh.exe took up to the 3 s below to react while the UI waited (user report 2026-12-08).
  // Programs it started stay attached to the console and end with ClosePseudoConsole.
  if (FProcess <> 0) and (WaitForSingleObject(FProcess, 0) = WAIT_TIMEOUT) then
    TerminateProcess(FProcess, 1);
  // Ends the attached programs; the reader keeps draining the output meanwhile.
  if FConsole <> 0 then
  begin
    ClosePseudoConsole(FConsole);
    FConsole := 0;
  end;
  if FInputWrite <> 0 then
  begin
    CloseHandle(FInputWrite);
    FInputWrite := 0;
  end;
  if FReader <> nil then
  begin
    FReader.Terminate;
    FReader.WaitFor; // ends when the output pipe breaks (console closed)
    TThread.RemoveQueuedEvents(FReader);
    FreeAndNil(FReader);
  end;
  // What the reader collected but was not delivered yet (nothing is queued any more).
  DrainOutput;
  if FOutputRead <> 0 then
  begin
    CloseHandle(FOutputRead);
    FOutputRead := 0;
  end;
  if FWaiter <> nil then
  begin
    if (FProcess <> 0) and (WaitForSingleObject(FProcess, 3000) = WAIT_TIMEOUT) then
      TerminateProcess(FProcess, 1);
    FWaiter.WaitFor;
    TThread.RemoveQueuedEvents(FWaiter);
    FreeAndNil(FWaiter);
  end;
  if FProcess <> 0 then
  begin
    CloseHandle(FProcess);
    FProcess := 0;
  end;
end;

end.
