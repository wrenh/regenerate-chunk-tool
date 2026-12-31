param(
    [Parameter(Mandatory = $true)]
    [string]$FactorioPath,
    [switch]$SpaceAge
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $FactorioPath -PathType Leaf)) {
    throw "Factorio executable not found: $FactorioPath"
}
$repository = Split-Path -Parent $PSScriptRoot
$dataPath = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $FactorioPath) '..\..\data'))
if ($SpaceAge -and -not (Test-Path -LiteralPath (Join-Path $dataPath 'space-age'))) {
    throw 'Space Age is not installed.'
}
$root = Join-Path $PSScriptRoot ('run-' + [Guid]::NewGuid().ToString('N'))
$mods = Join-Path $root 'mods'
$mod = Join-Path $mods 'regenerate-chunk-tool'
$userData = Join-Path $root 'user-data'
$scenario = Join-Path $userData 'scenarios\regenerate-chunk-tests'
New-Item -ItemType Directory -Path $mod, $scenario | Out-Null
foreach ($file in @('info.json', 'data.lua')) {
    Copy-Item -LiteralPath (Join-Path $repository $file) -Destination $mod
}
foreach ($directory in @('scripts', 'locale', 'graphics')) {
    Copy-Item -LiteralPath (Join-Path $repository $directory) -Destination $mod -Recurse
}
Copy-Item -LiteralPath (Join-Path $repository 'control.lua') -Destination (Join-Path $mod 'production.lua')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scenario\mod-control.lua') -Destination (Join-Path $mod 'control.lua')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scenario\data-final-fixes.lua') -Destination $mod
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scenario\unit-tests.lua') -Destination $mod
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scenario\control.lua') -Destination $scenario
@('[path]', ('read-data=' + $dataPath), ('write-data=' + $userData),
    '[other]', 'enable-crash-log-uploading=false') |
    Set-Content -LiteralPath (Join-Path $root 'config.ini') -Encoding ASCII
$enabled = @(@{ name = 'base'; enabled = $true }, @{ name = 'regenerate-chunk-tool'; enabled = $true })
foreach ($name in @('elevated-rails', 'quality', 'recycler', 'space-age')) {
    if (Test-Path -LiteralPath (Join-Path $dataPath $name)) {
        $enabled += @{ name = $name; enabled = [bool]$SpaceAge }
    }
}
@{ mods = $enabled } | ConvertTo-Json -Depth 4 |
    Set-Content -LiteralPath (Join-Path $mods 'mod-list.json') -Encoding ASCII
$arguments = @(
    '--config', ('"' + (Join-Path $root 'config.ini') + '"'),
    '--mod-directory', ('"' + $mods + '"'),
    '--test-scenario', 'regenerate-chunk-tests',
    '--test-ticks', '1500',
    '--disable-audio'
)
$process = Start-Process -FilePath $FactorioPath -ArgumentList $arguments -Wait -PassThru `
    -RedirectStandardOutput (Join-Path $root 'stdout.txt') `
    -RedirectStandardError (Join-Path $root 'stderr.txt')
$log = Join-Path $userData 'factorio-current.log'
if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $log) -or
    -not (Select-String -LiteralPath $log -SimpleMatch 'REGENERATE_CHUNK_TESTS_PASSED' -Quiet)) {
    foreach ($path in @($log, (Join-Path $root 'stderr.txt'))) {
        if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Tail 40 }
    }
    throw "Chunk regeneration tests failed. Files retained at: $root"
}
Select-String -LiteralPath $log -SimpleMatch 'REGENERATE_CHUNK_TEST:' |
    ForEach-Object { $_.Line }
Write-Output 'Regenerate Chunk Tool tests passed.'
Remove-Item -LiteralPath $root -Recurse -Force
