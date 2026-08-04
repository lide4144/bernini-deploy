# Bernini-R 社区资源调研报告（HF + Civitai + 加速技术）

> 调研日期 2026-08 · 本机视角：AMD Radeon 8060S（64 GiB UMA），ComfyUI 0.27.0 原生核心 +
> XB_ToolBox_INT8 节点（int8_convrot 路径），无 ComfyUI-GGUF / 无 WanVideoWrapper。

## TL;DR 本机推荐组合

| 优先级 | 方案 | 理由 |
|---|---|---|
| ① 主方案 | **int8_convrot（XB_UNetLoaderINTROCm）** + **LightX2V 4/6 步 turbo** | 与本机 Krea 完全同款已验证路径；蓝图已出 int8 变体 |
| ② 质量上限（进阶实验） | **attashe 完整 Bernini fp8**（MLLM 规划器 + glue + 渲染器） | 完整语义规划管线，但 ComfyUI 集成需验证 |
| ③ 音频驱动 | **S2V（int8-convrot 版）** + 自带节点 | 可走本机现有 XB int8 路径 |
| ④ 冒烟测试 | 1.3B 轻量版 | 先验证管线再上 14B |
| ⚠️ 备选/不必需 | fp8_scaled（原生 UNETLoader）；GGUF（需装 ComfyUI-GGUF） | fp8 是官方蓝图默认（`-Fp8` 下载）；GGUF 只为省磁盘/低显存，64 GiB 不缺 |

## 一、量化版本全景（HuggingFace，均已核验可下载）

| 方案 | 文件（每个） | 大小 | 加载方式 | 本机可用性 |
|---|---|---|---|---|
| fp8 e4m3 scaled | `wan2.2_bernini_r_*_fp8_scaled.safetensors` | 14.51 GiB | 原生 `UNETLoader` | ✅ 无需额外节点 |
| fp8 scaled（完整 Bernini 渲染器） | attashe：`wan2.2_bernini_*_fp8_scaled` | 15.5 GiB | 原生 `UNETLoader` | ✅ 结构与官方逐字节兼容（同 1815 keys） |
| int8_convrot | `wan2.2_bernini_r_*_int8_convrot` | 13.54 GiB | `XB_UNetLoaderINTROCm` | ✅ 节点已装（Krea 同路径） |
| GGUF Q4_K_M | `wan2.2_bernini_r_high/low-Q4_K_M.gguf` | ~9.0 GiB | `UnetLoaderGGUF`（需 ComfyUI-GGUF） | ⚠️ 需装节点 |
| GGUF Q5_K_M | 同上 | ~10.8 GiB | 同上 | ⚠️ |
| GGUF Q8_0 | 同上 | ~14.4 GiB | 同上 | ⚠️（≈fp16 质量） |
| mixed int8-int4p | ultimo-intento 双文件 | 未测 | `load_mixed.py` 自定义 | ❌ 非 ComfyUI 原生 |
| nvfp4 | rzgar/Bernini-R-nvfp4 | — | NVIDIA fp4 | ❌ AMD 不支持 |
| MLX int4/bf16 | mlx-community | — | Apple MLX | ❌ 无关 |

GGUF 主要来源（任选其一，内容等价）：
- `vantagewithai/Bernini-R-GGUF-ComfyUI`（**36,273 下载**，Q2→Q8 全阶梯）
- `neuregex/Bernini-R-GGUF`（**30,253 下载**，Q4_K_M/Q5_K_M/Q8_0）
- `comfyit/Wan22_Bernini_GGUF`（7,512 下载，Q4_K_M/Q5_K_M/Q6_K/Q8_0）

## 二、加速技术

