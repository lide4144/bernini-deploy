# 硬件显存真值调查：为什么 agent 看到 4GB，实际是多少

> 结论一句话：**4GB 是 Windows WMI 接口的 32 位整数上限 bug，不是真实显存**。
> 本机真实可用显存（UMA）≈ 64 GiB 专用 + 可借用系统内存，ROCm PyTorch 实测报告 **99.7 GiB 可寻址**。

## 一、实测数据（2026-08 采集）

| 查询方式 | 结果 | 说明 |
|---|---|---|
| `Win32_VideoController.AdapterRAM`（WMI） | **4293918720 ≈ 4.0 GB** | ❌ **假值，WMI 截断 bug** |
| Windows 可见物理内存 | **68341796864 ≈ 63.6 GiB** | 与"64G 内存"分法吻合 |
| ROCm PyTorch `torch.cuda.get_device_properties(0).total_memory` | **99.7 GiB** | ✅ 真实可寻址（HIP 报告） |
| HIP `torch.cuda.mem_get_info()` | free 99.6 / total 99.7 GiB | ✅ 当前无占用 |
| 设备 | `AMD Radeon(TM) 8060S Graphics` | gfx1151，40 CU，cc 11.5 |
| 驱动 | 32.0.23033.5002 | |
| nvidia-smi | 不存在 | AMD 无此工具 |

## 二、4GB 谜团的根因（写给 agent 排查）

**根因 1：WMI `AdapterRAM` 是 32 位无符号整数（UInt32），上限 4,294,967,295 字节（≈4GB）。**
真实显存超过 4GB 时该字段溢出/截断（微软已知行为）。实测本机返回值 4,293,918,720
（≈4GB 且略低于 2³²），正是溢出后的假值。**任何通过 WMI `Win32_VideoController.AdapterRAM`
取显存的工具（很多 Windows agent 脚本、系统信息采集器都这么做）都会报 4GB。**

**根因 2：agent 常先查 `nvidia-smi`，AMD 机器上没有，就 fallback 到 WMI 或直接报错/报默认值。**

**根因 3：`torch.cuda.is_available()` 对纯 CUDA（NVIDIA）判断在 AMD 上是 False**，
若 agent 用标准 torch 的 CUDA 路径判断 GPU，会得出"无 GPU 或 4GB"的错误结论。

> 注：用户 BIOS/驱动将 128 GiB 物理内存分为 **64 GiB UMA 专用显存 + ~64 GiB 系统内存**
> （Windows 实测系统可见 63.6 GiB）。HIP 报告的 99.7 GiB = WDDM 下"专用 + 可共享池"
> 的可寻址总量；实际分配仍受 128 GiB 物理总量约束。对部署而言：**64 GiB 专用显存是可靠预算**。

## 三、正确检测方法（按可靠性排序）

1. **ROCm PyTorch（推荐，ComfyUI 同款后端）**
   ```bash
   C:/Users/lianj/miniconda3/envs/comfy-kitchen-hip/python.exe -c "import torch; p=torch.cuda.get_device_properties(0); print(p.name, round(p.total_memory/2**30,1),'GiB')"
   ```
   → `AMD Radeon(TM) 8060S Graphics 99.7 GiB`
2. **Vulkan 探测**（本机已带 `vulkan-probe.exe`，llama.cpp 同款）
3. **Windows 驱动/系统面板**（AMD Adrenalin / 任务管理器-性能-GPU）
4. WMI 仅可用于确认**型号与驱动**，**不可用于显存容量**（有 4GB 上限 bug）

## 四、给 agent 的显存检测脚本

见 `scripts/detect_gpu.ps1`（同时输出 WMI 假值 + torch 真值 + 内存拆分，一眼看清差异）。
把该脚本或上述 torch 单行命令告诉其他 agent，即可避免再次误报 4GB。
