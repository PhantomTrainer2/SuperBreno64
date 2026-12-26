<#
.SYNOPSIS
    Publica uma versao nova no GitHub: envia o codigo e o pacote que o botao Atualizar baixa.
.DESCRIPTION
    Commite as mudancas antes. O script compila a extensao em Release, monta e audita o pacote,
    marca a versao no projeto, faz o push e cria a versao em Releases. Precisa do GitHub CLI
    com a conta do repositorio: gh auth login
.EXAMPLE
    .\tools\publish_release.ps1 -Version 1.2.0 -Notes "Novo modo de jogo e correcoes."
.EXAMPLE
    .\tools\publish_release.ps1 -Version 1.2.0 -Notes "Teste" -DryRun
#>
param(
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [Parameter(Mandatory)][string]$Notes,
    # Faz tudo menos commit, push e publicacao
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$settings = Join-Path $root 'godot_project\project.godot'
$utf8 = New-Object Text.UTF8Encoding $false

function Invoke-Checked([string]$Name, [scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'
    & $Command 2>&1 | ForEach-Object { "$_" } | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$Name falhou (codigo $LASTEXITCODE)." }
}

$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) { $gh = Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe' }

Push-Location $root
try {
    & (Join-Path $PSScriptRoot 'sync_sm64ex.ps1')
    if (git status --porcelain) { throw 'Ha mudancas sem commit. Faca o commit antes de publicar.' }
    if ((git branch --show-current) -ne 'main') { throw 'Publique a partir da branch main.' }
    $tags = @(git tag --list 'v*' | ForEach-Object { [version]$_.Substring(1) } | Sort-Object)
    if ($tags -and [version]$Version -le $tags[-1]) { throw "A versao $Version nao e maior que a ultima, $($tags[-1])." }
    if (-not $DryRun) {
        if (-not (Test-Path $gh)) { throw 'Falta o GitHub CLI: winget install GitHub.cli' }
        Invoke-Checked 'O login no GitHub (gh auth login)' { & $gh auth status --active --hostname github.com }
    }

    $before = [IO.File]::ReadAllText($settings)
    [IO.File]::WriteAllText($settings, ($before -replace '(?m)^config/version="[^"]*"', "config/version=`"$Version`""), $utf8)
    try {
        & (Join-Path $PSScriptRoot 'build_gdextension.ps1') -Release
        & (Join-Path $PSScriptRoot 'package_release.ps1') -Zip -Notes $Notes
    } catch {
        [IO.File]::WriteAllText($settings, $before, $utf8)
        throw
    }
    if ($DryRun) {
        [IO.File]::WriteAllText($settings, $before, $utf8)
        Write-Host 'Ensaio terminado: nada foi enviado.'
        return
    }

    if (git status --porcelain) { Invoke-Checked 'O commit' { git commit -q -a -m "Versao $Version" } }
    Invoke-Checked 'O push' { git push origin main }
    # O gh so publica depois de enviar todos os arquivos, e cria a tag v$Version neste commit
    $text = Join-Path $root 'build\notes.md'
    [IO.File]::WriteAllText($text, "$Notes`n`nPrimeira vez: baixe **SuperBreno64.zip** e leia o LEIA-ME.txt. Quem ja joga: use o botao **Atualizar** no menu.", $utf8)
    $files = @(Join-Path $root 'dist\SuperBreno64.zip') + (Get-ChildItem (Join-Path $root 'dist\update') -File | ForEach-Object FullName)
    Invoke-Checked 'A publicacao' { & $gh release create "v$Version" $files --target (git rev-parse HEAD) --title "Versao $Version" --notes-file $text --latest }
    Invoke-Checked 'A tag' { git fetch -q origin tag "v$Version" }
} finally {
    Pop-Location
}
