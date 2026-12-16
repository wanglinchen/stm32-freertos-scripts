# 编译 boot（STM32F429IGT6 bootloader），并把产物归档到 out\<时间戳>\boot
#
#   .\scripts\build\build_boot.ps1                     # 编译 + 归档到新的时间戳目录
#   .\scripts\build\build_boot.ps1 -Out out\test       # 归档到指定目录
#   .\scripts\build\build_boot.ps1 -NoArchive          # 只编译，不归档
#
# 源文件按目录结构自动收集：boot\apl、boot\bsl、boot\fml 下的 *.c + boot\project 下的启动文件。
param(
    [string]$Out,
    [switch]$NoArchive
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\common.ps1"

$Root    = Get-RootDir
$BootDir = Join-Path $Root 'boot'
$BuildDir = Join-Path $BootDir 'build'
$Bin     = Get-ToolchainBin

$Gcc     = Join-Path $Bin 'arm-none-eabi-gcc.exe'
$Objcopy = Join-Path $Bin 'arm-none-eabi-objcopy.exe'
$Size    = Join-Path $Bin 'arm-none-eabi-size.exe'

if (-not (Test-Path $BootDir)) { throw "找不到 boot 目录: $BootDir" }

# ---- 自动收集源文件与研究包含路径 ----
$LayerDirs = @('apl', 'bsl', 'fml', 'project') | ForEach-Object { Join-Path $BootDir $_ } |
    Where-Object { Test-Path $_ }

$Sources = Get-ChildItem -Path $LayerDirs -Recurse -File -Include '*.c', '*.s' |
    Where-Object { $_.FullName -notmatch '\\build\\' } |
    Sort-Object FullName |
    ForEach-Object { $_.FullName }
if (-not $Sources) { throw '在 boot\apl、bsl、fml、project 下没有找到任何 .c / .s 源文件' }

$Includes = $LayerDirs | Where-Object {
    Get-ChildItem $_ -Recurse -File -Filter '*.h' -ErrorAction SilentlyContinue
} | ForEach-Object { "-I$_" }

$LdScript = Get-ChildItem -Path (Join-Path $BootDir 'project') -Filter '*.ld' -File |
    Select-Object -First 1
if (-not $LdScript) { throw '找不到链接脚本 boot\project\*.ld' }

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

# 内置 gcc 在默认 %TEMP%（C:\Users\<user>\AppData\Local\Temp）下会报
# "Cannot create temporary file ... Permission denied"，统一改用仓库内私有临时目录。
$TmpDir = Join-Path $BuildDir 'tmp'
New-Item -ItemType Directory -Force -Path $TmpDir | Out-Null
$env:TMP = $TmpDir
$env:TEMP = $TmpDir

Write-Host "[build] boot  <- $($Sources.Count) 个源文件, 链接脚本 $($LdScript.Name)" -ForegroundColor Cyan

$Cflags = @(
    '-mcpu=cortex-m4', '-mthumb', '-mfloat-abi=soft'
    '-std=c11', '-O2', '-g3', '-Wall', '-Wextra'
    '-ffunction-sections', '-fdata-sections'
) + $Includes

$LdFlags = @(
    '-mcpu=cortex-m4', '-mthumb', '-mfloat-abi=soft'
    "-T$($LdScript.FullName)", '-nostartfiles', '-Wl,--gc-sections'
    "-Wl,-Map=$(Join-Path $BuildDir 'boot.map')"
    '-specs=nano.specs', '-specs=nosys.specs'
)

$Elf = Join-Path $BuildDir 'boot.elf'
Invoke-Checked -Exe $Gcc -Arguments ($Cflags + $Sources + $LdFlags + @('-o', $Elf)) -What '编译链接'

Invoke-Checked -Exe $Objcopy -Arguments @('-O', 'binary', $Elf, (Join-Path $BuildDir 'boot.bin')) -What 'objcopy(bin)'
Invoke-Checked -Exe $Objcopy -Arguments @('-O', 'ihex',   $Elf, (Join-Path $BuildDir 'boot.hex')) -What 'objcopy(hex)'

& $Size $Elf
if ($LASTEXITCODE -ne 0) { throw 'size 统计失败' }

$binLen = (Get-Item (Join-Path $BuildDir 'boot.bin')).Length
if ($binLen -gt 64KB) {
    throw ("boot.bin = {0} 字节，超出 boot 区 64 KB" -f $binLen)
}
Write-Host ("[build] boot.bin = {0} 字节（boot 区 64 KB 的 {1:P1}）" -f $binLen, ($binLen / 64KB)) -ForegroundColor Green

# ---- 归档到 out\<时间戳>\boot ----
if (-not $NoArchive) {
    if ($Out) {
        $Target = $Out
        if (-not [System.IO.Path]::IsPathRooted($Target)) { $Target = Join-Path $Root $Target }
        $Target = Join-Path $Target 'boot'
        New-Item -ItemType Directory -Force -Path $Target | Out-Null
    } else {
        $Stamp  = New-StampDir
        $Target = Join-Path $Stamp 'boot'
        New-Item -ItemType Directory -Force -Path $Target | Out-Null
    }

    $Artifacts = 'boot.elf', 'boot.bin', 'boot.hex', 'boot.map'
    foreach ($a in $Artifacts) {
        Copy-Item -Force -Path (Join-Path $BuildDir $a) -Destination $Target
    }
    Write-Host "[build] 归档 -> $Target" -ForegroundColor Green
    Get-ChildItem $Target | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Host
}
