<#
.SYNOPSIS
    Testa a partida em grupo neste PC: 1 host e 3 clientes em 127.0.0.1.
.DESCRIPTION
    Cada jogador e um processo do Godot com o proprio core e o proprio save. Confere
    a trava de cores (inclusive tres pedidos ao mesmo tempo), os 4 trajes, animacoes
    e apelidos, a estrela somada para todos, o teleporte ate o host, sair, voltar e
    travar, e mede o FPS do host com os 4 na tela.
    O host ocupa a tela inteira; os clientes ficam em janelas pequenas a 40 FPS, e
    ainda assim dividem a GPU com ele: o FPS real de uma partida e maior.
    Fotos: tools\last_frame_mp.png (os 4 no jardim) e last_frame_mp_*.png.
    Com -Mode race, hide ou level testa um dos modos de disputa: golpes e placar da
    corrida, sorteio, captura e plateia do esconde-esconde, as etapas da corrida na fase.
    Nao use o PC durante o teste (cerca de 1 min por modo).
.EXAMPLE
    .\tools\run_mp_test.ps1
.EXAMPLE
    .\tools\run_mp_test.ps1 -Mode hide
#>
param(
    [ValidateSet('coop', 'race', 'hide', 'level')]
    [string]$Mode = 'coop',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [int]$Port = 27115,
    [int]$TimeoutSeconds = 200,
    [string]$Package = '' # Pasta com SuperBreno64.exe e game_data: testa o jogo exportado
)

$ErrorActionPreference = 'Stop'

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'godot_project'
if ($Package) { $Godot = Join-Path $Package 'SuperBreno64.exe' }
if (-not (Test-Path $Godot)) {
    throw "Godot nao encontrado em '$Godot'. Use -Godot para indicar o executavel."
}
$shot = (Join-Path $PSScriptRoot $(if ($Mode -eq 'coop') { 'last_frame_mp.png' } else { "last_frame_$Mode.png" })).Replace('\', '/')

$scenario = if ($Mode -eq 'coop') { '--scenario=mp' } else { "--scenario=versus --mode=$Mode" }
$players = foreach ($slot in 0..3) {
    $log = Join-Path ([IO.Path]::GetTempPath()) "sm64_mp_${Mode}_$slot.log"
    if (Test-Path $log) { Remove-Item $log }
    $where = if ($Package) { "" } else { "--path `"$project`" " }
    $arguments = "$where--log-file `"$log`" -- --test $scenario --slot=$slot --port=$Port `"--shot=$shot`""
    [pscustomobject]@{ Slot = $slot; Log = $log; Process = Start-Process $Godot $arguments -PassThru }
}

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$late = @()
foreach ($player in $players) {
    $left = [Math]::Max(0, [int]($deadline - (Get-Date)).TotalMilliseconds)
    if (-not $player.Process.WaitForExit($left)) {
        $player.Process.Kill()
        $late += $player.Slot
    }
}

# Os saves desta partida de teste, um por jogador e por corrida
$saves = Join-Path $env:APPDATA "Godot\app_userdata\SM64 Odyssey Remake\sm64_save_test_mp$Port*"
Remove-Item $saves -Recurse -Force -ErrorAction SilentlyContinue

# O cliente 2 se mata no fim, de proposito: vale o que ele escreveu, nao o codigo de saida
$failed = @()
foreach ($player in $players) {
    $role = if ($player.Slot -eq 0) { 'Host' } else { "Cliente $($player.Slot)" }
    Write-Host "`n==== $role"
    $lines = @(Get-Content $player.Log -Encoding UTF8 -ErrorAction SilentlyContinue)
    $lines | Where-Object { $_ -notmatch 'Unreferenced static|string_name.cpp|^fs:|^Godot Engine|^Vulkan|^\s*$' }
    if ($player.Slot -in $late -or -not ($lines -match '^RESULTADO: PASSOU')) { $failed += $role }
}
if ($late) { Write-Host "`nPassaram de $TimeoutSeconds s: $($late -join ', ')" }
if ($failed) { throw "Teste multiplayer falhou: $($failed -join ', ')." }
Write-Host "`nTeste multiplayer: PASSOU nos 4 jogadores."
