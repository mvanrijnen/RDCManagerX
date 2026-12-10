unit RdcmX.Log;

{
  Optional debug log to a file: %LOCALAPPDATA%\RDCManagerX\debug.log. On with the command-line switch /debuglog
  or the setting debugLog (Help > Debuglog, can be switched and cleared at runtime). Holds events and disconnect
  codes, never passwords.
}

interface

uses
  System.SysUtils;

type
  TRdcLog = class abstract
  private
    class var FEnabled: Boolean;
    class var FFileName: string;
    class var FLock: TObject;
    class procedure InstallStackTraces; static;
    class procedure AppendLine(const aMessage: string); static;
  public
    class constructor Create;
    class destructor Destroy;
    // aEnabled: the setting debugLog; /debuglog on the command line turns it on as well.
    class procedure Initialize(aEnabled: Boolean);
    // Switch at runtime (Help > Debuglog).
    class procedure SetEnabled(aValue: Boolean); static;
    // Empties the file; returns False when that failed (for example locked by another program).
    class function Clear: Boolean; static;
    class function FileExists: Boolean; static;
    class procedure Write(const aMessage: string);
    // Unexpected exception: class, message, address as module+offset (look it up in the .map file next to the
    // Release exe) and the call stack captured when it was raised.
    class procedure WriteException(E: Exception; const aContext: string);
    class function AddressText(aAddress: Pointer): string; static;
    class property Enabled: Boolean read FEnabled;
    class property FileName: string read FFileName;
  end;

implementation

uses
  Winapi.Windows,
  System.IOUtils;

const
  cMaxFrames = 48;

type
  TRdcStackInfo = record
    Count: Integer;
    Frames: array[0..cMaxFrames - 1] of Pointer;
  end;
  PRdcStackInfo = ^TRdcStackInfo;

const
  GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT = $00000002;
  GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS = $00000004;

function RdcCaptureStackBackTrace(aFramesToSkip, aFramesToCapture: DWORD; aBackTrace: Pointer; aBackTraceHash: PDWORD): Word; stdcall; external kernel32 name 'RtlCaptureStackBackTrace';
function RdcGetModuleHandleEx(aFlags: DWORD; aModuleName: Pointer; out aModule: HMODULE): BOOL; stdcall; external kernel32 name 'GetModuleHandleExW';

function CaptureStackInfo(aRecord: System.PExceptionRecord): Pointer;
var
  lInfo: PRdcStackInfo;
begin
  // Called when an exception is raised (also access violations), while the faulting frames are still on the stack.
  New(lInfo);
  lInfo.Count := RdcCaptureStackBackTrace(1, cMaxFrames, @lInfo.Frames[0], nil);
  Result := lInfo;
end;

function StackInfoText(aInfo: Pointer): string;
var
  lIndex: Integer;
  lInfo: PRdcStackInfo;
begin
  Result := '';
  lInfo := aInfo;
  if lInfo = nil then
    Exit;
  for lIndex := 0 to lInfo.Count - 1 do
    Result := Result + '    ' + TRdcLog.AddressText(lInfo.Frames[lIndex]) + sLineBreak;
end;

procedure FreeStackInfo(aInfo: Pointer);
begin
  Dispose(PRdcStackInfo(aInfo));
end;

{ TRdcLog }

class function TRdcLog.AddressText(aAddress: Pointer): string;
var
  lModule: HMODULE;
  lName: array[0..MAX_PATH] of Char;
begin
  // Module + offset instead of the absolute address: ASLR loads the exe at a different base every run.
  if RdcGetModuleHandleEx(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS or GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, aAddress, lModule) and (GetModuleFileName(lModule, lName, Length(lName)) > 0) then
    Result := Format('%s+$%x', [ExtractFileName(lName), NativeUInt(aAddress) - NativeUInt(lModule)])
  else
    Result := Format('$%p', [aAddress]);
end;

class procedure TRdcLog.InstallStackTraces;
begin
  // Only once the log is on: capturing a stack for every exception costs a little, and nobody reads it otherwise.
  if Assigned(Exception.GetExceptionStackInfoProc) then
    Exit;
  Exception.GetExceptionStackInfoProc := CaptureStackInfo;
  Exception.GetStackInfoStringProc := StackInfoText;
  Exception.CleanUpStackInfoProc := FreeStackInfo;
end;

class procedure TRdcLog.WriteException(E: Exception; const aContext: string);
var
  lStack: string;
begin
  if not FEnabled or (E = nil) then
    Exit;
  try
    Write(Format('FOUT (%s): %s: %s, adres %s', [aContext, E.ClassName, E.Message, AddressText(ExceptAddr)]));
    lStack := E.StackTrace.TrimRight;
    if lStack <> '' then
      Write('Stack:' + sLineBreak + lStack);
  except
    // logging mag nooit de app laten falen
  end;
end;

class constructor TRdcLog.Create;
begin
  FLock := TObject.Create;
  FFileName := TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'debug.log');
end;

class destructor TRdcLog.Destroy;
begin
  FreeAndNil(FLock);
end;

class procedure TRdcLog.Initialize(aEnabled: Boolean);
begin
  SetEnabled(aEnabled or FindCmdLineSwitch('debuglog', True));
end;

class procedure TRdcLog.SetEnabled(aValue: Boolean);
begin
  if aValue = FEnabled then
    Exit;
  if not aValue then
  begin
    Write('--- Debuglog uit');
    FEnabled := False;
    Exit;
  end;
  try
    TDirectory.CreateDirectory(ExtractFileDir(FFileName));
    FEnabled := True;
    Write('--- Start ' + ParamStr(0));
    // The stack hook stays installed after switching off again: removing it while exceptions are in flight
    // would hand their stack info to the wrong cleanup.
    InstallStackTraces;
  except
    FEnabled := False;
  end;
end;

class function TRdcLog.FileExists: Boolean;
begin
  Result := System.SysUtils.FileExists(FFileName);
end;

class function TRdcLog.Clear: Boolean;
begin
  Result := True;
  TMonitor.Enter(FLock);
  try
    try
      if System.SysUtils.FileExists(FFileName) then
        TFile.WriteAllBytes(FFileName, nil);
    except
      Result := False;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
  if Result then
    Write('--- Debuglog geleegd ' + ParamStr(0));
end;

class procedure TRdcLog.AppendLine(const aMessage: string);
begin
  // Threads (ping, AD, update check) write too: one writer at a time, also against Clear.
  TMonitor.Enter(FLock);
  try
    TFile.AppendAllText(FFileName, FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + '  ' + aMessage + sLineBreak, TEncoding.UTF8);
  finally
    TMonitor.Exit(FLock);
  end;
end;

class procedure TRdcLog.Write(const aMessage: string);
begin
  if not FEnabled then
    Exit;
  try
    AppendLine(aMessage);
  except
    // logging must never make the app fail
  end;
end;

end.
