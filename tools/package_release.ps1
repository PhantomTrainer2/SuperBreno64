<#
.SYNOPSIS
    Monta dist\SuperBreno64: o jogo exportado e o que o assistente usa na primeira execucao.
.DESCRIPTION
    Nao leva nada da Nintendo; tools\audit_package.py confere no fim.
    Compile antes a extensao: .\tools\build_gdextension.ps1 -Release
.EXAMPLE
    .\tools\package_release.ps1 -Zip
#>
param(
    # Cria tambem dist\SuperBreno64.zip e, em dist\update, o que o botao Atualizar baixa
    [switch]$Zip,
    # O que mudou, mostrado ao jogador antes de atualizar
    [string]$Notes = '',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [string]$BfresAddon = (Join-Path $env:APPDATA 'Blender Foundation\Blender\4.5\extensions\user_default\io_scene_bfres'),
    [string]$BlenderLicense = 'C:\Program Files\Blender Foundation\Blender 4.5\license\spdx\GPL-3.0-or-later.txt'
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'godot_project'
$dist = Join-Path $root 'dist\SuperBreno64'
$setup = Join-Path $dist 'setup'
$staging = Join-Path $root 'build\package'
$tar = "$env:SystemRoot\System32\tar.exe"

foreach ($file in $Godot, $BfresAddon, $BlenderLicense, (Join-Path $project 'bin\sm64_runtime.windows.template_release.x86_64.dll')) {
    if (-not (Test-Path $file)) { throw "Nao encontrado: $file" }
}
if (Test-Path (Join-Path $dist 'game_data')) {
    throw "Ha um jogo construido em $dist\game_data, com arquivos da Nintendo. Apague ou mova essa pasta antes."
}
foreach ($folder in $dist, $staging) {
    if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
    New-Item -ItemType Directory $folder | Out-Null
}
New-Item -ItemType Directory $setup | Out-Null

function Invoke-Checked([string]$Name, [scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'
    $output = & $Command 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { $output | Select-Object -Last 30; throw "$Name falhou (codigo $LASTEXITCODE)." }
}

# Resume arquivos de texto; o CRLF do Windows nao conta
function Get-Fingerprint([string[]]$Files, [string]$Extra = '') {
    $text = $Extra
    foreach ($file in $Files | Sort-Object { Split-Path $_ -Leaf }) {
        $text += "`n== $(Split-Path $file -Leaf)`n" + [IO.File]::ReadAllText($file).Replace("`r`n", "`n")
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).Replace('-', '').ToLower().Substring(0, 16)
}

# O jogo
Invoke-Checked 'A exportacao' { & $Godot --headless --path $project --export-release Windows (Join-Path $dist 'SuperBreno64.exe') 2>&1 | ForEach-Object { "$_" } }
foreach ($name in 'SuperBreno64.exe', 'SuperBreno64.pck', 'sm64_runtime.windows.template_release.x86_64.dll') {
    if (-not (Test-Path (Join-Path $dist $name))) { throw "A exportacao nao gerou $name." }
}

# O codigo do sm64ex, como no repositorio dele, com as nossas alteracoes: nada extraido da ROM
$source = Join-Path $staging 'sm64ex'
New-Item -ItemType Directory $source | Out-Null
$vendor = Join-Path $root 'vendor\sm64ex'
$commit = (Select-String -Path (Join-Path $PSScriptRoot 'patches\VERSIONS.txt') -Pattern '^sm64ex (\S+)').Matches[0].Groups[1].Value
# O jogador so refaz a parte de game_data cuja assinatura mudou
$converters = Get-ChildItem (Join-Path $PSScriptRoot 'smo') -Filter '*.py' | Where-Object Name -ne 'compress_textures.py' | ForEach-Object FullName
$parts = [ordered]@{
    core = Get-Fingerprint -Extra $commit (@(Get-ChildItem (Join-Path $PSScriptRoot 'patches\headless') -File -Recurse | ForEach-Object FullName) +
        (Join-Path $PSScriptRoot 'patches\sm64ex_headless.patch') + (Join-Path $PSScriptRoot 'setup\build_core.sh') + (Join-Path $root 'gdextension\include\sm64_bridge.h'))
    models = Get-Fingerprint -Extra $commit (@($converters) + (Join-Path $project 'scripts\asset_cooker.gd') +
        (Join-Path $project 'scripts\layered_images.gd') + (Join-Path $root 'gdextension\src\block_compressor.cpp'))
}
[IO.File]::WriteAllText((Join-Path $setup 'parts.json'), ($parts | ConvertTo-Json))
# Reaproveitado enquanto o codigo for o mesmo: refeito, teria outro SHA-256 e todos o baixariam de novo
$cachedSource = Join-Path $root "build\sm64ex-$($parts.core).zip"
if (-not (Test-Path $cachedSource)) {
    Invoke-Checked 'O git archive' { git -C $vendor -c core.autocrlf=false archive -o "$staging\source.tar" $commit }
    Invoke-Checked 'A extracao' { & $tar -xf "$staging\source.tar" -C $source }
    foreach ($unused in 'tools\ido5.3_compiler', 'doxygen', 'lib\discord') {
        Remove-Item (Join-Path $source $unused) -Recurse -Force
    }
    # Fora de um repositorio, senao o git ignora a pasta por estar dentro deste
    Invoke-Checked 'A alteracao do codigo' {
        $env:GIT_CEILING_DIRECTORIES = $staging
        Push-Location $source
        try { git -c core.autocrlf=false apply --ignore-whitespace (Join-Path $PSScriptRoot 'patches\sm64ex_headless.patch') } finally { Pop-Location }
    }
    Copy-Item (Join-Path $PSScriptRoot 'patches\headless') (Join-Path $source 'src\pc\headless') -Recurse
    New-Item -ItemType Directory (Join-Path $staging 'include') | Out-Null
    Copy-Item (Join-Path $root 'gdextension\include\sm64_bridge.h') (Join-Path $staging 'include')
    Invoke-Checked 'O sm64ex.zip' { & $tar -a -cf "$staging\sm64ex.zip" -C $staging sm64ex include }
    Move-Item "$staging\sm64ex.zip" $cachedSource
}
Copy-Item $cachedSource (Join-Path $setup 'sm64ex.zip')

# O leitor de BFRES (GPL 3), so com o que o Windows usa
$addon = Join-Path $staging 'io_scene_bfres'
Copy-Item $BfresAddon $addon -Recurse
Get-ChildItem $addon -Recurse -Directory -Filter '__pycache__' | Remove-Item -Recurse -Force
Copy-Item $BlenderLicense (Join-Path $addon 'LICENSE')
$manifest = [IO.File]::ReadAllText((Join-Path $addon 'blender_manifest.toml')) -replace '(?s)\r?\n# BEGIN GENERATED CONTENT.*$', ''
$manifest = $manifest -replace '(?m)^platforms = .*$', 'platforms = ["windows-x64"]' -replace '(?m)^\s*"\./wheels/.*(macosx|manylinux).*\r?\n', ''
[IO.File]::WriteAllText((Join-Path $addon 'blender_manifest.toml'), $manifest)
Invoke-Checked 'O io_scene_bfres.zip' { & $tar -a -cf (Join-Path $setup 'io_scene_bfres.zip') -C $addon (Get-ChildItem $addon -Name) } # Com "./" o Blender nao instala

# O assistente e a conversao
Copy-Item (Join-Path $PSScriptRoot 'setup\*') $setup
foreach ($script in Get-ChildItem $setup -Filter '*.sh') { # O bash nao aceita CRLF
    [IO.File]::WriteAllText($script.FullName, [IO.File]::ReadAllText($script.FullName).Replace("`r`n", "`n"))
}
New-Item -ItemType Directory (Join-Path $setup 'smo') | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'smo\*.py') (Join-Path $setup 'smo') -Exclude 'compress_textures.py'
Copy-Item (Join-Path $PSScriptRoot 'package\*') $dist
Remove-Item $staging -Recurse -Force

& (Join-Path $root '.venv\Scripts\python.exe') -I (Join-Path $PSScriptRoot 'audit_package.py') $dist --rom (Join-Path $vendor 'baserom.us.z64')
if ($LASTEXITCODE -ne 0) { throw 'A auditoria encontrou arquivos que nao podem ser distribuidos.' }
if ($Zip) {
    $archive = "$dist.zip"
    if (Test-Path $archive) { Remove-Item $archive }
    Invoke-Checked 'O .zip' { & $tar -a -cf $archive -C (Split-Path $dist) 'SuperBreno64' }
    Write-Host ("{0}: {1:n1} MB" -f $archive, ((Get-Item $archive).Length / 1e6))

    # As atualizacoes: o motor e o codigo do SM64 quase nunca mudam, por isso ficam a parte
    $update = Join-Path $root 'dist\update'
    if (Test-Path $update) { Remove-Item $update -Recurse -Force }
    New-Item -ItemType Directory $update | Out-Null
    $all = Get-ChildItem $dist -Recurse -File | ForEach-Object { $_.FullName.Substring($dist.Length + 1).Replace('\', '/') }
    $separate = @{ 'motor.zip' = 'SuperBreno64.exe'; 'codigo.zip' = 'setup/sm64ex.zip' }
    $packs = foreach ($name in 'jogo.zip', 'codigo.zip', 'motor.zip') {
        $inside = if ($separate[$name]) { @($separate[$name]) } else { @($all | Where-Object { $_ -notin $separate.Values }) }
        $pack = Join-Path $update $name
        Invoke-Checked "O $name" { & $tar -a -cf $pack -C $dist $inside }
        $hashes = [ordered]@{}
        foreach ($path in $inside) { $hashes[$path] = (Get-FileHash (Join-Path $dist $path) -Algorithm SHA256).Hash.ToLower() }
        [ordered]@{ name = $name; size = (Get-Item $pack).Length; sha256 = (Get-FileHash $pack -Algorithm SHA256).Hash.ToLower(); files = $hashes }
    }
    $version = (Select-String -Path (Join-Path $project 'project.godot') -Pattern '^config/version="([\d.]+)"').Matches[0].Groups[1].Value
    $index = [ordered]@{ version = $version; notes = $Notes; packs = @($packs) } | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText((Join-Path $update 'update.json'), $index, (New-Object Text.UTF8Encoding $false))
    foreach ($pack in $packs) { Write-Host ("Atualizacao {0}: {1:n1} MB" -f $pack.name, ($pack.size / 1e6)) }
}
Write-Host "Pacote pronto: $dist"
