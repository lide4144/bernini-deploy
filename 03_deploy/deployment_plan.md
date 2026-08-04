# Bernini-R 部署方案（复用 KreaComfyui 成功路径 · int8 主方案）

> 策略一句话：**bernini 就是放进现有的 KreaComfyui 的 ComfyUI 实例** ——
> 复用同一套 conda 环境（`comfy-kitchen-hip`，torch 2.9.1+rocm7.2.1）、同一个 ComfyUI 0.27.0 主程序、
> 同一条 ROCm 后端与量化加载路径（**int8_convrot + XB_UNetLoaderINTROCm**，Krea 同款），
> 只新增权重文件与使用官方蓝图的 int8 变体。

## 0. 为什么可以"照搬 Krea 的经验"

| Krea2（已跑通） | Bernini-R（本次） | 相同点 |
|---|---|---|
| Wan 系 DiT 扩散模型 | Wan 2.2 系 DiT | 同为 Wan 架构，ComfyUI 原生支持 |
| **int8_convrot 量化 + XB_UNetLoaderINTROCm** | **int8_convrot（官方提供）** | **同款量化、同款加载节点，本机已验证** |
| qwen3vl_4b 文本编码器 | umt5_xxl 文本编码器 | 同为 CLIPLoader(type=wan) 加载 |
| hf-mirror / cnb.cool 下载 | hf-mirror 直接可下 | 同一镜像通道 |

## 1. 文件清单（全部经 hf-mirror 验证可下载）

| # | 文件 | 大小 | 落位目录 | 来源 repo |
|---|---|---|---|---|
| 1 | `wan2.2_bernini_r_high_noise_int8_convrot.safetensors` | 13.54 GiB | `models/diffusion_models/` | Comfy-Org/Bernini-R |
| 2 | `wan2.2_bernini_r_low_noise_int8_convrot.safetensors` | 13.54 GiB | `models/diffusion_models/` | Comfy-Org/Bernini-R |
| 3 | `umt5_xxl_fp8_e4m3fn_scaled.safetensors` | 6.27 GiB | `models/text_encoders/` | Comfy-Org/Wan_2.2_ComfyUI_Repackaged（`split_files/text_encoders/`） |
| 4 | `wan_2.1_vae.safetensors` → 改名为 `Wan2_1_VAE_bf16.safetensors` | ~0.24 GiB | `models/vae/` | Comfy-Org/Wan_2.2_ComfyUI_Repackaged（`split_files/vae/`） |
| 5 | `lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors` | 0.59 GiB | `models/loras/` | Cyph3r/lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16 |

**合计 ≈ 34.1 GiB**。基准路径为 **KreaComfyui**：`KreaComfyui/ComfyUI/models/…`
（脚本 `scripts/prepare_bernini.ps1` 默认下载 int8 档并自动落位，VAE 会自动改名）。

**可选替代（按需选一种，不必全下）**：

| 用途 | 文件 | 大小 |
|---|---|---|
| fp8 备选（蓝图原生默认，`-Fp8` 下载） | `wan2.2_bernini_r_high/low_noise_fp8_scaled.safetensors` | 14.51 GiB ×2 |
| 完整精度（显存充裕时质量上限） | `…_fp16.safetensors` | 26.62 GiB ×2 |
| 低显存/快速冒烟测试（`-Smoke`） | `wan2.1_bernini_1.3B_fp16.safetensors` | 2.64 GiB |
| GGUF 量化（Q4/Q5/Q8，省磁盘） | vantagewithai / neuregex / comfyit 仓库 | 9-14.4 GiB/个（需装 ComfyUI-GGUF 节点） |

## 2. 显存预算（基于实测 64 GiB 专用 / HIP 99.7 GiB 可寻址）

| 组件 | 内存占用 |
|---|---|
| high + low int8 权重（13.54×2） | ~27 GiB |
| umt5_xxl fp8 编码器 | ~6.3 GiB |
| Wan2.1 VAE + LightX2V LoRA | <1.5 GiB |
| 采样激活（480p/720p 视频 latent，双阶段） | 约 4-8 GiB |
| **峰值合计** | **≈ 38-42 GiB** ✅ 远小于 64 GiB 专用 |

## 3. 部署步骤（核心就三步）

