# Run from any directory with Windows PowerShell 5.1 or PowerShell 7.
param([string]$Godot = $env:GODOT_BIN)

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

function Invoke-GodotStep([string]$Program, [string]$Step, [string[]]$Arguments) {
    $log = Join-Path $build "$Step.log"
    Write-Host "Running $Step ... ($log)"
    & $Program --headless --log-file $log @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $log -Pattern '^(SCRIPT )?ERROR:' -Quiet)) {
        throw "$Step failed. See $log"
    }
}

# Export into an empty directory so a previous build cannot leak into the ZIP.
New-Item -ItemType Directory -Path $output -Force | Out-Null
$stage = New-Item -ItemType Directory -Path "$build\windows-$([guid]::NewGuid())"
$tempZip = "$($stage.FullName).zip"
try {
    $exe = Join-Path $stage.FullName 'SanFenTianXia.exe'
    Invoke-GodotStep $Godot 'windows-export' @('--path', $project, '--export-release', 'Windows Desktop', $exe)
    foreach ($file in @('SanFenTianXia.exe', 'SanFenTianXia.pck', 'libterrain.windows.release.x86_64.dll')) {
        if ((Get-Item -LiteralPath (Join-Path $stage.FullName $file)).Length -eq 0) { throw "Empty export file: $file" }
    }
    Invoke-GodotStep $exe 'windows-startup' @('--quit-after', '3')
    Copy-Item -LiteralPath "$project\addons\terrain_3d\LICENSE.txt" -Destination (Join-Path $stage.FullName 'Terrain3D-LICENSE.txt')

    Write-Host 'Compressing Windows x64 release ...'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stage.FullName, $tempZip)
    $size = (Get-ChildItem -LiteralPath $stage.FullName -File -Recurse | Measure-Object Length -Sum).Sum
    Get-ChildItem -LiteralPath $stage.FullName -Force | Move-Item -Destination $output -Force
    Move-Item -LiteralPath $tempZip -Destination $zip -Force
} finally {
    if ($stage.Parent.FullName -eq $build -and $stage.Name -like 'windows-*') {
        Remove-Item -LiteralPath $stage.FullName -Recurse -Force
        if (Test-Path -LiteralPath $tempZip) { Remove-Item -LiteralPath $tempZip -Force }
    }
}
Write-Host ('Unpacked: {0:N2} MiB  {1}' -f ($size / 1MB), $output)
Write-Host ('ZIP:      {0:N2} MiB  {1}' -f ((Get-Item -LiteralPath $zip).Length / 1MB), $zip)
