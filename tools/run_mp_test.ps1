<#
.SYNOPSIS
    Testa a partida em grupo neste PC: 1 host e de 1 a 3 clientes em 127.0.0.1.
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
    Com -Mode death confere quem morre no esconde-esconde; com prop, os disfarces e os
    ataques do Prop Hunt; com cap, o Cappy que faz os amigos do co-op pularem.
    Com -Mode courses comeca um esconde-esconde em cada uma das 15 fases, no castelo e no jardim;
    com castle joga nos dois ultimos: a porta para o andar de cima e o Prop Hunt no jardim.
    -Rom roda a partida no motor das hackroms, com a ROM indicada (tambem serve a original).
    -Players escolhe quantos jogam, de 2 a 4.
    Nao use o PC durante o teste (cerca de 1 min por modo).
.EXAMPLE
    .\tools\run_mp_test.ps1
.EXAMPLE
    .\tools\run_mp_test.ps1 -Mode hide -Players 2
#>
param(
    [ValidateSet('coop', 'race', 'hide', 'level', 'courses', 'death', 'prop', 'cap', 'castle')]
    [string]$Mode = 'coop',
    [ValidateRange(2, 4)]
    [int]$Players = 4,
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [int]$Port = 27115,
    [int]$TimeoutSeconds = 200,
    [string]$Only = '', # Com courses: os numeros das fases, separados por virgula (16 e 17 = castelo e jardim)
    [ValidateRange(-1, 3)]
    [int]$Hero = -1, # Todos com o mesmo personagem: 0 = Mario, 1 = Luigi, 2 = Peach, 3 = Yoshi
    [string]$Rom = '', # Hackrom: todos a carregam
    [string]$Package = '' # Pasta com SuperBreno64.exe e game_data: testa o jogo exportado
)

$ErrorActionPreference = 'Stop'
$env:SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT = '0xffff/0xffff' # so os controles simulados

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'godot_project'
if ($Package) { $Godot = Join-Path $Package 'SuperBreno64.exe' }
if (-not (Test-Path $Godot)) {
    throw "Godot nao encontrado em '$Godot'. Use -Godot para indicar o executavel."
}
$shot = (Join-Path $PSScriptRoot $(if ($Mode -eq 'coop') { 'last_frame_mp.png' } else { "last_frame_$Mode.png" })).Replace('\', '/')

$scenario = if ($Mode -eq 'coop') { '--scenario=mp' } else { "--scenario=versus --mode=$Mode" }
$with = if ($Rom) { ' "--rom={0}"' -f $Rom } else { '' }
if ($Only) { $with += " --only=$Only" }
if ($Hero -ge 0) { $with += " --hero=$Hero" }
$processes = foreach ($slot in 0..($Players - 1)) {
    $log = Join-Path ([IO.Path]::GetTempPath()) "sm64_mp_${Mode}_${Port}_$slot.log"
    if (Test-Path $log) { Remove-Item $log }
    $where = if ($Package) { "" } else { "--path `"$project`" " }
    $arguments = "$where--log-file `"$log`" -- --test $scenario --slot=$slot --players=$Players --port=$Port `"--shot=$shot`"$with"
    [pscustomobject]@{ Slot = $slot; Log = $log; Process = Start-Process $Godot $arguments -PassThru }
}

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$late = @()
foreach ($process in $processes) {
    $left = [Math]::Max(0, [int]($deadline - (Get-Date)).TotalMilliseconds)
    if (-not $process.Process.WaitForExit($left)) {
        $process.Process.Kill()
        $late += $process.Slot
    }
}

# Os saves desta partida de teste, um por jogador e por corrida
$saves = Join-Path $env:APPDATA "Godot\app_userdata\SM64 Odyssey Remake\sm64_save_test_mp$Port*"
Remove-Item $saves -Recurse -Force -ErrorAction SilentlyContinue

# Um cliente do co-op se mata no fim, de proposito: vale o que ele escreveu, nao o codigo de saida
$failed = @()
foreach ($process in $processes) {
    $role = if ($process.Slot -eq 0) { 'Host' } else { "Cliente $($process.Slot)" }
    Write-Host "`n==== $role"
    $lines = @(Get-Content $process.Log -Encoding UTF8 -ErrorAction SilentlyContinue)
    $lines | Where-Object { $_ -notmatch 'Unreferenced static|string_name.cpp|^fs:|^Godot Engine|^Vulkan|^\s*$' }
    if ($process.Slot -in $late -or -not ($lines -match '^RESULTADO: PASSOU')) { $failed += $role }
}
if ($late) { Write-Host "`nPassaram de $TimeoutSeconds s: $($late -join ', ')" }
if ($failed) { throw "Teste multiplayer falhou: $($failed -join ', ')." }
Write-Host "`nTeste multiplayer: PASSOU nos $Players jogadores."
