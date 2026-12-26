<#
.SYNOPSIS
    Troca os arquivos do jogo pelos baixados em update\new e abre o jogo de novo.
.DESCRIPTION
    Quem chama e o jogo (updater.gd), que ja conferiu os arquivos e esta fechando. Os antigos
    ficam em update\old ate o fim: se algo falhar, eles voltam e o jogo abre na versao de antes.
#>
param(
    [Parameter(Mandatory)][string]$Folder,
    [Parameter(Mandatory)][int]$GameProcess
)

$ErrorActionPreference = 'Stop'
$Folder = [IO.Path]::GetFullPath($Folder)
$work = Join-Path $Folder 'update'
$new = Join-Path $work 'new'
$old = Join-Path $work 'old'
$game = Join-Path $Folder 'SuperBreno64.exe'
$changed = New-Object Collections.Generic.List[string]

# O antivirus ou o proprio jogo, fechando, podem segurar um arquivo por um instante
function Move-WithRetry([string]$From, [string]$To) {
    New-Item -ItemType Directory -Force (Split-Path $To) | Out-Null
    for ($attempt = 1; ; $attempt++) {
        try { [IO.File]::Move($From, $To); return } catch { if ($attempt -ge 40) { throw } }
        Start-Sleep -Milliseconds 250
    }
}

$failure = Join-Path $Folder 'update_error.log'

try {
    if (Test-Path -LiteralPath $failure) { Remove-Item -LiteralPath $failure }
    Wait-Process -Id $GameProcess -Timeout 60 -ErrorAction SilentlyContinue
    foreach ($file in Get-ChildItem -LiteralPath $new -Recurse -File) {
        $path = $file.FullName.Substring($new.Length + 1)
        $target = Join-Path $Folder $path
        $changed.Add($path)
        if (Test-Path -LiteralPath $target) { Move-WithRetry $target (Join-Path $old $path) }
        Move-WithRetry $file.FullName $target
    }
} catch {
    [IO.File]::WriteAllText($failure, "$_")
    $ErrorActionPreference = 'Continue'
    foreach ($path in $changed) {
        $target = Join-Path $Folder $path
        $backup = Join-Path $old $path
        if (Test-Path -LiteralPath $backup) {
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
            Move-WithRetry $backup $target
        }
    }
    [IO.File]::WriteAllText((Join-Path $Folder 'update_failed'), '') # O menu avisa e apaga
}
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
# Pelo Explorer, como em um duplo clique: aberto daqui, o jogo herdaria um console que se
# fecha com este script, e depois nao conseguiria abrir o PowerShell do assistente
Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList "`"$game`""
