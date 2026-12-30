# Run from any directory with Windows PowerShell 5.1 or PowerShell 7.
param([string]$Godot = $env:GODOT_BIN, [switch]$CleanImport)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..").Path
$project = Join-Path $root 'client'
$build = Join-Path $root 'build'
$output = Join-Path $build 'windows'
$zip = Join-Path $build 'SanFenTianXia-win64.zip'

if (-not $Godot) {
    $Godot = Get-Command godot_console, godot, godot4 -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty Source
    if (-not $Godot) {
        $Godot = 'D:\Program Files\Godot_v4.7-stable_win64.exe\Godot_v4.7-stable_win64_console.exe'
    }
}
if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw 'Set GODOT_BIN or pass -Godot with the path to Godot 4.7. Install its Windows export templates too.'
}
$Godot = (Get-Item -LiteralPath $Godot).FullName
$nativeWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT

function Invoke-GodotStep([string]$Program, [string]$Step, [string[]]$Arguments) {
    $log = Join-Path $build "$Step.log"
    Write-Host "Running $Step ... ($log)"
    & $Program --headless --log-file $log @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $log -PathType Leaf) -or
            (Select-String -LiteralPath $log -SimpleMatch 'ERROR:' -Quiet)) {
        throw "$Step failed. See $log"
    }
}

function Initialize-CleanProject([string]$Destination) {
    # Use the tracked project only. Never copy an existing editor cache or machine settings.
    $exclude = @('.env*', '*.pem', '*.key', '*.p12', '*.pfx', 'credentials*', 'secrets.*',
        'id_rsa', 'id_ed25519', 'id_ecdsa', 'override.cfg', '.godot/**') |
        ForEach-Object { ":(exclude,glob,icase)**/$_" }
    $paths = git -C $project ls-files -z -- . @exclude
    if ($LASTEXITCODE -ne 0 -or -not $paths) { throw 'Clean import requires a Git checkout.' }
    foreach ($relative in ($paths -split [char]0)) {
        if (-not $relative) { continue }
        if ([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|/)\.\.?(/|$)|[\\:]') {
            throw 'Invalid project path.'
        }
        $source = Get-Item -LiteralPath (Join-Path $project $relative) -Force
        if ($source.PSIsContainer -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Clean import requires regular project files.'
        }
        $target = Join-Path $Destination $relative
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        [IO.File]::Copy($source.FullName, $target)
    }
    # Keep the runtime GDExtension but skip the Terrain3D editor dock on a fresh runner.
    $settings = Join-Path $Destination 'project.godot'
    $utf8 = [Text.UTF8Encoding]::new($false)
    [IO.File]::AppendAllText($settings, "`n[editor_plugins]`nenabled=PackedStringArray()`n`n[rendering]`ntextures/vram_compression/import_s3tc_bptc=true`n", $utf8)
    $exportSettings = [IO.File]::ReadAllBytes($settings)
    # The custom theme loads a font that is unavailable until the first import finishes.
    [IO.File]::AppendAllText($settings, "`n[gui]`ntheme/custom=`"`"`n", $utf8)
    Invoke-GodotStep $Godot 'windows-import' @('--path', $Destination, '--import')
    [IO.File]::WriteAllBytes($settings, $exportSettings)
}

# Export into an empty directory so a previous build cannot leak into the ZIP.
New-Item -ItemType Directory -Path $output -Force | Out-Null
$stage = New-Item -ItemType Directory -Path "$build\windows-$([guid]::NewGuid())"
$tempZip = "$($stage.FullName).zip"
try {
    $exportProject = $project
    if ($CleanImport) {
        $exportProject = Join-Path $stage.FullName 'client'
        Initialize-CleanProject $exportProject
    }
    $payload = New-Item -ItemType Directory -Path (Join-Path $stage.FullName 'payload')
    $exe = Join-Path $payload.FullName 'SanFenTianXia.exe'
    Invoke-GodotStep $Godot 'windows-export' @('--path', $exportProject, '--export-release', 'Windows Desktop', $exe)
    foreach ($file in @('SanFenTianXia.exe', 'SanFenTianXia.pck', 'libterrain.windows.release.x86_64.dll')) {
        if ((Get-Item -LiteralPath (Join-Path $payload.FullName $file)).Length -eq 0) { throw "Empty export file: $file" }
    }
    Copy-Item -LiteralPath "$exportProject\addons\terrain_3d\LICENSE.txt" -Destination (Join-Path $payload.FullName 'Terrain3D-LICENSE.txt')
    foreach ($font in @('LXGWWenKai-OFL.txt', 'MaShanZheng-OFL.txt')) {
        Copy-Item -LiteralPath (Join-Path $exportProject "ui/fonts/$font") -Destination $payload.FullName
    }

    Write-Host 'Compressing Windows x64 release ...'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($payload.FullName, $tempZip)
    $size = (Get-ChildItem -LiteralPath $payload.FullName -File -Recurse | Measure-Object Length -Sum).Sum
    if ($nativeWindows) {
        $check = Join-Path $stage.FullName 'check'
        [System.IO.Compression.ZipFile]::ExtractToDirectory($tempZip, $check)
        Invoke-GodotStep (Join-Path $check 'SanFenTianXia.exe') 'windows-startup' @('--quit-after', '5')
    } else {
        Write-Warning 'Cross-export only. The Windows startup test runs on a Windows host.'
    }
    Get-ChildItem -LiteralPath $payload.FullName -Force | Move-Item -Destination $output -Force
    Move-Item -LiteralPath $tempZip -Destination $zip -Force
} finally {
    if ($stage.Parent.FullName -eq $build -and $stage.Name -like 'windows-*') {
        Remove-Item -LiteralPath $stage.FullName -Recurse -Force
        if (Test-Path -LiteralPath $tempZip) { Remove-Item -LiteralPath $tempZip -Force }
    }
}
Write-Host ('Unpacked: {0:N2} MiB  {1}' -f ($size / 1MB), $output)
Write-Host ('ZIP:      {0:N2} MiB  {1}' -f ((Get-Item -LiteralPath $zip).Length / 1MB), $zip)
