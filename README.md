# Medical Records → Obsidian Organizer

把纸质病历照片自动整理成结构化的 Obsidian 笔记。OCR 用 Apple Vision 框架（macOS-only），LLM（Claude / Codex 等）负责分组、模板填充、概念笔记关联与索引维护。

## 它能做什么

- **读图**：用 Swift + Apple Vision 提取病历文字（含 CoreImage 预处理：灰度、对比度增强、锐化、降噪）
- **分组**：按 `日期 + 医院 + 科室` 把多张图自动归并为单次就诊
- **生成笔记集合**：
  - 就诊记录（按复杂度生成 simple / complex 模板）
  - 诊断 / 药物 / 医院 / 检查 概念笔记（跨就诊关联）
  - 病历总览（MOC 索引，含个人信息、就诊时间线、用药记录、医院列表等）
- **跨就诊追踪**：药物 `last_prescribed` 自动更新与重排；概念笔记 `first_seen` 回填；同一诊断跨次合并
- **人工核对**：归档后展示原始 OCR 文本供逐张核对；接受修正并自动应用
- **Custom Sort 集成**：自动安装 Obsidian Custom Sort 插件并配置 `sorting-spec`，让病历总览固定在文件夹首位

## 依赖

- **macOS**（OCR 用 Apple Vision；HEIC 转换用 `sips`）
- **Swift** 命令行工具：`xcode-select --install`
- **Obsidian**（用作 vault；可选 Custom Sort 插件由 skill 自动安装）
- **Claude Code**、**Codex CLI** 或其他支持 skill 的 LLM agent

## 安装

把这个仓库 clone 到对应 agent 的 skills 目录：

**Claude Code：**
```bash
git clone https://github.com/WildWitcher/medical-records.git ~/.claude/skills/medical-records
```

**Codex CLI：**
```bash
git clone https://github.com/WildWitcher/medical-records.git ~/.agents/skills/medical-records
```

第一次运行时 skill 会询问 Obsidian vault 路径并存入 `config.json`（已 gitignore）。

## 用法

```bash
# Claude Code（自动检测患者）
/medical-records ~/Downloads/IMG_2356.HEIC

# 多张图一次处理
/medical-records ~/Downloads/img1.jpg ~/Downloads/img2.jpg

# 显式指定患者（跳过 OCR 自动识别）
/medical-records --patient 张三 ~/Downloads/img1.jpg

# 覆盖 vault 路径
/medical-records --vault ~/MyVault/Health ~/Downloads/img1.jpg
```

完整参数、模板与流程见 [SKILL.md](./SKILL.md)。

## 流程概览

```
Pre-flight（vault 路径解析）
   ↓
One-time Setup（首次运行：Custom Sort 插件安装）
   ↓
OCR Pre-processing（Apple Vision；失败回退 LLM 视觉）
   ↓
Patient Resolution（从 OCR 自动识别患者；找不到才询问）
   ↓
Stage 1: 提取 + 分组（按 日期/医院/科室 聚合，让用户确认）
   ↓
Content Filter（行政信息丢弃：户口地址、医保号、费别等）
   ↓
Stage 2: 生成笔记（按 simple / complex 模板写入）
   ↓
Image Archive（HEIC/HEIF/TIFF/RAW 自动转 JPG 归档）
   ↓
Concept Note Archive（药物/诊断超过 20 时按就诊次数排序归档）
   ↓
Reconcile（清理总览的失效链接）
   ↓
Manual OCR Verification（原始 OCR 文本逐张人工核对，接受修正）
   ↓
Completion Summary
```

## 笔记结构

```
<vault>/
└── 病历-N.姓名/
    ├── 病历总览.md             # 患者 MOC，含 sorting-spec
    ├── YYYY/                     # 按年组织的就诊记录
    │   ├── YYYY-MM-DD-科室-医院简称.md
    │   └── 扫描件/
    │       └── 原图.jpg
    ├── 诊断/                     # 慢性诊断概念笔记
    ├── 药物/                     # 所有药物概念笔记
    ├── 检查/                     # 化验、影像之外的检查
    │   ├── 血液/
    │   ├── 尿液/
    │   ├── 心电图/
    │   └── ...
    ├── 影像/                     # X 光、CT、MRI、超声 等
    ├── 医院/                     # 医院概念笔记
    ├── 过敏/、手术/、疫苗/、体检/  # 其他类别（按需用）
```

## 隐私与安全

- skill 完全本地运行，**不上传任何数据到云端**
- OCR 用 Apple Vision（本地），LLM 处理走对应 agent 的本地 / 自托管或商用 API（取决于你的 agent 配置）
- `config.json` 含本地 vault 绝对路径，已默认 gitignore
- 病案号、姓名、生日等敏感字段只写入本地 vault，不进 git

## 限制

- **macOS-only OCR**：Linux/Windows 上 `swift ocr.swift` 会失败，skill 会自动回退到 LLM 视觉读取（但失去 confidence score / `[不清晰]` 自动标记 / HEIC 自动转换）
- **中文优化**：模板字段名、提示语全部中文；OCR 配置以简繁中文 + 英文优先；非中文病历可用但模板需要适配
- **手写体识别有限**：Apple Vision 对印刷体好，手写处方常需人工核对

## License

无 License。保留所有权利。如需在其他项目中使用，请联系作者。

## 致谢

- Apple Vision Framework
- [Obsidian Custom Sort](https://github.com/SebastianMC/obsidian-custom-sort)
