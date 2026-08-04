# Bernini 生视频全流程审阅文档（含噪点问题分析）

> 目的：完整还原"Krea2 四视图 → Bernini 多参考跳舞 → 超分"的每一步参数与产物，供审阅定位噪点来源。
> 日期：2026-08-03

## 一、环境与模型

| 项 | 值 | 备注 |
|---|---|---|
| GPU | AMD Radeon 8060S (gfx1151, 40CU), 64 GiB 专用显存 | ROCm torch 2.9.1+rocm7.2.1 |
| ComfyUI | 0.27.0 + 完整版 XB_ToolBox + VideoHelperSuite | 原生支持 Bernini |
| Bernini 权重 | **int8_convrot** 双专家（13.54 GiB × 2） | 加载：XB_UNetLoaderINTROCm，`model_type=wan`, `enable_convrot=ON`, **`weight_dtype=default`** |
| 文本编码器 | umt5_xxl_fp8_e4m3fn_scaled | CLIPLoader type=wan |
| VAE | Wan2_1_VAE_bf16（官方蓝图指定） | |
| turbo LoRA | lightx2v_T2V_14B_cfg_step_distill_v2_lora_rank64_bf16 | high@3.0 / low@1.5（机智罗预设调参） |
| 参考图 | Krea2 生成的四视图，切 4 张 512×512 | |

## 二、完整流程与参数

### Step 1：Krea2 生成四视图设定图（~2 min）
```
XB_UNetLoaderINTROCm(Moody-Krea-Mix-v5 int8, model_type=krea2, weight_dtype=bf16, convrot=ON)
→ CLIPTextEncode(四视图提示词)  [负向 = ConditioningZeroOut（零条件，无负向提示）]
→ EmptyLatentImage(832×832)
→ KSamplerAdvanced #1: 8 步, er_sde, simple, cfg=1.0, seed=424242, 0→8
→ LatentUpscaleBy 1.7x (bislerp)  → ~1414×1414
→ KSamplerAdvanced #2: 10 步, euler, sgm_uniform, cfg=1.0, 6→999（精修）
→ VAEDecode(qwen_image_vae) → woman_4view_00001_.png (1416×1416, 2.3MB)
```

### Step 2：切分四视图（瞬时）
```
PIL 2×2 四宫格切割 → 每格中心裁剪成方形 → resize 512×512 → view_0..3.png
（注意：四宫格 = 正/背/左/右 四个视角的网格，切分后每张 512×512）
```

### Step 3：Bernini 多参考图生视频（~16 min）
```
XB_UNetLoaderINTROCm(high int8, wan, convrot=ON, weight_dtype=default)
  → LoraLoaderModelOnly(lightx2v T2V, strength=3.0)     # high 专家
XB_UNetLoaderINTROCm(low int8, wan, convrot=ON, weight_dtype=default)
  → LoraLoaderModelOnly(lightx2v T2V, strength=1.5)     # low 专家
CLIP umt5 → CLIPTextEncode(正/负)
XB_BerniniConditioning(positive, negative, vae, 
    width=480, height=832, length=33, batch=1,
    reference_image_0..3 = view_0..3.png)               # ← 四参考图
BasicScheduler(simple, steps=8) → SplitSigmas(step=4)
KSamplerSelect(res_multistep)
SamplerCustom #1 (high, add_noise=ON, seed=55555, cfg=1.0, high_sigmas)
SamplerCustom #2 (low, add_noise=OFF, cfg=1.0, low_sigmas)  → latent
VAEDecode(Wan2_1_VAE) → 33 帧 480×832 PNG → dance_4view_*.png
```

### Step 4：超分放大（~7.3 min）
```
33 帧 PNG → ffmpeg 合成中间 mp4 (h264 crf 14, 24fps)
→ VHS_LoadVideo(中间 mp4)
→ UpscaleModelLoader(RealESRGAN_x4plus.pth)
→ ImageUpscaleWithModel(×4)  → 1920×3328
→ ImageScaleBy(0.5, lanczos) → 960×1664
→ VHS_VideoCombine(h264-mp4, crf 19) → dance_4view_960p.mp4 (8852 kb/s)
```

## 三、噪点（颗粒感）成因分析

### 证据
- 480p 源帧拉普拉斯方差 **124~360**（远高于正常细节水平 20-60）→ **源帧本身就有大量高频噪声**
- 放大后 lapvar 90.9 vs 双三次 18.3 → 超分把源噪声一并"增强"了

### 可能来源（按嫌疑排序）

