; 머니북 Windows 설치 파일(Inno Setup 6). GitHub Actions(windows-build.yml)가 만든다.
;   iscc /DAppVersion=1.0.1 /DBuildNumber=2 /DSourceDir=<Release 폴더> /DOutDir=<출력> MoneyBook.iss
; - 관리자 권한 없이 사용자 폴더(%LOCALAPPDATA%\Programs\MoneyBook)에 설치한다.
; - AppId 는 업데이트·제거가 같은 앱으로 알아보는 값이라 절대 바꾸지 않는다.
; - 가계부 데이터는 %APPDATA% 아래에 있어 제거해도 지우지 않는다(다시 설치하면 그대로).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef BuildNumber
  #define BuildNumber "0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
; 개발용(/DDev)은 운영용과 따로 설치된다(이름·AppId·폴더가 다르다).
#ifdef Dev
  #define AppTitle "머니북 DEV"
  #define AppGuid "{{6B1E0C52-6E7A-4D59-9C55-2F5D2B8B7A11}"
  #define AppDirName "MoneyBookDev"
#else
  #define AppTitle "머니북"
  #define AppGuid "{{D1F49BD3-2636-41AB-A12D-0B871FAA4EAE}"
  #define AppDirName "MoneyBook"
#endif
#ifndef OutDir
  #define OutDir "..\..\build\windows\installer"
#endif

[Setup]
AppId={#AppGuid}
AppName={#AppTitle}
AppVersion={#AppVersion}
AppVerName={#AppTitle} {#AppVersion}
VersionInfoVersion={#AppVersion}.{#BuildNumber}
AppPublisher=Studio417
AppPublisherURL=https://moneybookplus.com/
AppSupportURL=https://moneybookplus.com/
DefaultDirName={localappdata}\Programs\{#AppDirName}
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
OutputBaseFilename=MoneyBook-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\MoneyBook.exe
UninstallDisplayName={#AppTitle}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppTitle}"; Filename: "{app}\MoneyBook.exe"
Name: "{autodesktop}\{#AppTitle}"; Filename: "{app}\MoneyBook.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\MoneyBook.exe"; Description: "{cm:LaunchProgram,{#AppTitle}}"; Flags: nowait postinstall skipifsilent
