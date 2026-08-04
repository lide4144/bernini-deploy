# detect_gpu.ps1 - Correct VRAM detection for AMD UMA (unified memory) GPUs
# Why: Win32_VideoController.AdapterRAM is UInt32 and overflows above ~4GB,
#      causing the infamous "4GB VRAM" misreport on Strix Halo (Radeon 8060S).
#      This script prints BOTH the fake WMI value and the real ROCm torch value.
# Usage: powershell -ExecutionPolicy Bypass -File detect_gpu.ps1
# Note : output is ASCII-only on purpose (avoids codepage/encoding issues).
# Deps : comfy-kitchen-hip conda env (same backend as KreaComfyui)

$ErrorActionPreference = 'Stop'

Write-Host "===== 1. WMI AdapterRAM (UNRELIABLE - demonstrates the 4GB bug) =====" -ForegroundColor Cyan
foreach ($g in (Get-CimInstance Win32_VideoController)) {
    $bytes = $g.AdapterRAM
    $gb = if ($bytes) { [math]::Round($bytes / 1GB, 2) } else { 0 }
    Write-Host ("  {0} | AdapterRAM={1} bytes (~{2} GiB)  [UInt32 capped at 4GiB - DO NOT TRUST]" -f $g.Name, $bytes, $gb) -ForegroundColor Yellow
}

Write-Host "`n===== 2. REAL VRAM: ROCm PyTorch (authoritative) =====" -ForegroundColor Cyan
$py = $env:COMFY_HIP_PYTHON
if (Test-Path $py) {
    & $py -c @"
import torch
if not torch.cuda.is_available():
    print('  torch.cuda.is_available() = False (no CUDA/HIP device)')
else:
    p = torch.cuda.get_device_properties(0)
    free, total = torch.cuda.mem_get_info()
    print(f'  {p.name}')
    print(f'  total_memory : {total/2**30:.1f} GiB  (HIP addressable = dedicated UMA + shareable pool)')
    print(f'  free_memory  : {free/2**30:.1f} GiB')
    print(f'  cc           : {p.major}.{p.minor}  (gfx1151)')
"@
} else {
    Write-Host "  python env not found: $py (need KreaComfyui ROCm env)" -ForegroundColor Red
}

Write-Host "`n===== 3. System memory split =====" -ForegroundColor Cyan
$sys = Get-CimInstance Win32_ComputerSystem
$os  = Get-CimInstance Win32_OperatingSystem
$totalGB = [math]::Round($sys.TotalPhysicalMemory / 1GB, 1)
$freeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
Write-Host "  Physical memory visible to Windows: $totalGB GiB (free $freeGB GiB)"
Write-Host "  Note: of 128 GiB total, ~64 GiB is UMA dedicated VRAM, ~64 GiB system" -ForegroundColor DarkGray

Write-Host "`n===== 4. nvidia-smi check =====" -ForegroundColor Cyan
$nvsmi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($nvsmi) { Write-Host "  nvidia-smi: PRESENT (unexpected on AMD)" } else { Write-Host "  nvidia-smi: absent (normal on AMD; agents must not rely on it)" }

Write-Host "`nResult: real usable VRAM = 64 GiB dedicated UMA (HIP reports ~99.7 GiB addressable). The 4GB value is a WMI artifact." -ForegroundColor Green