```powershell
# ① 下载权重（默认 int8，约 34 GiB，走 hf-mirror，支持断点续传）
powershell -ExecutionPolicy Bypass -File scripts/prepare_bernini.ps1

# ② 把 int8 蓝图副本放进 ComfyUI 蓝图目录（一次性）
Copy-Item "scripts/../03_deploy/blueprints-int8/*.json" "KreaComfyui/ComfyUI/blueprints/"

# ③ 启动 ComfyUI（原有启动器，不变），浏览器打开 http://127.0.0.1:8188
KreaComfyui/start.bat
#    → Workflow → Blueprints 或直接拖入 "Video Edit (Bernini-R) int8.json"
#    → 两个加载器已预配为 XB_UNetLoaderINTROCm（int8_convrot 文件, model_type=wan, enable_convrot=ON）
#    → 填入提示词即可运行
```

无需安装任何新自定义节点（`XB_UNetLoaderINTROCm` 本机已有；ComfyUI 0.27.0 原生支持 Bernini）；
蓝图自带的 `CustomCombo` 切换 5 种任务类型，`enable_turbo_mode` 开 6 步 LightX2V 快速出图。

## 4. 量化选择建议（int8 首选）

1. **首选 int8_convrot + XB_UNetLoaderINTROCm**：与本机 Krea 完全同款的 ROCm 量化路径，
   节点已装、已验证；`model_type` 选 **wan**、`enable_convrot` 开（int8 蓝图已预配）。
2. **备选 fp8_scaled**（官方蓝图默认，原生 UNETLoader）：若 int8 出现精度问题可换，
   跑 `prepare_bernini.ps1 -Fp8` 下载即可。
3. **1.3B 版**（`-Smoke`）：先跑通管线、验证后端兼容性的最小冒烟测试。

## 5. 性能预期（诚实标注：待实测）

- 参照系：本机 Krea2（同为 Wan 系 14B 级 DiT，int8）在 ROCm 7.2 下可正常出图；
  Bernini-R 双专家两阶段采样约等于两次 14B 前向，单段 480p 短视频预计分钟级，
  **建议首次以 1.3B 冒烟 → 480p 短视频（如 length=17~33 帧）→ 再上 720p**。
- 提速手段：LightX2V turbo（6 步，蓝图开关）、TeaCache（需装 ComfyUI-WanVideoWrapper，~3x，可选）。

## 6. 排障速查

| 症状 | 处理 |
|---|---|
| XB_UNetLoaderINTROCm 报错/加载失败 | 确认 model_type=**wan**、enable_convrot=**ON**、文件名匹配 `*_int8_convrot.safetensors` |
| 加载正常但出图质量差 | 先确认两个加载器输出链路完整（high→Lora(1.5)→Sampler1，low→Lora(3.0)→Sampler2）；`SplitSigmas [3]` 勿动 |
| fp8 文件被 XB 加载器读取 | 不会发生；fp8 走原生 UNETLoader（官方蓝图原版） |
| OOM | 降到 480p / 缩短 length / 换 1.3B / 关 turbo 额外 LoRA |
| 出图模糊 | low-noise 专家跑太少：确认 SplitSigmas 与两个 SamplerCustom 链路完整 |
| 中文提示词乱码 | 蓝图内置负向提示为中文，正常；正向提示建议英文或用本地 LLM 转译 |

## 7. 回退与清理

- 不动任何现有 Krea 文件/节点，bernini 只是新增 5 个权重文件 + 2 个蓝图副本；
- 删掉 `models/diffusion_models/wan2.2_bernini_r_*` 及 `blueprints/*Bernini-R* int8.json` 即完全回退；
- `bernini-deploy/` 目录仅含文档/脚本，不影响 ComfyUI 运行。

## 8. 脚本编码说明

- `scripts/*.ps1` 刻意用 **纯 ASCII 输出**（英文），规避 Windows PowerShell 5.1 对无 BOM UTF-8
  的 ANSI 误读导致的乱码/解析错乱（实测中文输出在 GBK 控制台下必然乱码）。
- 若希望中文输出，两条路：① 控制台先 `chcp 65001` 并把 .ps1 存为 UTF-8 BOM；
  ② 在 WSL（本机已装 Ubuntu WSL2，当前 Stopped）里跑等价命令，WSL 默认 UTF-8 无此问题
  —— 但本机 ComfyUI/ROCm 环境是 Windows 原生的，WSL 只适合做查询/脚本，不适合跑 ComfyUI。