| # | 嫌疑 | 机制 | 证据/理由 |
|---|---|---|---|
| 1 | **int8_convrot 量化** | int8 权重在低步数下解量化引入颗粒 | 对比：Krea 也是 int8 但出图正常（Krea 用 bf16 weight_dtype + 双段采样）；Bernini 用 `weight_dtype=default`，且步数更低 |
| 2 | **8 步 turbo + cfg 1.0** | 蒸馏模型低步数、无引导 → 高频不稳定 → 噪点 | 20 步无 turbo 测试（quality20）lapvar 112-122 但视觉干净；8 步版 124-360 且有噪点 |
| 3 | **RealESRGAN ×4 再缩 ×2** | ×4 放大把源噪声放大 4 倍，再缩小时噪声残留；RealESRGAN 本身会"发明"高频纹理（含噪声样颗粒） | 超分后 high-pass 3.26 vs 2.37 |
| 4 | **weight_dtype=default**（Bernini） | XB int8 加载器的 default 可能逐层即时反量化 vs bf16 加载时反量化，精度/噪声行为不同 | Krea 明确用 bf16，Bernini 用 default — 不一致，值得 A/B |
| 5 | 中间 mp4 crf14 + 终版 crf19 两次压缩 | 二次编码损失 | 影响小，非主因 |

### 关键对比（同一模型，不同配置）
- **quality20（20 步无 turbo）**：lapvar 112-122，**视觉干净** ← 步数够了就没噪点
- **dance_4view（8 步 turbo）**：lapvar 124-360，有噪点
→ **步数是最强变量**；int8 在低步数下放大了噪声

## 四、候选修复（按性价比排序）

1. **Bernini 生成提步数到 12-16 步**（turbo LoRA 可留可去）+ cfg 1.5 → 直接消源噪（代价 +8-12 min）
2. **weight_dtype 改 bf16**（与 Krea 一致）—— 一行改动，先 A/B 试
3. **超分改用 ×2 模型或先降噪**：RealESRGAN_x2 直接 2x（不做 4x 再缩），减少噪声放大；或换 anime6B/SPAN
4. **负向提示加"noise, grain, film grain"** 抑制颗粒
5. 终极：下载 **fp8_scaled 权重**对比 int8（若 int8 是噪点主因，fp8 直接解决；14.5 GiB ×2 下载）

## 五、待确认问题（供审阅）

- [ ] `weight_dtype=default` 在 XB int8 加载器里的实际精度行为？（default vs bf16）
- [ ] 8 步 turbo 的噪点是 int8 特有还是所有量化都有？
- [ ] RealESRGAN ×4→×2 与直接 ×2 模型的效果差异？

## 六、Sage Attention 实验结论（2026-08-03 补充）

- 尝试：04教程（triton_windows 3.6.0 + sageattention 1.0.6 + 战神版4文件）→ **在本机不可用**
- 现象：内核首次启动即 **GPU 驱动死锁**（进程卡 HIP 驱动内，taskkill 无法终止，CPU 持续燃烧），7 个孤儿进程需重启清理
- 附带事故：triton_windows wheel 捆绑的 _rocm_sdk_core 覆盖 7.2.1 导致 torch 崩溃（WinError 126）；已从 ui-tars-rocm env 恢复 7.2.1 修复
- 教训：教程面向 wjluoxiao 的 AMD AI Bundle 特定环境（nightly torch），不适用于 torch 2.9.1+rocm7.2.1 + gfx1151
- 本机正确状态：**triton 3.7.1（原装）+ 无 sageattention**；sage 节点保持 SDPA fallback 即可
- 后续动作：**重启机器**清理僵尸进程

## 七、HIP 退出卡死 bug 最终结论（2026-08-04）

- **根因**：驱动 32.0.23033.5002 + torch 2.9.1+rocm7.2.1 在 gfx1151 的 async 内核完成跟踪 bug ——
  启动过 GPU 内核的进程自然退出时，HIP teardown 等不到完成信号 → 100% CPU 忙等永久卡死
- **决定性对照**（hip-test 独立 env）：无内核退出干净 ✓ / 有内核退出卡死 ✗ / 有内核+显式 sync 退出干净 ✓
- **解法**：退出前 `torch.cuda.synchronize()` 显式同步
- **误判澄清**：与 sage 实验无关（早期"干净退出"全是无内核查询进程）；环境/断电/驱动重装均无效因为不是状态问题
- **日常**：ComfyUI 用 taskkill 停止（stop-comfyui.bat），独立脚本加 sync
