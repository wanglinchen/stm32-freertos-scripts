# 用内置 OpenOCD + CMSIS-DAP 烧录 boot / 升级包
#
#   .\scripts\flash\flash_boot.ps1                 # 全片擦除 + 烧 boot + 复位运行
#   .\scripts\flash\flash_boot.ps1 -Mode boot      # 只烧 boot
#   .\scripts\flash\flash_boot.ps1 -Mode update    # 只把升级包写进 staging 区
#   .\scripts\flash\flash_boot.ps1 -DryRun         # 只打印 OpenOCD 命令
#
# 默认取最新一次归档（out\<时间戳>\boot\boot.elf）；不存在时退回 boot\build\boot.elf。
# 分区约定见 boot\docs\bootloader.md：boot 0x08000000，staging 0x080E0000。
param(
    [ValidateSet('all', 'boot', 'update')][string]$Mode = 'all',
    [string]$Elf,
    [string]$UpdateBin,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\common.ps1"

$Root = Get-RootDir
$Ocd  = Get-OpenOcdPaths

# ---- 找到要烧的 ELF：优先最新归档 ----
if (-not $Elf) {
    $archived = Get-ChildItem -Path (Join-Path $Root 'out') -Recurse -File -Filter 'boot.elf' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $Elf = if ($archived) { $archived.FullName } else { Join-Path $Root 'boot\build\boot.elf' }
}

if (-not $UpdateBin) { $UpdateBin = Join-Path $Root 'boot\build\update.bin' }

if ($Mode -in @('all', 'boot') -and -not (Test-Path $Elf)) {
    throw "找不到 $Elf，先运行 .\scripts\build\build_boot.ps1"
}
if ($Mode -in @('all', 'update') -and -not (Test-Path $UpdateBin)) {
    throw "找不到 $UpdateBin（升级包），先用 boot\scripts\pack.ps1 生成"
}

$steps = @()
switch ($Mode) {
    'boot'   { $steps += "program {$Elf} 0x08000000 verify"; $steps += 'reset run' }
    'update' { $steps += "program {$UpdateBin} 0x080E0000 verify"; $steps += 'reset run' }
    'all' {
        $steps += 'reset halt'
        $steps += 'stm32f4x mass_erase 0'
        $steps += "program {$Elf} 0x08000000 verify"
        if (Test-Path $UpdateBin) { $steps += "program {$UpdateBin} 0x080E0000 verify" }
        $steps += 'reset run'
    }
}

$ocdArgs = @('-s', $Ocd.Scripts, '-f', 'interface/cmsis-dap.cfg', '-f', 'target/stm32f4x.cfg', '-c', 'init') +
           ($steps | ForEach-Object { @('-c', $_) }) +
           @('-c', 'shutdown')

Write-Host "[flash] mode=$Mode  elf=$Elf" -ForegroundColor Cyan
if ($DryRun) {
    Write-Host ("& `"$($Ocd.Exe)`" " + ($ocdArgs -join ' '))
    return
}

& $Ocd.Exe @ocdArgs
if ($LASTEXITCODE -ne 0) {
    throw "烧录失败（exit $LASTEXITCODE）。常见原因：板子未上电、SWDIO/SWCLK/GND 未接、芯片被复位拉住。"
}
Write-Host '[flash] ok' -ForegroundColor Green
