#ifndef AppVersion
  #error Supply /DAppVersion with the application version
#endif

[Setup]
AppId={{D9028ED7-4D7B-40B7-8485-D4C195B2FFEE}
AppName=Дневник
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\Dnevnik
UsePreviousAppDir=no
DefaultGroupName=Дневник
UninstallDisplayIcon={app}\Dnevnik.exe
OutputDir=..\installers
OutputBaseFilename=Dnevnik-{#AppVersion}-windows-x64
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no
WizardStyle=modern

[Files]
Source: "..\dist\DnevnikUpdateBackup.exe"; Flags: dontcopy
Source: "..\dist\Dnevnik\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
Type: files; Name: "{app}\gh.exe"
Type: files; Name: "{app}\GitHub-CLI-LICENSE.txt"

[Icons]
Name: "{autoprograms}\Дневник"; Filename: "{app}\Dnevnik.exe"

[Run]
Filename: "{app}\Dnevnik.exe"; Description: "Отвори Дневник"; Flags: postinstall nowait skipifsilent
Filename: "{app}\Dnevnik.exe"; Flags: nowait skipifnotsilent; Check: IsDnevnikUpdate

[Code]
var
  PurgeLocalData: Boolean;

#include "..\build\uninstall-data.iss"

function InitializeUninstall: Boolean;
var
  Choice: Integer;
begin
  Result := True;
  if UninstallSilent then
    Exit;

  Choice := TaskDialogMsgBox('Данни на Дневник',
    'Изтриването премахва базите, профилите, настройките и архивите в стандартните папки на Дневник за всички локални профили в Windows. Данните не могат да се възстановят.',
    mbConfirmation, MB_YESNOCANCEL,
    ['Изтрий всички данни на Дневник', 'Запази данните', 'Отказ'], IDYES);
  PurgeLocalData := Choice = IDYES;
  Result := PurgeLocalData or (Choice = IDNO);
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  PowerShell, PayloadPath, ArgumentPath, Arguments: String;
  Index, Status: Integer;
begin
  if (Step <> usUninstall) or not PurgeLocalData then
    Exit;

  PowerShell := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
  PayloadPath := ExpandConstant('{tmp}\Dnevnik-uninstall-data.txt');
  if not SaveStringToFile(PayloadPath, UninstallDataPayload, False) then
    RaiseException('Не можа да се подготви изтриването на данните на Дневник.');
  try
    ArgumentPath := IntToStr(Ord(PayloadPath[1]));
    for Index := 2 to Length(PayloadPath) do
      ArgumentPath := ArgumentPath + ',' + IntToStr(Ord(PayloadPath[Index]));
    { Verify and execute the same bytes. The temporary file is writable by the original user. }
    Arguments := '-NoLogo -NoProfile -NonInteractive -Command "' +
      '$ErrorActionPreference=''Stop'';' +
      '$env:PSModulePath=$PSHOME+''\Modules'';' +
      '$path=-join [char[]]@(' + ArgumentPath + ');' +
      '$data=[Convert]::FromBase64String([IO.File]::ReadAllText($path));' +
      '$digest=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($data));' +
      'if($digest.Replace(''-'','''') -ne ''' + UninstallDataDigest + '''){exit 5};' +
      '& ([ScriptBlock]::Create([Text.Encoding]::Unicode.GetString($data)));exit $LASTEXITCODE"';
    if not ShellExec('runas', PowerShell, Arguments,
      ExpandConstant('{sys}'), SW_HIDE, ewWaitUntilTerminated, Status) then begin
      Log('Could not start Dnevnik data removal: ' + IntToStr(Status));
      MsgBox('Деинсталирането е спряно. Нужно е администраторско потвърждение за изтриване на данните.', mbInformation, MB_OK);
      Abort;
    end;
  finally
    DeleteFile(PayloadPath);
  end;
  if Status = 0 then
    Exit;

  Log('Dnevnik data removal did not finish: ' + IntToStr(Status));
  if Status = 3 then
    MsgBox('Затвори Дневник във всички Windows профили и опитай отново.', mbError, MB_OK)
  else
    MsgBox('Изтриването на данните не завърши. Провери достъпа до папките на Дневник и опитай отново.', mbError, MB_OK);
  Abort;
end;

function OpenProcess(Access: DWORD; InheritHandle: BOOL; ProcessId: DWORD): THandle;
  external 'OpenProcess@kernel32.dll stdcall setuponly';
function WaitForSingleObject(ProcessHandle: THandle; Milliseconds: DWORD): DWORD;
  external 'WaitForSingleObject@kernel32.dll stdcall setuponly';
function CloseHandle(ProcessHandle: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall setuponly';

function DnevnikParentProcess: Integer;
begin
  Result := StrToIntDef(ExpandConstant('{param:DnevnikParent|0}'), 0);
end;

function IsDnevnikUpdate: Boolean;
begin
  Result := DnevnikParentProcess > 0;
end;

function InitializeSetup: Boolean;
var
  ProcessHandle: THandle;
begin
  Result := True;
  if not IsDnevnikUpdate then
    Exit;

  { Wait for the running copy to unload the files being replaced. }
  ProcessHandle := OpenProcess($00100000, False, DnevnikParentProcess);
  if ProcessHandle = 0 then
    Exit;

  try
    Result := WaitForSingleObject(ProcessHandle, 30000) = 0;
  finally
    CloseHandle(ProcessHandle);
  end;
  if not Result then
    SuppressibleMsgBox('Затвори „Дневник“ и опитай да го обновиш отново.', mbError, MB_OK, IDOK);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ExitCode: Integer;
  Arguments: String;
begin
  Result := '';
  try
    ExtractTemporaryFile('DnevnikUpdateBackup.exe');
    Arguments := '"' + ExpandConstant('{localappdata}') + '" "' + ExpandConstant('{app}\Архиви') + '"';
    if Exec(ExpandConstant('{tmp}\DnevnikUpdateBackup.exe'), Arguments, '', SW_HIDE,
            ewWaitUntilTerminated, ExitCode) and (ExitCode = 0) then
      Exit;
    Log('Pre-update archive failed. Helper status: ' + IntToStr(ExitCode));
  except
    Log('Pre-update archive failed: ' + GetExceptionMessage);
  end;
  Result := 'Не можа да се създаде архив „Автоматичен архив.sqlite3“. Обновяването е спряно.';
end;
