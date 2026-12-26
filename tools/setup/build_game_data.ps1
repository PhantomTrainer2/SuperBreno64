<#
.SYNOPSIS
    Constroi game_data a partir dos jogos do proprio jogador. Quem chama e o assistente do jogo.
.DESCRIPTION
    1. Baixa o sm64ex do repositorio dele, aplica as alteracoes de core\ e compila
       libsm64_core.dll com o MSYS2 e a ROM
    2. Extrai do RomFS do Odyssey os arquivos usados e converte os modelos no Blender
    3. Prepara as texturas e malhas para a placa de video, com o proprio jogo sem janela
    Tudo e feito em uma pasta de trabalho, apagada no fim: o caminho do jogo pode ter espacos
    e acentos, que o make nao aceita. game_data so e trocada quando tudo deu certo.
    As linhas "@@ <porcentagem> <etapa>" sao a barra de progresso.
#>
param(
    [Parameter(Mandatory)][string]$Rom,
    [Parameter(Mandatory)][string]$RomFs,
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$Game,
    [Parameter(Mandatory)][string]$Msys2,
    [Parameter(Mandatory)][string]$Blender,
    [int]$Version = 1,
    # Refaz so uma parte; a outra fica como esta em $Output
    [ValidateSet('', 'core', 'models')][string]$Only = '',
    [string]$Work = (Join-Path $env:ProgramData 'SuperBreno64\build')
)

$ErrorActionPreference = 'Stop'
$ROM_SHA1 = '9BEF1128717F958171A4AFAC3ED78EE2BB4E86CE'
$CORE_LINES = 6500 # Linhas que o make escreve, para a barra de progresso
$Output = [IO.Path]::GetFullPath($Output)

[IO.Directory]::CreateDirectory($Output) | Out-Null
$stream = New-Object IO.FileStream (Join-Path $Output 'setup.log'), 'Create', 'Write', 'ReadWrite'
$log = New-Object IO.StreamWriter $stream, (New-Object Text.UTF8Encoding $false)
$log.AutoFlush = $true

function Write-Log([string]$Text) { $log.WriteLine($Text) }
function Set-Progress([double]$Percent, [string]$Stage) { Write-Log ('@@ {0} {1}' -f [int]$Percent, $Stage) }

# Roda um programa e passa cada linha dele ao log; $OnLine recebe a linha
function Invoke-Tool([string]$Name, [string]$Exe, [string[]]$Arguments, [scriptblock]$OnLine = {}) {
    $ErrorActionPreference = 'Continue' # O PowerShell 5.1 trata stderr como erro
    & $Exe @Arguments 2>&1 | ForEach-Object {
        $line = "$_".TrimEnd()
        if ($line) { Write-Log $line; & $OnLine $line }
    }
    if ($LASTEXITCODE -ne 0) { throw "$Name falhou (codigo $LASTEXITCODE)." }
}

# Passa ao log o que o core escreveu desde a ultima vez
function Copy-CoreLog {
    if (-not (Test-Path -LiteralPath $coreLog)) { return }
    $file = New-Object IO.FileStream $coreLog, 'Open', 'Read', 'ReadWrite'
    try {
        $null = $file.Seek($script:corePosition, 'Begin')
        $data = New-Object byte[] ($file.Length - $script:corePosition)
        $count = $file.Read($data, 0, $data.Length)
        $end = if ($count) { [Array]::LastIndexOf($data, [byte]10, $count - 1) + 1 } else { 0 }
        if ($end) {
            $script:corePosition += $end
            $text = [Text.Encoding]::UTF8.GetString($data, 0, $end)
            $script:coreLines += $text.Split("`n").Count - 1
            $log.Write($text)
        }
    } finally { $file.Dispose() }
}

function Update-Progress {
    Copy-CoreLog
    $done = [Math]::Min($script:coreLines / $CORE_LINES, 1)
    $done = switch ($Only) { 'core' { $done } 'models' { $script:converted } default { (50 * $done + 36 * $script:converted) / 86 } }
    Set-Progress (2 + 86 * $done) 'construir'
}

function Remove-Work {
    if (-not (Test-Path -LiteralPath $Work)) { return }
    & cmd.exe /c rd /s /q "$Work" 2>&1 | Out-Null # Muito mais rapido que Remove-Item: sao milhares de arquivos
    if (Test-Path -LiteralPath $Work) { throw "nao foi possivel apagar $Work" }
}

