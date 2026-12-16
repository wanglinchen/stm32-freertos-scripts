# 公共工具发现逻辑，被 scripts\build、scripts\flash 下的脚本 dot-source 引用。
#   . "$PSScriptRoot\..\common.ps1"
#
# 约定：所有编译/烧录工具都来自仓库内的 tools/ 目录，不依赖 PATH 或系统安装。

$Script:RootDir = Split-Path -Parent $PSScriptRoot

function Get-RootDir {
    return $Script:RootDir
}

# 内置 arm-none-eabi 工具链（默认宿主平台 win_x86_64，另有 linux_x86_64）
function Get-ToolchainBin {
    param([string]$Platform = 'win_x86_64')

    $bin = Join-Path $Script:RootDir "tools\build\$Platform\bin"
    $gcc = Join-Path $bin 'arm-none-eabi-gcc.exe'
    if (-not (Test-Path $gcc)) {
        throw "找不到内置工具链: $gcc（检查 tools\build\$Platform 是否完整）"
    }
    return $bin
}

# 内置 OpenOCD
function Get-OpenOcdPaths {
    param([string]$Platform = 'win_x86_64')

    $base = Join-Path $Script:RootDir "tools\flash\$Platform\openocd"
    $exe = Join-Path $base 'bin\openocd.exe'
    $cfg = Join-Path $base 'scripts'
    if (-not (Test-Path $exe)) { throw "找不到 OpenOCD: $exe" }
    if (-not (Test-Path $cfg)) { throw "找不到 OpenOCD 脚本目录: $cfg" }

    return [pscustomobject]@{ Exe = $exe; Scripts = $cfg }
}

# out\<yyyy_MM_dd-HH_mm_ss> 形式的时间戳目录，例如 out\2026_12_16-09_33_30
function New-StampDir {
    param([string]$Base = (Join-Path $Script:RootDir 'out'))

    $stamp = Get-Date -Format 'yyyy_MM_dd-HH_mm_ss'
    $dir = Join-Path $Base $stamp
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    return $dir
}

# 打印一条命令并执行，失败即中止
function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments, [string]$What)

    Write-Host "  > $(Split-Path -Leaf $Exe) $($Arguments -join ' ')" -ForegroundColor DarkGray
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$What 失败（exit $LASTEXITCODE）"
    }
}
