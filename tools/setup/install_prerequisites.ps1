<#
.SYNOPSIS
    Instala o que falta para construir o jogo: MSYS2 com o MinGW64 e o Python, e o Blender 4.5.
.DESCRIPTION
    Usa o winget, que vem com o Windows 11, e o pacman do MSYS2. So instala o que falta.
    O Windows pode pedir permissao para os instaladores.
#>
param(
    [Parameter(Mandatory)][string]$LogPath,
    [string]$Msys2, # Vazio: ainda nao esta instalado
    [switch]$Packages, # Faltam o gcc, o make ou o python do MSYS2
    [switch]$Blender
)

$ErrorActionPreference = 'Stop'
[IO.Directory]::CreateDirectory((Split-Path $LogPath)) | Out-Null
$stream = New-Object IO.FileStream $LogPath, 'Create', 'Write', 'ReadWrite'
$log = New-Object IO.StreamWriter $stream, (New-Object Text.UTF8Encoding $false)
$log.AutoFlush = $true
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false

function Invoke-Tool([string]$Name, [string]$Exe, [string[]]$Arguments, [int[]]$Accepted = @(0)) {
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments 2>&1 | ForEach-Object {
        # A barra de progresso do winget nao cabe em um log
        $line = ("$_" -split "`r")[-1].TrimEnd()
        if ($line -match '\w{3}') { $log.WriteLine($line) }
    }
    if ($LASTEXITCODE -notin $Accepted) { throw "$Name falhou (codigo $LASTEXITCODE)." }
}

function Install-Package([string]$Id) {
    # -1978335189: ja instalado e sem atualizacao
    Invoke-Tool "A instalacao de $Id" 'winget' @('install', '--id', $Id, '-e', '--source', 'winget', '--silent',
        '--disable-interactivity', '--accept-package-agreements', '--accept-source-agreements') @(0, -1978335189)
}

$code = 1
try {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'O winget nao existe neste Windows. Instale o "Instalador de Aplicativo" pela Microsoft Store.'
    }
    $fresh = -not $Msys2
    if ($fresh) {
        $log.WriteLine('@@ 5 msys2')
        Install-Package 'MSYS2.MSYS2'
        $Msys2 = Join-Path $env:SystemDrive 'msys64'
        if (-not (Test-Path "$Msys2\usr\bin\bash.exe")) { throw "O MSYS2 nao apareceu em $Msys2." }
    }
    if ($fresh -or $Packages) {
        $log.WriteLine('@@ 35 pacotes')
        $env:MSYSTEM = 'MINGW64'
        $bash = Join-Path $Msys2 'usr\bin\bash.exe'
        if ($fresh) {
            # A primeira atualizacao pode trocar o proprio MSYS2, e a segunda faz o resto
            foreach ($i in 1, 2) { try { Invoke-Tool 'A atualizacao do MSYS2' $bash @('-lc', 'pacman -Syu --noconfirm') } catch { $log.WriteLine("$_") } }
        }
        Invoke-Tool 'A instalacao do MinGW64' $bash @('-lc', 'pacman -Sy --needed --noconfirm base-devel python mingw-w64-x86_64-gcc')
    }
    if ($Blender) {
        $log.WriteLine('@@ 65 blender')
        Install-Package 'BlenderFoundation.Blender.LTS.4.5'
    }
    $log.WriteLine('@@ 100 instalado')
    $code = 0
} catch {
    $log.WriteLine("@@erro $($_.Exception.Message)")
} finally {
    $log.Dispose()
}
exit $code
