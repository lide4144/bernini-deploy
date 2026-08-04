# Bernini-R 调研：模型识别

> 结论一句话：**Bernini-R 是字节跳动（ByteDance）开源的图像/文本→视频扩散模型**，
> Wan 2.2 架构系（DiT + SA3D RoPE），Apache-2.0，专门为 ComfyUI 原生适配。

## 基本信息

| 项 | 值 |
|---|---|
| 全名 | **Bernini-R**（Bernini Renderer） |
| 组织 | ByteDance（字节跳动） |
| 家族 | Bernini：MLLM 语义规划器（Planner）+ DiT 渲染器（Renderer）双组件框架；**-R = 只发布渲染器部分** |
| 架构 | **Wan 2.2 骨干**（Diffusion Transformer）+ **双专家**（high-noise / low-noise 两个 transformer）+ **SA3D RoPE** |
| 任务 | text-to-video / image-to-video / video-to-video / reference 引导编辑 / 内容插入（ads2v）等 5 类，见下表 |
| 参数量 | 14B（完整）+ 1.3B（轻量版，低显存用） |
| License | **Apache-2.0**（可商用，无门槛） |
| 论文 | arXiv:2605.22344 *"Bernini: Latent Semantic Planning for Video Diffusion"* |
| 项目页 | https://bernini-ai.github.io/ |
| 官方仓库 | https://huggingface.co/ByteDance/Bernini-R |
| 发布时间 | 2026-06-01 开源权重；ComfyUI 原生支持 2026-07（你的 0.27.0 已内置） |

## 核心机制

- **In-context conditioning（上下文条件注入）**：参考图/源视频经 VAE 编码成 "context latents"
  直接拼进采样流，模型"看到"参考内容 —— 不需要训练 LoRA 就能做角色一致、风格迁移、换装等编辑。
- **双专家降噪**：high-noise 专家管构图/结构，low-noise 专家管纹理/细节，在特定 sigma 点切换
  （官方工作流用 `SplitSigmas [3]` + 两个 `SamplerCustom` 串联）。
- **SA3D RoPE**：分段感知 3D 旋转位置编码，保证视频中主体不形变/不闪烁。

## 任务类型（由 BerniniConditioning 节点接线方式自动推断）

| 接线 | 任务 | 说明 |
|---|---|---|
| 只有文本 | T2V | 文生视频 |
| source_video | V2V | 视频改风格/换背景 |
| source_video + ref_images | RV2V | 参考图引导的视频编辑（换装/换脸/换物） |
| ref_images only | R2V | 参考图生视频（主体一致性） |
| source_video + ref_video | ADS2V | 把一段视频内容插入另一段 |

## ComfyUI 生态（关键）

- **原生支持**：ComfyUI 0.27.0（本机版本）已内置 `comfy_extras/nodes_bernini.py`
  （`BerniniConditioning` 节点）+ `comfy/ldm/wan/model.py` 上下文注入逻辑，
  **无需任何自定义节点**。
- **官方内置蓝图**（本机 ComfyUI 自带）：
  - `blueprints/Image Edit (Bernini-R).json`
  - `blueprints/Video Edit (Bernini-R).json`
- **官方打包权重**（Comfy-Org/Bernini-R，已确认可下）：
  - `wan2.2_bernini_r_high_noise_fp8_scaled.safetensors`（14.51 GiB）
  - `wan2.2_bernini_r_low_noise_fp8_scaled.safetensors`（14.51 GiB）
  - fp16（26.62 GiB/个）、int8_convrot（13.54 GiB/个）、mxfp8 也有
  - 1.3B 轻量版：`wan2.1_bernini_1.3B_fp16.safetensors`（2.64 GiB）
- **LightX2V 蒸馏 LoRA**（官方蓝图的 turbo 模式，6 步出图）：
  - `lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16.safetensors`（0.59 GiB，
    Cyph3r 仓库）；社区另有 Bernini 专属 high/low 双 LoRA（rzgar/Bernini-R-LightX2V-4step-loras）

## 官方非 ComfyUI 用法（参考）

原生推理脚本（`infer_single_gpu.py` / `infer_multi_gpu.py`）面向 CUDA/H100 + 多卡 Ulysses 序列并行，
本机（单 APU + ROCm）不适用，走 ComfyUI 路径即可。原生默认 480p/16fps，`--max_image_size 848`。

## 为什么它适合本机

1. **内存**：fp8 双专家权重合计 ~29 GiB + 编码器/VAE/LoRA ≈ **36-40 GiB 峰值**，
   远小于本机 64 GiB 专用显存，headroom 充足（见 02_hardware 真值）。
2. **后端**：与 Krea2 同为 Wan 系 DiT，本机 `comfy-kitchen-hip`（ROCm 7.2）已跑通同架构，
   量化格式（fp8_scaled / int8_convrot）与本机现有 `XB_UNetLoaderINTROCm` 生态兼容。
3. **零成本集成**：ComfyUI 0.27.0 原生节点 + 内置蓝图，装文件即用。
