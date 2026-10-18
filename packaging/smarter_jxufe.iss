; 智慧er江财 Windows 安装包脚本（Inno Setup 6.7.3）
; ⚠ 改名只动 MyAppName（安装向导 / 开始菜单 / 桌面快捷方式 / 卸载项显示名）；
; AppId 与 DefaultDirName 是升级识别与安装目录的地基，**改名时不许动**。
#define MyAppName "智慧er江财"
#define MyAppVersion "2.0.0"
#define MyAppExeName "smarter_jxufe.exe"
#define MyAppId "835a6792-e874-4008-9741-62bab6676c5e"
; ⚠ 产物目录必须写成「不含 .. 的绝对路径」（2026-10-18 立）：
; `..\build\windows\...` 只是看着短，ISCC 会把它与实际文件名拼成字面串去开文件，
; 而**长度检查发生在 `..` 归一化之前**。校园百科那批百分号编码的 129 字符文件名
; 拼上 `packaging\..\` 后 = 271 > MAX_PATH → 报 `Source file "..." does not exist`，
; 整包编译中止（实测量过：258 字符的规范路径 ✓ / 271 字符的 `..` 路径 ✗）。
; SourcePath = 本 .iss 所在目录（带尾反斜杠），剔除尾斜杠再取父目录 = 仓库根。
#define RepoRoot ExtractFileDir(RemoveBackslash(SourcePath))

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=JXUFE Smart Assistant
DefaultDirName={autopf}\SmartJXUFE
DefaultGroupName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
OutputDir={#RepoRoot}\dist
OutputBaseFilename=SmartJXUFE-v{#MyAppVersion}-windows
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
SetupIconFile=..\windows\runner\resources\app_icon.ico


[Files]
Source: "{#RepoRoot}\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "运行 {#MyAppName}"; Flags: nowait postinstall skipifsilent



