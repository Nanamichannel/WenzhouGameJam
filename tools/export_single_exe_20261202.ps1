$ErrorActionPreference = 'Stop'
$sourceRoot = 'N:/apps/GamejamWenzhou/yongchang-killer'
$godotExportExe = 'N:/apps/android_build/godot/Godot_v4.7.2-stable_win64_console.exe'
$buildStamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$buildRoot = Join-Path 'N:/apps/GamejamWenzhou/build' "single_exe_$buildStamp"
$stagedProject = Join-Path $buildRoot 'project'
$artifactRoot = Join-Path $buildRoot 'artifact'
$artifactExe = Join-Path $artifactRoot '永昌杀手.exe'
New-Item -ItemType Directory -Path $stagedProject, $artifactRoot | Out-Null
[IO.File]::WriteAllText('N:/apps/GamejamWenzhou/build/latest_single_exe_build.txt', $buildRoot)

# Copy the current imported assets as well, so unchanged texture sequences do
# not need to be compressed again. No source checkout files are modified.
& robocopy $sourceRoot $stagedProject /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /XD build tmp output .git /XF '*.tmp' /NFL /NDL /NJH /NJS /NP *> (Join-Path $buildRoot 'copy.log')
if ($LASTEXITCODE -ge 8) { throw "Staging failed: $LASTEXITCODE" }

$projectPath = Join-Path $stagedProject 'project.godot'
$projectText = [IO.File]::ReadAllText($projectPath)
$projectText = [regex]::Replace($projectText, '(?m)^MCPRuntimeProbe=.*\r?\n', '')
$projectText = [regex]::Replace($projectText, '(?m)^enabled=PackedStringArray\([^\r\n]*\)', 'enabled=PackedStringArray()')
[IO.File]::WriteAllText($projectPath, $projectText)
foreach ($pluginName in @('godot_mcp', 'godot_mcp_toolkit')) {
    $pluginRoot = Join-Path $stagedProject "addons/$pluginName"
    if (Test-Path -LiteralPath $pluginRoot) { [IO.File]::WriteAllText((Join-Path $pluginRoot '.gdignore'), '') }
}

# Preserve the current workbook rules, skill tuning and spawn sheet inside the
# executable. The embedded copy is used before any external workbook lookup.
Copy-Item -LiteralPath 'N:/apps/GamejamWenzhou/策划案/数值表和关卡数据.xlsx' -Destination (Join-Path $stagedProject 'content/generated/standalone_workbook.xlsx')
$dbPath = Join-Path $stagedProject 'content/content_db.gd'
$dbText = [IO.File]::ReadAllText($dbPath)
$needle = "static func resolve_live_workbook_path() -> String:`n"
$replacement = "static func resolve_live_workbook_path() -> String:`n`tif FileAccess.file_exists(`"res://content/generated/standalone_workbook.xlsx`"):`n`t`treturn `"res://content/generated/standalone_workbook.xlsx`"`n"
$dbText = $dbText.Replace("`r`n", "`n")
if (-not $dbText.Contains($needle)) { throw 'Workbook resolution entry missing' }
[IO.File]::WriteAllText($dbPath, $dbText.Replace($needle, $replacement))

$savedMotion = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Godot/app_userdata/YongchangKiller/preparation_motion.cfg'
if (Test-Path -LiteralPath $savedMotion) {
    Copy-Item -LiteralPath $savedMotion -Destination (Join-Path $stagedProject 'content/tuning/preparation_motion.cfg')
}
$savedCharacter = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Godot/app_userdata/YongchangKiller/character_motion.json'
if (Test-Path -LiteralPath $savedCharacter) {
    Copy-Item -LiteralPath $savedCharacter -Destination (Join-Path $stagedProject 'content/tuning/character_motion.json')
}

$presetPath = Join-Path $stagedProject 'export_presets.cfg'
$presetText = [IO.File]::ReadAllText($presetPath)
$presetText = $presetText.Replace('debug/export_console_wrapper=1', 'debug/export_console_wrapper=0')
$presetText = $presetText.Replace('application/modify_resources=true', 'application/modify_resources=false')
$presetText = $presetText.Replace('include_filter="content/tuning/preparation_motion.cfg"', 'include_filter="content/tuning/preparation_motion.cfg, content/generated/standalone_workbook.xlsx"')
$presetText = $presetText.Replace('content/tuning/override.json"', 'content/tuning/override.json, addons/godot_mcp/*, addons/godot_mcp_toolkit/*"')
if (-not $presetText.Contains('binary_format/embed_pck=true')) { throw 'Embedded pack must be enabled' }
[IO.File]::WriteAllText($presetPath, $presetText)

Write-Output "STAGED: $buildRoot"
& $godotExportExe --headless --path $stagedProject --editor --import --quit --log-file (Join-Path $buildRoot 'import.log') *> (Join-Path $buildRoot 'import_console.log')
if ($LASTEXITCODE -ne 0) { throw "Import failed: $LASTEXITCODE" }
Write-Output 'IMPORT COMPLETE'
& $godotExportExe --headless --path $stagedProject --export-release 'Windows Desktop' $artifactExe --log-file (Join-Path $buildRoot 'export.log') *> (Join-Path $buildRoot 'export_console.log')
if ($LASTEXITCODE -ne 0) { throw "Export failed: $LASTEXITCODE" }
$artifacts = @(Get-ChildItem -LiteralPath $artifactRoot -File)
if ($artifacts.Count -ne 1 -or $artifacts[0].Extension -ne '.exe') { throw 'Expected exactly one EXE artifact' }
Write-Output "EXPORTED: $artifactExe"
Write-Output "BYTES: $($artifacts[0].Length)"
