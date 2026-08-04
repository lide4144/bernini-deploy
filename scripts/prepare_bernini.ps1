# prepare_bernini.ps1 - Download Bernini-R weights into KreaComfyui's ComfyUI (hf-mirror, resumable)
# Usage:
#   powershell -ExecutionPolicy Bypass -File prepare_bernini.ps1            # DEFAULT: int8_convrot (Krea-style path)
#   powershell -ExecutionPolicy Bypass -File prepare_bernini.ps1 -Fp8       # alt: fp8_scaled (official blueprint default)
#   powershell -ExecutionPolicy Bypass -File prepare_bernini.ps1 -Smoke     # also fetch 1.3B light model for pipeline smoke test
# Targets: C:/Users/lianj/Software/KreaComfyui/ComfyUI/models/<subdir>
# Note: ASCII-only output on purpose (avoids codepage issues on Windows PS 5.1).

param(
    [string]$ModelsDir = '',   # e.g. C:/path/to/KreaComfyui/ComfyUI/models
    [switch]$Fp8,    # use fp8_scaled instead of int8_convrot (native UNETLoader / official blueprint)
    [switch]$Smoke   # additionally download the 1.3B light model for a pipeline smoke test
)

$ErrorActionPreference = 'Stop'
$MIRROR = 'https://hf-mirror.com'
$ROOT   = if ($ModelsDir) { $ModelsDir } else { (Join-Path (Split-Path $PSScriptRoot -Parent) 'KreaComfyui/ComfyUI/models') }

$quant = if ($Fp8) { 'fp8_scaled' } else { 'int8_convrot' }

# [filename, target subdir, download url]
$files = @(
    , @("wan2.2_bernini_r_high_noise_$quant.safetensors", 'diffusion_models', "$MIRROR/Comfy-Org/Bernini-R/resolve/main/diffusion_models/wan2.2_bernini_r_high_noise_$quant.safetensors")
    , @("wan2.2_bernini_r_low_noise_$quant.safetensors",  'diffusion_models', "$MIRROR/Comfy-Org/Bernini-R/resolve/main/diffusion_models/wan2.2_bernini_r_low_noise_$quant.safetensors")
    , @('umt5_xxl_fp8_e4m3fn_scaled.safetensors', 'text_encoders', "$MIRROR/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors")
    , @('wan_2.1_vae.safetensors', 'vae', "$MIRROR/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/vae/wan_2.1_vae.safetensors")
    , @('lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors', 'loras', "$MIRROR/Cyph3r/lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16/resolve/main/lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors")
)
if ($Smoke) {
    $files += , @('wan2.1_bernini_1.3B_fp16.safetensors', 'diffusion_models', "$MIRROR/Comfy-Org/Bernini-R/resolve/main/diffusion_models/wan2.1_bernini_1.3B_fp16.safetensors")
}

Write-Host "Quant: $quant   Target: $ROOT" -ForegroundColor Cyan
$total = 0

foreach ($f in $files) {
    $name, $sub, $url = $f
    $dir = Join-Path $ROOT $sub
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $dst = Join-Path $dir $name
    if (Test-Path $dst) {
        $have = (Get-Item $dst).Length
        Write-Host "[skip] $name (already present: $([math]::Round($have/1GB,2)) GiB)" -ForegroundColor DarkGray
        $total += $have
        continue
    }
    Write-Host "[get ] $name"
    Write-Host "       $url"
    # curl.exe -C - resumes partial downloads; -L follows redirects; --retry for flaky networks
    & curl.exe -L -C - --retry 3 --retry-delay 2 -o $dst $url
    if ($LASTEXITCODE -ne 0) { Write-Host "  !! download failed ($LASTEXITCODE): $name" -ForegroundColor Red; exit 1 }
    $total += (Get-Item $dst).Length
}

# VAE downloads as wan_2.1_vae.safetensors; rename to the name the blueprint expects
$vaeDst = Join-Path (Join-Path $ROOT 'vae') 'wan_2.1_vae.safetensors'
$vaeRen = Join-Path (Join-Path $ROOT 'vae') 'Wan2_1_VAE_bf16.safetensors'
if ((Test-Path $vaeDst) -and -not (Test-Path $vaeRen)) { Move-Item $vaeDst $vaeRen }

Write-Host "`nDone. Total: $([math]::Round($total/1GB,1)) GiB -> $ROOT" -ForegroundColor Green
Write-Host "Next: start start.bat -> http://127.0.0.1:8188 -> drop the blueprint (int8 variant) into the canvas -> run" -ForegroundColor Green