| 技术 | 效果 | 来源 | 本机前提 |
|---|---|---|---|
| **LightX2V 蒸馏 LoRA** | 采样步数 40→**4-6 步**（官方蓝图 turbo 模式内置，LoRA 强度 1.5/3.0） | `rzgar/Bernini-R-LightX2V-4step-loras`（18,947 下载）；attashe 仓库另含 Wan I2V 4-step v1030 双 LoRA | ✅ 原生 LoraLoader |
| **TeaCache 特征缓存** | 跨帧跳过冗余计算，最高 ~**3x** | ComfyUI-WanVideoWrapper（Kijai）节点 | ⚠️ 需安装 WanVideoWrapper |
| **APG 引导**（Adaptive Projected Guidance） | 低步数 + 高 CFG 下抑制色烧/伪影（β≈-0.75，η 0~0.5） | WanVideoWrapper / 社区节点 | ⚠️ 同上 |
| **量化推理**（int8/fp8） | 显存减半 | LightX2V Quantization 节点 | ⚠️ 同上；本机已走 fp8/int8 权重 |
| **n4w merge** | 质量向（解剖/一致性），非速度 | `rzgar/Bernini-R-n4w` | ✅ 直接替换权重 |
| **S2V（声音→视频）** | 音频驱动 + 单/双人掩码对口型 | `rzgar/Bernini-R-S2V`（自带 ComfyUI-WanBerniniS2V v2 节点 + 工作流 + wav2vec2 音频编码器） | ✅ fp16/fp8/**int8-convrot** 三档可选 |
| 双专家驻留 | 本机 64 GiB 可同时驻留 high+low，无专家切换换权重延迟 | — | ✅ 天生优势 |

> 参考社区数据：14B GGUF Q4 在 12 GB 卡上 5s/720p 视频约 7-9 分钟，且双专家换权额外 +30-60s；
> 本机显存充裕无此瓶颈，主要成本是单次前向本身。

## 三、LoRA / 微调资源

| 名称 | 作者 | 下载 | 用途 |
|---|---|---|---|
| LightX2V 4-step 双 LoRA | rzgar | 18,947 | turbo 加速（必备，蓝图已用） |
| Motion-Enhancer n4w i2v（运动增强 high/low + 解剖增强，NSFW 向） | rzgar | 4,284 | I2V 运动节奏强化；强度 1.0 起，坏帧调 1.5-2.0 |
| Bernini-R-S2V | rzgar | 206 | 音频驱动视频（对口型） |
| NSFW-Wan-UMT5-XXL-V2（文本编码器） | rzgar | — | 替换 umt5 提升提示词理解（NSFW 向） |
| SmoothMix I2V V1 low-noise（Civitai #1995784） | 社区 | — | 疑难场景用 low-noise refiner 混用技巧 |

## 四、完整 Bernini（MLLM 语义规划器 + 渲染器）—— 进阶实验项

完整 Bernini = 规划器（"思考"）+ 渲染器（"画像素"），Bernini-R 只含渲染器。
- 官方完整版：`ByteDance/Bernini-Diffusers`（diffusers 格式）
- **attashe 全家桶**（一个 repo 下齐）：`attashe/Bernini-Wan2.2-fp8-scaled`
  - 完整渲染器 fp8 双专家（15.5 GiB×2，与官方 Bernini-R fp8 结构逐字节兼容，可互换）
  - `bernini_glue.safetensors`（规划器隐藏态 → 渲染器条件的桥接模块）
  - umt5 文本编码器（3 分片）+ VAE + Wan I2V 4-step LightX2V LoRA
- MLLM 规划器：`attashe/Bernini-MLLM-Qwen2.5-VL-7B`（Qwen2.5-VL-7B 微调，8.29B，bf16，transformers 格式）；GGUF 版：`mradermacher/Bernini-MLLM-Qwen2.5-VL-7B-GGUF`（2,001 下载）
- ⚠️ **风险提示**：glue 模块的 ComfyUI 节点集成**未验证**（官方/社区工作流文档不全），属实验项；先跑通官方 Bernini-R 蓝图再碰它。若只需"提示词增强"式规划，官方蓝图的 CustomCombo 已够用。

## 五、Civitai

- **本机无法直连**（`civitai.com` 与 API 均 HTTP 000 超时/被墙），无法实时抓取；以下为网络检索所得：
- 最知名条目：**[Bernini-R GGUF + Workflow by Rebel AI]**（civitai.com/models/2671567）—— 社区低显存工作流（GGUF 权重 + 工作流 JSON，依赖 ComfyUI-GGUF / VideoHelperSuite 等）
- 其余社区条目多为 GGUF 低显存变体与 LightX2V 用法分享；**对本机（64 GiB 显存 + 官方原生蓝图）无额外价值**，需要时可走代理访问

## 六、结论

1. 本机最优解是 **int8_convrot + XB_UNetLoaderINTROCm**（Krea 同款已验证路径）+ 官方蓝图 int8 变体，
   LightX2V 已内置；GGUF 的省显存优势对本机不存在，fp8 作为备选。
2. 两个值得追加的社区能力：**S2V 音频驱动**（int8 版可走现有 XB 路径）与 **attashe 完整 Bernini**（质量上限，等 ComfyUI 集成确认）。
3. 若装 `ComfyUI-WanVideoWrapper`，可再拿 TeaCache（~3x）与 APG；代价是引入第三方节点。