$coreLog = Join-Path $Work 'core.log'
$corePosition = 0
$coreLines = 0
$converted = 0
$core = $null
$code = 1
try {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Set-Progress 0 'preparar'
    if ((Get-FileHash -LiteralPath $Rom -Algorithm SHA1).Hash -ne $ROM_SHA1) { throw 'A ROM nao e a versao americana (US) original em .z64.' }
    $objectData = @((Join-Path $RomFs 'ObjectData'), (Join-Path $RomFs 'romfs\ObjectData')) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $objectData) { throw "Falta a pasta ObjectData em $RomFs." }
    $python = Get-Item (Join-Path (Split-Path $Blender) '*\python\bin\python.exe') | Select-Object -First 1 -ExpandProperty FullName
    if (-not $python) { throw 'O Python do Blender nao foi encontrado.' }
    $archives = & $python -I (Join-Path $PSScriptRoot 'smo\list_models.py') --archives
    $missing = $archives | Where-Object { -not (Test-Path -LiteralPath (Join-Path $objectData "$_.szs")) }
    if ($missing) { throw "O RomFS esta incompleto; faltam em ObjectData: $($missing -join ', ')" }

    Remove-Work # De uma construcao interrompida
    New-Item -ItemType Directory -Force $Work | Out-Null
    # O endereco leva o commit: e sempre o mesmo codigo
    Set-Progress 1 'baixar'
    $changes = Join-Path $PSScriptRoot 'core'
    $commit, $repository = (Select-String -LiteralPath (Join-Path $changes 'VERSIONS.txt') -Pattern '^sm64ex (\S+) (\S+)\.git').Matches[0].Groups[1, 2].Value
    $archive = Join-Path $Work 'sm64ex.zip'
    try {
        Invoke-Tool 'O download' "$env:SystemRoot\System32\curl.exe" @('-sSL', '--fail', '--retry', '3', '--connect-timeout', '20', '-o', $archive, "$repository/archive/$commit.zip")
    } catch { throw "Nao foi possivel baixar o codigo do sm64ex de $repository. Confira a internet e tente de novo." }
    Invoke-Tool 'A extracao do codigo' "$env:SystemRoot\System32\tar.exe" @('-xf', $archive, '-C', $Work)
    $source = Join-Path $Work 'sm64ex'
    Rename-Item -LiteralPath (Join-Path $Work "sm64ex-$commit") 'sm64ex'
    Copy-Item -LiteralPath (Join-Path $changes 'headless') (Join-Path $source 'src\pc\headless') -Recurse
    Copy-Item -LiteralPath (Join-Path $changes 'include') $Work -Recurse
    Copy-Item -LiteralPath (Join-Path $changes 'sm64ex_headless.patch') $Work
    Invoke-Tool 'A alteracao do codigo' (Join-Path $Msys2 'usr\bin\patch.exe') @('-p1', '--batch', '--forward', '-d', $source.Replace('\', '/'), '-i', "$Work\sm64ex_headless.patch".Replace('\', '/'))
    Copy-Item -LiteralPath $Rom (Join-Path $source 'baserom.us.z64')

    # O core compila enquanto o Blender converte: os dois juntos levam quase o tempo de um
    Update-Progress
    $env:MSYSTEM = 'MINGW64'
    $env:OS = 'Windows_NT' # O Makefile detecta o Windows por esta variavel
    $env:SM64_SOURCE = $source
    if ($Only -ne 'models') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'build_core.sh') $Work
        $core = Start-Process (Join-Path $Msys2 'usr\bin\bash.exe') @('-l', "$Work\build_core.sh".Replace('\', '/')) -PassThru -WindowStyle Hidden -RedirectStandardOutput $coreLog
        $null = $core.Handle # Sem isto o PowerShell 5.1 perde o codigo de saida
    }

    if ($Only -ne 'core') {
        $env:SMO_EXTRACTED = Join-Path $Work 'extracted'
        $env:SMO_OUTPUT = Join-Path $Work 'converted'
        $env:SM64EX_DIR = $source
        # Uma configuracao so para isto: nao mexe na do Blender do jogador. Ele ignora a pasta se ela nao existir
        $env:BLENDER_USER_RESOURCES = Join-Path $Work 'blender'
        New-Item -ItemType Directory -Force $env:SMO_OUTPUT, $env:BLENDER_USER_RESOURCES | Out-Null
        Invoke-Tool 'A extracao do Odyssey' $python (@('-I', (Join-Path $PSScriptRoot 'smo\extract_szs.py'), '--romfs', $RomFs, '--out', $env:SMO_EXTRACTED) + $archives)
        Write-Log ('-- Odyssey extraido em {0:n0} s' -f $clock.Elapsed.TotalSeconds)
        $script:converted = 0.1
        Update-Progress
        Invoke-Tool 'A instalacao do io_scene_bfres' $Blender @('--command', 'extension', 'install-file', '--repo', 'user_default', '--enable', (Join-Path $PSScriptRoot 'io_scene_bfres.zip'))
        if (-not (Test-Path (Join-Path $env:BLENDER_USER_RESOURCES 'extensions\user_default\io_scene_bfres'))) { throw 'O Blender nao instalou o io_scene_bfres.' }
        $models = @(& $python -I (Join-Path $PSScriptRoot 'smo\list_models.py') | ForEach-Object { ($_ -split ' ')[0] })
        Invoke-Tool 'A conversao dos modelos' $Blender (@('-b', '--python-exit-code', '1', '--python', (Join-Path $PSScriptRoot 'smo\convert.py'), '--') + $models) {
            if ($args[0] -match '\.glb: ') { $script:converted += 0.8 / $models.Count }
            Update-Progress
        }
        Invoke-Tool 'A conversao das texturas' $Blender @('-b', '--python-exit-code', '1', '--python', (Join-Path $PSScriptRoot 'smo\detail.py'))
        $script:converted = 1
        Write-Log ('-- modelos convertidos em {0:n0} s' -f $clock.Elapsed.TotalSeconds)
    }
    if ($core) {
        while (-not $core.WaitForExit(500)) { Update-Progress }
        Update-Progress
        if ($core.ExitCode -ne 0) { throw "A compilacao do core falhou (codigo $($core.ExitCode))." }
        Write-Log ('-- core pronto em {0:n0} s' -f $clock.Elapsed.TotalSeconds)
    }

    if ($Only -ne 'core') {
        Set-Progress 88 'cozinhar'
        $cooked = Join-Path $Work 'smo'
        Invoke-Tool 'A preparacao dos arquivos' $Game @('--headless', '--', "--cook=$($env:SMO_OUTPUT)", "--out=$cooked") {
            if ($args[0] -match '^preparado (\d+)/(\d+)') { Set-Progress (88 + 10 * $Matches[1] / $Matches[2]) 'cozinhar' }
        }
    }

    # O manifesto sai primeiro e volta por ultimo: sem ele, o jogo sabe que falta algo
    Set-Progress 98 'guardar'
    $manifest = Join-Path $Output 'setup.json'
    $target = Join-Path $Output 'smo'
    if (Test-Path -LiteralPath $manifest) { Remove-Item -LiteralPath $manifest -Force }
    if ($Only -ne 'core') {
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        Copy-Item -LiteralPath $cooked $target -Recurse
    }
    if ($Only -ne 'models') { Copy-Item -LiteralPath (Join-Path $source 'build\us_headless\libsm64_core.dll') $Output -Force }
    $files = [ordered]@{ 'libsm64_core.dll' = (Get-Item -LiteralPath (Join-Path $Output 'libsm64_core.dll')).Length }
    Get-ChildItem -LiteralPath $target -File | ForEach-Object { $files["smo/$($_.Name)"] = $_.Length }
    # De que versao sao as partes: GameFiles.find_problem compara com parts.json a cada abertura
    $parts = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'parts.json')) | ConvertFrom-Json
    $json = @{ version = $Version; parts = $parts; files = $files } | ConvertTo-Json
    [IO.File]::WriteAllText($manifest, $json, (New-Object Text.UTF8Encoding $false))
    Write-Log ('-- tudo pronto em {0:n0} s' -f $clock.Elapsed.TotalSeconds)
    Set-Progress 99 'limpar'
    # Ate a versao 1.1.1 o codigo vinha no pacote
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'sm64ex.zip') -Force -ErrorAction SilentlyContinue
    $code = 0
} catch {
    $message = $_.Exception.Message
    try { Copy-CoreLog } catch { }
    Write-Log "@@erro $message"
} finally {
    if ($core -and -not $core.HasExited) { & taskkill.exe /PID $core.Id /T /F 2>&1 | Out-Null; Start-Sleep 1 }
    # Aqui ficam copias da ROM e dos arquivos do Odyssey
    try { Remove-Work } catch { Write-Log "Sobrou a pasta ${Work}: $($_.Exception.Message)" }
    if ($code -eq 0) { Set-Progress 100 'pronto' }
    $log.Dispose()
}
exit $code
