$ErrorActionPreference = 'Stop'
$info = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'info.json') -Raw | ConvertFrom-Json
$name = $info.name + '_' + $info.version
$mods = Join-Path $env:APPDATA 'Factorio\mods'
foreach ($folder in @($info.name, $name)) {
    if (Test-Path -LiteralPath (Join-Path $mods $folder) -PathType Container) {
        throw "An unpacked copy of this mod exists in $mods."
    }
}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$temporary = Join-Path ([IO.Path]::GetTempPath()) ($name + '-' + [Guid]::NewGuid().ToString('N') + '.zip')
try {
    $archive = [IO.Compression.ZipFile]::Open($temporary, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in @('info.json', 'data.lua', 'control.lua', 'scripts\reset.lua', 'scripts\gui.lua', 'scripts\cliffs.lua',
                'scripts\scorch.lua',
                'graphics\regenerate-chunk-tool.png', 'graphics\regenerate-chunk-tool-small.png',
                'locale\en\regenerate-chunk-tool.cfg', 'thumbnail.png', 'README.md', 'LICENSE', 'changelog.txt')) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $PSScriptRoot $file),
                ($name + '/' + $file.Replace('\', '/')), [IO.Compression.CompressionLevel]::Optimal) | Out-Null
        }
    } finally {
        $archive.Dispose()
    }
    New-Item -ItemType Directory -Path $mods -Force | Out-Null
    $project = Join-Path $PSScriptRoot ($name + '.zip')
    $installed = Join-Path $mods ($name + '.zip')
    Copy-Item -LiteralPath $temporary -Destination $project -Force
    Copy-Item -LiteralPath $temporary -Destination $installed -Force
    Write-Output "Project ZIP: $project"
    Write-Output "Factorio mods ZIP: $installed"
} finally {
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
}
