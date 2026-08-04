# bernini-deploy —— Bernini-R 本地部署调研

> 独立调研目录：**Bernini-R（字节跳动 Wan 2.2 系视频/图像扩散模型）在本机
> （AMD Ryzen AI Max+ 395 / Radeon 8060S / ROCm / KreaComfyui）的部署方案**，
> 以及"显存只有 4GB"误报的根因与正确检测方法。

## 三个结论（TL;DR）

1. **bernini = ByteDance/Bernini-R**，Wan 2.2 骨干的双专家（high/low noise）DiT 视频扩散模型，
   Apache-2.0，ComfyUI 0.27.0 **原生支持且内置官方蓝图**，无需任何自定义节点。
2. **4GB 显存是 Windows WMI `AdapterRAM` 的 32 位溢出 bug**；真实可用显存 64 GiB 专用 UMA
   （ROCm torch 实测可寻址 99.7 GiB），与"64 显存 + 64 内存"的分法吻合。
3. **部署 = 放进现有 KreaComfyui 的 ComfyUI**：复用 `comfy-kitchen-hip`（torch 2.9.1+rocm7.2.1）
   环境与 ROCm 量化加载路径（**int8_convrot + XB_UNetLoaderINTROCm，Krea 同款**），只需下载约 **34.4 GiB**
   权重（int8 档），峰值显存 ~38-42 GiB，轻松入 64 GiB。

## 目录

| 路径 | 内容 |
|---|---|
| `01_identify/bernini_overview.md` | 模型识别：架构、任务类型、License、ComfyUI 生态 |
| `02_hardware/gpu_memory_truth.md` | 4GB 谜团根因 + 实测真值 + 正确检测方法 |
| `03_deploy/deployment_plan.md` | 部署方案：文件清单、显存预算、步骤、量化选择、排障 |
| `03_deploy/blueprints/` | 官方内置蓝图副本（Image/Video Edit (Bernini-R).json，fp8 原生） |
| `03_deploy/blueprints-int8/` | **int8 版蓝图**（加载器已换成 XB_UNetLoaderINTROCm，推荐使用） |
| `04_community/community_resources.md` | 社区资源调研：量化版本/加速技术/LoRA/Civitai |
| `scripts/detect_gpu.ps1` | 正确显存检测（WMI 假值 vs torch 真值对比） |
| `scripts/prepare_bernini.ps1` | 一键下载 Bernini-R 权重（hf-mirror，断点续传） |

## 快速上手

```powershell
# 1. 检测显存（验证 4GB 误报问题）
powershell -ExecutionPolicy Bypass -File scripts/detect_gpu.ps1

# 2. 下载权重（默认 int8 档，约 34 GiB；-Fp8 换 fp8；-Smoke 附带 1.3B 冒烟版）
powershell -ExecutionPolicy Bypass -File scripts/prepare_bernini.ps1

# 3. 把 int8 蓝图副本放入 ComfyUI（一次性）
Copy-Item 03_deploy/blueprints-int8/*.json "KreaComfyui/ComfyUI/blueprints/"

# 4. 启动 ComfyUI（原有启动器）并拖入 int8 蓝图
KreaComfyui/start.bat
#    → http://127.0.0.1:8188 → 拖入 "Video Edit (Bernini-R) int8.json"
```

## 备注

- 本目录仅为调研产物，不含模型权重；不影响 KreaComfyui 现有运行。
- 调研日期 2026-08；所有文件大小/来源均已通过 hf-mirror 实测验证。

## 预设与依赖（2026-08 追加）

- 已安装：完整版 XB_ToolBox（wjluoxiao）+ VideoHelperSuite；轻量依赖 av/opencv/psutil/gguf 等；
  XB 的 cosyvoice3 重依赖已加保护跳过（不影响 Bernini 节点）；原精简版 XB_ToolBox_INT8 备份为 .bak。
- `start.bat` 已加 `set PYTHONUTF8=1`（修复 emoji 导致的 GBK 启动崩溃）。
- 机智罗 4 个预设（`KreaComfyui/工作流预设/`）已转 int8 版（`*-int8.json`，加载器换为
  XB_UNetLoaderINTROCm + int8 权重 + 路径修正），原文件未动。
- 全链路实测通过：XB 加载器→LoRA→BlockSwap→SageAttention→XB_BerniniConditioning→
  双专家采样→时序VAE解码→VHS 出 mp4（见 `03_deploy/preset1006_6step_int8_fullstack.mp4`）。
