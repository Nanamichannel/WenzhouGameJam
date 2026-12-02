param(
    [Parameter(Mandatory = $true)][string]$GodotExe,
    [Parameter(Mandatory = $true)][string]$WorkRoot,
    [Parameter(Mandatory = $true)][string]$OutputDir,
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$WorkbookPath = '',
    [string]$PresentationSettingsPath = (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Godot/app_userdata/YongchangKiller/preparation_motion.cfg'),
    [string]$CharacterSettingsPath = (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Godot/app_userdata/YongchangKiller/character_motion.json'),
    [string]$UserDataName = 'WenzhouClientClean_20261130'
)

$ErrorActionPreference = 'Stop'
$RepoRoot = [IO.Path]::GetFullPath($RepoRoot)
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot)
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
if (Test-Path -LiteralPath $WorkRoot) { throw "Build directory already exists: $WorkRoot" }
if (Test-Path -LiteralPath $OutputDir) { throw "Output directory already exists: $OutputDir" }
if ([string]::IsNullOrWhiteSpace($WorkbookPath)) {
    $WorkbookPath = Join-Path (Split-Path -Parent $RepoRoot) '策划案/数值表和关卡数据.xlsx'
}
if (-not (Test-Path -LiteralPath $GodotExe -PathType Leaf)) { throw 'Godot console executable missing' }
if (-not (Test-Path -LiteralPath $WorkbookPath -PathType Leaf)) { throw 'Workbook missing' }
$runtimeExe = Join-Path (Split-Path -Parent $GodotExe) ([IO.Path]::GetFileName($GodotExe).Replace('_console.exe', '.exe'))
if (-not (Test-Path -LiteralPath $runtimeExe -PathType Leaf)) { throw 'Matching standalone Godot runtime missing' }
$stagedProject = Join-Path $WorkRoot 'project'
New-Item -ItemType Directory -Path $stagedProject, $OutputDir | Out-Null
& robocopy $RepoRoot $stagedProject /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /XD .godot build tmp output .git /XF '*.tmp' /NFL /NDL /NJH /NJS /NP *> (Join-Path $WorkRoot 'copy.log')
if ($LASTEXITCODE -ge 8) { throw "Source staging failed: $LASTEXITCODE" }
if (-not (Test-Path -LiteralPath $PresentationSettingsPath -PathType Leaf)) {
    throw "Saved Godot presentation settings missing: $PresentationSettingsPath"
}
Copy-Item -LiteralPath $PresentationSettingsPath -Destination (Join-Path $stagedProject 'content/tuning/preparation_motion.cfg')
Copy-Item -LiteralPath $PresentationSettingsPath -Destination (Join-Path $OutputDir 'Godot动效参数快照.cfg')
if (Test-Path -LiteralPath $CharacterSettingsPath -PathType Leaf) {
    Copy-Item -LiteralPath $CharacterSettingsPath -Destination (Join-Path $stagedProject 'content/tuning/character_motion.json')
}

$projectPath = Join-Path $stagedProject 'project.godot'
$projectText = [IO.File]::ReadAllText($projectPath)
$projectText = $projectText.Replace('config/name="YongchangKiller"', "config/name=`"永昌杀手 · 测试版`"`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"$UserDataName`"")
$projectText = $projectText.Replace('PackedStringArray("4.7", "Mobile")', 'PackedStringArray("4.7", "GL Compatibility")')
$projectText = [regex]::Replace($projectText, '(?m)^MCPRuntimeProbe=.*\r?\n', '')
$projectText = [regex]::Replace($projectText, '(?m)^enabled=PackedStringArray\([^\r\n]*\)', 'enabled=PackedStringArray()')
$projectText = [regex]::Replace($projectText, '(?m)^rendering_device/driver.windows=.*\r?\n', '')
$projectText = $projectText.Replace('renderer/rendering_method="mobile"', "renderer/rendering_method=`"gl_compatibility`"`nrenderer/rendering_method.mobile=`"gl_compatibility`"")
$projectText += "`n[accessibility]`n`ngeneral/accessibility_support=2`ngeneral/accessibility_driver=`"dummy`"`n"
[IO.File]::WriteAllText($projectPath, $projectText)
$presetPath = Join-Path $stagedProject 'export_presets.cfg'
$presetText = [IO.File]::ReadAllText($presetPath).Replace('custom_features=""', 'custom_features="standalone_test"')
$presetText = $presetText.Replace('binary_format/embed_pck=true', 'binary_format/embed_pck=false')
$presetText = $presetText.Replace('application/modify_resources=true', 'application/modify_resources=false')
$presetText = $presetText.Replace('content/tuning/override.json"', 'content/tuning/override.json, addons/godot_mcp/*, addons/godot_mcp_toolkit/*"')
[IO.File]::WriteAllText($presetPath, $presetText)
foreach ($plugin in @('godot_mcp', 'godot_mcp_toolkit')) {
    $pluginDir = Join-Path $stagedProject "addons/$plugin"
    if (Test-Path -LiteralPath $pluginDir) { [IO.File]::WriteAllText((Join-Path $pluginDir '.gdignore'), '') }
}
$textureCount = 0
Get-ChildItem -LiteralPath (Join-Path $stagedProject 'Cailiao/UI/开始页面') -Recurse -File -Filter '*.import' | ForEach-Object {
    $textureText = [IO.File]::ReadAllText($_.FullName)
    if ($textureText -match '(?m)^compress/mode=4\r?$') {
        [IO.File]::WriteAllText($_.FullName, [regex]::Replace($textureText, '(?m)^compress/mode=4\r?$', 'compress/mode=2'))
        $textureCount += 1
    }
}
& $GodotExe --headless --path $stagedProject --editor --import --log-file (Join-Path $WorkRoot 'import.log') *> (Join-Path $WorkRoot 'import_console.log')
if ($LASTEXITCODE -ne 0) { throw "Clean resource import failed: $LASTEXITCODE" }
& $GodotExe --headless --path $stagedProject --export-pack 'Windows Desktop' (Join-Path $OutputDir '开始游戏.pck') --log-file (Join-Path $WorkRoot 'export.log') *> (Join-Path $WorkRoot 'export_console.log')
if ($LASTEXITCODE -ne 0) { throw "Resource export failed: $LASTEXITCODE" }
Copy-Item -LiteralPath $runtimeExe -Destination (Join-Path $OutputDir '开始游戏.exe')
Copy-Item -LiteralPath $WorkbookPath -Destination (Join-Path $OutputDir '数值表和关卡数据.xlsx')
if ((Get-FileHash -LiteralPath $runtimeExe).Hash -ne (Get-FileHash -LiteralPath (Join-Path $OutputDir '开始游戏.exe')).Hash) {
    throw 'Bundled runtime verification failed'
}
Write-Output "Built $OutputDir with $textureCount desktop texture imports. Run the native acceptance checks before delivery."
