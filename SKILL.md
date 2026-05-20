---
name: medical-records
description: Use when the user wants to digitize paper medical records from photos, process medical record images, or organize health records into Obsidian notes. Triggered by uploading or providing paths to photos of hospital records, prescriptions, lab results, or discharge summaries.
---

# Medical Records → Obsidian Organizer

## Overview

Reads photos of paper medical records and writes interconnected Markdown notes to an Obsidian vault (path configured on first run). Uses a bundled Swift OCR script (Apple Vision framework) to extract text before analysis — handles rotated scans and low-quality images. Falls back to native vision if OCR fails.

## Tool Names by Agent

| Operation | Claude Code | Codex |
|-----------|-------------|-------|
| Read image | `Read` | `read_file` |
| Write file | `Write` | `write_file` |
| Run shell | `Bash` | `shell` |
| Other agents | closest binary-read equivalent | closest file-write equivalent | closest shell equivalent |

> For agents not listed, use the closest available tool for reading binary/image files, writing files, and running shell commands.

## Arguments

Space-separated image file paths. Optional flags:
- `--patient 姓名` — explicit patient override; bypasses auto-detection from OCR
- `--vault <path>` — overrides the default vault location

```
/medical-records ~/Desktop/img1.jpg img2.jpg
/medical-records --patient 张三 ~/Desktop/img1.jpg img2.jpg
/medical-records --vault ~/MyVault/Health img1.jpg img2.jpg
```

- `--patient` is **optional**. When omitted, the skill resolves the patient automatically after OCR by extracting the name from the scan and matching against existing folders (see [Patient Resolution](#patient-resolution)). Only ask the user if auto-detection fails or is ambiguous.
- Patient folders follow the format `病历-N.姓名/` (e.g. `病历-1.张三/`) for natural numeric ordering — no Custom Sort needed at the root level
- To resolve `N` for a new patient: list existing `病历-*.*/` folders, take the highest number, increment by 1. If none exist, start at 1
- `<patient-dir>` = `<vault>/病历-N.姓名/`（绝对路径，用于 shell 命令）
- `<patient>` = `病历-N.姓名`（仓库相对路径前缀，用于 Obsidian wiki-link，不含 `<vault>/` 前缀和末尾斜杠）
- The root vault contains only patient folders; no index file is needed at root level
- Patient folders sort naturally by their numeric prefix without any plugin

To resolve relative image paths, run `pwd` via the shell tool first and prepend the result. Expand `~` to the absolute home directory path before passing any path to the Write tool.

---

## Pre-flight Check

**Resolve vault path** (in priority order):

1. `--vault <path>` argument → use that path
2. Saved config: `~/.claude/skills/medical-records/config.json` → read `vault` field
3. Neither found → ask the user:
   ```
   请输入病历记录仓库路径（例如 ~/Documents/Obsidian/病历记录）：
   ```
   Save the entered path:
   ```bash
   python3 -c "
   import json, os
   path = os.path.expanduser('~/.claude/skills/medical-records/config.json')
   cfg = json.load(open(path)) if os.path.exists(path) else {}
   cfg['vault'] = '<entered_path>'
   json.dump(cfg, open(path, 'w'), ensure_ascii=False, indent=2)
   "
   ```

Expand `~` to absolute path before all subsequent operations.

**Check vault exists:**
```bash
test -d <vault> && echo "OK" || echo "MISSING"
```

If `MISSING`, ask:
```
未找到 `<vault>`，是否在此路径创建新的病历记录仓库？
1. 创建
2. 重新输入路径
3. 取消
```

If **创建**: `mkdir -p <vault>` then proceed.
If **重新输入路径**: ask for a new path, update config, retry the check.
If **取消**: stop.

Patient subfolder creation happens after [Patient Resolution](#patient-resolution).

---

## One-time Setup: Custom Sort Plugin

This step runs **only on first use** — skip if already installed.

**Detect:**
```bash
test -f <vault>/.obsidian/plugins/custom-sort/main.js && echo "INSTALLED" || echo "NOT_INSTALLED"
```

If `NOT_INSTALLED`, ask the user:
```
是否安装 Custom Sort 插件？安装后「病历总览」将固定在文件列表第一位。
1. 安装
2. 跳过
```

If the user chooses **安装**, run the following steps:

**Step 1 — Download plugin files:**
```bash
mkdir -p <vault>/.obsidian/plugins/custom-sort
curl -fsSL "https://github.com/SebastianMC/obsidian-custom-sort/releases/latest/download/main.js" \
  -o <vault>/.obsidian/plugins/custom-sort/main.js
curl -fsSL "https://github.com/SebastianMC/obsidian-custom-sort/releases/latest/download/manifest.json" \
  -o <vault>/.obsidian/plugins/custom-sort/manifest.json
```

**`-f` 让 curl 在 HTTP 错误时返回非零，便于失败检测。**

**If either curl fails** (network down, GitHub unreachable, 4xx/5xx response): ask the user:
```
⚠️ 下载 Custom Sort 失败（<curl 错误信息>）。可选：
1. 检查网络后重试
2. 跳过插件（病历总览不会固定到顶部，其他流程不受影响）
3. 手动下载 main.js + manifest.json 放到 <vault>/.obsidian/plugins/custom-sort/，再继续
```
选 1：重跑 Step 1。选 2：跳过 Step 2、Step 3，继续后续流程。选 3：等用户确认手动放置完成后跳到 Step 2。

**Step 2 — Enable in Obsidian:**
```bash
# If file doesn't exist yet:
echo '["custom-sort"]' > <vault>/.obsidian/community-plugins.json

# If file already exists with other plugins, append instead:
python3 -c "
import json, sys
path = sys.argv[1]
plugins = json.load(open(path))
if 'custom-sort' not in plugins:
    plugins.append('custom-sort')
    json.dump(plugins, open(path, 'w'))
" <vault>/.obsidian/community-plugins.json
```

**Step 3 — Configure plugin:**
```bash
cat > <vault>/.obsidian/plugins/custom-sort/data.json << 'EOF'
{
  "additionalSortspecFile": "",
  "indexNoteNameForFolderNotes": "病历总览",
  "suspended": false,
  "statusBarEntryEnabled": true,
  "notificationsEnabled": true,
  "mobileNotificationsEnabled": false,
  "customSortContextSubmenu": true,
  "automaticBookmarksIntegration": true,
  "bookmarksContextMenus": true,
  "bookmarksGroupToConsumeAsOrderingReference": "sortspec",
  "delayForInitialApplication": 1000
}
EOF
```

**Notes on this configuration:**
- `indexNoteNameForFolderNotes: 病历总览` — the plugin reads sort specs from any file named `病历总览.md`, so no separate `sortspec.md` is needed (and `userIgnoreFilters` in `app.json` only hides files from search, not the file explorer, so a separate spec file would always be visible)
- `suspended: false` — the plugin auto-sets this to `true` when spec parsing fails; always reset it here
- **Subfolder sort syntax notes** (from debugging):
  - `target-folder: /*` applies rules to all direct subfolders — use `/*` not `*` (bare `*` is silently ignored)
  - `...` on its own line means "all other items in default order" — valid only outside `< >` brackets
  - `< ... >` is invalid; `...` inside brackets causes "InvalidAttributeValue" error
  - `--%FolderName` (hide-item syntax) does not hide files from the Obsidian file explorer
  - `% /:regex:/` is not valid — `/:` prefix is files-only; folder regex matching requires `target-folder:` directives

**The `病历总览.md` template (below) already includes the `sorting-spec` frontmatter field** that this plugin reads. No extra action needed.

After installation, tell the user to **restart Obsidian** for the plugin to take effect.

---

## OCR Pre-processing

Before reading images with your vision tool, run the bundled Swift OCR script on all provided images:

```bash
swift ~/.claude/skills/medical-records/ocr.swift <image1> [image2 ...]
```

The script outputs one JSON object per image:
- Success: `{"path": "...", "text": "提取的全文", "confidence": 0.87}`
- Failure: `{"path": "...", "error": "原因"}`

The script applies three CoreImage preprocessing steps before recognition: grayscale + contrast boost, unsharp mask sharpening, and noise reduction. Apple Vision auto-corrects image rotation. Low-confidence lines are replaced with `[不清晰]` inline.

**If the script succeeds for an image:** use the `text` field as the source of truth for Stage 1 extraction. Do not re-read the image with your vision tool.

**Use the `confidence` field to decide whether to flag the image:**
- `confidence ≥ 0.75`: reliable, proceed normally
- `0.5 ≤ confidence < 0.75`: acceptable, but note in `## 备注` that OCR quality was moderate
- `confidence < 0.5`: low quality — fall back to reading the image with your native vision tool instead, and log in `## 待确认`

**If the script fails** (error field present, or `swift` command not found): fall back to native vision tool.

**Vision fallback 输出的处理与 OCR 同等对待：** 视觉模型读出的字段也可能不完整（某些 section 模糊或视觉模型未识别）。按以下规则处理缺失字段：
- 看不清 / 视觉模型未给出 → 在对应 section 写 `[图片不清晰，无法识别]`（与 OCR 的 `[不清晰]` 等效）并登记到 `## 待确认`
- Simple visit 模板的 `## 现病史` / `## 体格检查` 等可选 section，如果视觉模型也没给出任何内容，则**省略整个 section**（不要留空标题）

**If native vision also fails** (image unreadable / corrupt / completely illegible content):
- Record extracted fields as `date = unknown`, `hospital = 未知医院`, `department = 未知科室`
- Image groups into the `未知日期` bucket in Stage 1
- After grouping, **ask the user explicitly**:
  ```
  图片「<filename>」无法被 OCR 或视觉模型识别。请选择：
  1. 跳过该图（不建任何笔记，仅在 待确认 留条目）
  2. 仍创建占位就诊记录（推荐 否）
  3. 取消整次运行
  ```
- 无论选 1 或 2，都在 `## 待确认` 写入：`<filename>：图片完全无法识别，请重新拍摄/扫描后再次处理`

---

## Patient Resolution

Runs **after** OCR Pre-processing, **before** Stage 1.

**If `--patient 姓名` was provided:** use it directly. Skip auto-detection and jump to "Folder setup" below.

**Otherwise, auto-detect patient from OCR text:**

Search every image's OCR text for patient name patterns:
- Chinese label: `姓名(?:Name)?[\s:：]+([^\s\n]+)`
- Chinese alt: `患者(?:姓名)?[\s:：]+([^\s\n]+)`
- English: `Name[\s:：]+([一-鿿]+|[A-Za-z]+)`

A standard Chinese name is 2–4 Han characters. Reject candidates that:
- Match common department names (内科、外科、骨科、儿科、皮肤科、…)
- Contain digits or punctuation
- Appear to be a doctor name (preceded by `医生`/`Doctor`)

**Resolution logic:**

| 情形 | 处理 |
|------|------|
| 所有图都识别出同一姓名 + 仓库中存在 `病历-N.<name>/` | 直接使用该患者，无需询问 |
| 所有图都识别出同一姓名 + 仓库中无对应文件夹 | 询问：`未在仓库中找到患者「<name>」。1. 新建 病历-<N>.<name>/  2. 选择已有患者  3. 取消` |
| 不同图识别出不同姓名 | 询问：`检测到多个患者姓名 (<n1>, <n2>, ...)。请选择本批扫描件归属的患者，或取消并分批处理。` |
| 任一图都未识别出姓名 / OCR 失败 | 询问：`未能从扫描件识别患者姓名。请选择：1. <现有患者列表>  2. 新建患者（请输入姓名）  3. 取消` |

In **all "ask user" cases**, list the existing patients found in the vault so the user can pick by number rather than retyping:

```bash
ls <vault> | grep -E "^病历-[0-9]+\." | sort -t. -k1.4 -n
```

**User input handling:**
- **用户选「取消」** → 立即终止本次运行，已经 mkdir 的空目录保留（不清理），不写任何笔记或概念文件，向用户输出 `已取消，未做任何文件改动。`
- **用户输入非法序号 / 空白 / 无法解析的内容** → 重新展示同一组提问；连续 3 次无效后视为取消，按上一条处理

**Folder setup** (after patient is resolved, regardless of path):

```bash
mkdir -p <patient-dir>/{诊断,药物,过敏,影像,手术,疫苗,体检,医院,检查}
```

> **Year folders:** When creating a visit note for a year not yet in `<patient-dir>/病历总览.md`'s `sorting-spec`, automatically insert `% YYYY` at the correct descending position (after `% YYYY+1`, before `% YYYY-1`). The first year entry always follows the `病历总览` line; the last always precedes `% 诊断`.

---

## Stage 1: Extract & Group

For each image, extract the following from the OCR text (or native vision output if OCR failed):

| Field | What to extract | Fallback if not found |
|-------|----------------|----------------------|
| `date` | 就诊日期 / 检查日期, format YYYY-MM-DD | `unknown` |
| `hospital` | 医院全称 | `未知医院` |
| `department` | 科室 | `未知科室` |
| `text` | All legible text verbatim (from OCR output or vision) | Mark illegible spans as `[不清晰]` |

**Grouping rule:** Images with identical `date + hospital + department` belong to one visit. Images where `date = unknown` → group as `未知日期`.

**Show the user the detected grouping and ask for confirmation before continuing:**

```
发现以下就诊记录（共 N 次就诊，M 张图片）：

1. 2024-03-15 · 内科 · 协和医院（2 张图片）
2. 2023-11-02 · 骨科 · 人民医院（1 张图片）
3. 未知日期 · 未知科室 · 未知医院（1 张图片）⚠️ 日期无法识别

分组正确吗？如需调整请说明，否则回复「确认」继续。
```

Wait for confirmation. Apply any corrections the user requests before proceeding to Stage 2.

---

## Content Filter (Non-Medical Info)

When writing visit notes, concept notes, or `病历总览.md` from OCR text, **exclude administrative / billing / contact information**. These belong to hospital records management, not the patient's clinical history.

**丢弃（不要记录）：**

| 字段 | 原因 |
|------|------|
| 户口地址 / 家庭住址 / 联系电话 / 邮编 | 联系/行政信息，与诊疗无关 |
| 费别 / 医保类型 / 医保号 / 社保号 / 自费等支付方式 | 计费信息 |
| 身份证号 / 护照号 | 高敏感 PII，非诊疗必需 |
| 挂号号 / 排队号 / 单据号 | 流程性数据 |
| 收费窗口 / 缴费金额 / 价格明细 | 财务信息 |
| 打印日期（仅当与就诊日期不同时） | 文档生成时间，非临床时间 |

**保留（属于临床上下文）：**
- 患者标识：姓名、性别、出生日期、年龄
- 临床标识符：病案号 / Medical Record No.（用于跨次就诊关联）
- 就诊信息：就诊日期、就诊时间、医生姓名、科室、医院、院区
- 所有临床内容：主诉、现病史、过去史、体格检查、辅助检查、诊断、治疗方案、处方、医嘱

**例外：** 当患者明确要求记录某条行政字段（例如长期保留病案号外的某个内部 ID）时遵循用户指示。

---

## Stage 2: Generate Notes

Process each visit group. Determine complexity first, then generate the appropriate note set.

### Complexity Rules

**Simple visit** → 1 file total. ALL of the following must be true:
- Exactly one diagnosis
- No chronic condition (高血压, 糖尿病, 哮喘, 冠心病, 高血脂, 肝炎, 肾病, etc.)
- All medications have a **defined short course** (见下方 "defined end course" 定义)
- No lab or imaging result flagged as abnormal (↑ ↓ H L 箭头 or 异常)
- No explicit follow-up appointment noted

**Complex visit** → visit file + concept notes. ANY of the following is true:
- Chronic condition present
- 2 or more distinct diagnoses
- Any medication without a defined end date (见下方 "undefined end" 定义)
- Lab/imaging value marked as abnormal
- Explicit follow-up appointment or monitoring instructions

**"Defined end course" 的严格定义**（按 OCR / 视觉模型读出的字面）：

| 处方原文表述 | 分类 |
|------|------|
| 明确写"× N 天 / N 周 / N 月" 或 "服 N 天" | ✅ defined（短期） |
| 明确写"长期" / "必要时" / "PRN" / "遵医嘱" / "维持" | ❌ undefined（触发 complex） |
| 只给瓶数/片数/支数 + 频次，但无时间区间（如 "30 片 每日 2 次"、"2 瓶 每周 2 次"） | ❌ undefined（触发 complex）— 不推算疗程，按字面 |
| 单纯写剂量（如 "每次 20mg"），完全无频次和时长 | ❌ undefined |

**不要**根据瓶数+频次反推疗程（推算可能不准且超出 OCR 字面）。一律按字面判断。

---

### Filename Convention

Visit note filenames use the hospital **abbreviation (简称)**, not the full official name:
- `2023-05-12-内科-协和医院.md` ✓
- `2023-05-12-内科-北京协和医院.md` ✗

**Deriving the abbreviation:** Use the standard colloquial short form (e.g., 北京协和医院 → 协和医院, 四川大学华西医院 → 华西医院, 复旦大学附属中山医院 → 中山医院). If uncertain, ask the user.

Campus (院区) is recorded in the frontmatter `hospital` field but is **not** included in the filename or the H1 title. If a patient visits multiple campuses of the same hospital on the same day in the same department, append a campus short code to the filename to avoid conflict (e.g., `2023-05-12-内科-协和医院东院.md`).

**科室名：** 文件名中的科室**不缩写**，按 OCR / 视觉模型读出的原文照写（包括较长的科室名如 `耳鼻咽喉头颈外科`、`心血管内科` 等）。不要主观映射到俗称（如不要把 `耳鼻咽喉头颈外科` 改写为 `耳鼻喉科`）。

---

### Tags 与 frontmatter 累加规则

适用于概念笔记 frontmatter 中的 `tags` 字段：

- **药物概念笔记 `tags`：** 每次追加新就诊到 `## 就诊记录` 时，如该就诊的**科室不在当前 tags 列表内**，把该科室追加进去（保留既有标签）。例：药物原 `tags: [药物, 皮肤科]`，新增内科就诊后变为 `tags: [药物, 皮肤科, 内科]`
- **诊断概念笔记 `tags`：** 同上规则——首次创建时 `tags: [诊断]`，后续就诊涉及新科室就累加
- **医院概念笔记 `tags`：** 始终保持 `tags: [医院]`，不累加科室（医院横跨多科室是常态）

**诊断名称写入（用于概念笔记文件名、H1 标题、visit note frontmatter `tags` 中的诊断标签）：** 按 OCR / 视觉模型读出的**字面原文**，不做上位映射。例：原文是 `2型糖尿病` 就用 `2型糖尿病`，不简化为 `糖尿病`；原文是 `急性化脓性扁桃体炎` 就用完整名，不简化为 `扁桃体炎`。上位概念可用 Obsidian 全文搜索找到，不在 tags 里冗余。

---

### File: Simple Visit Record

Path: `<patient-dir>/YYYY/YYYY-MM-DD-科室-医院简称.md`

````markdown
---
date: YYYY-MM-DD
hospital: 医院名称
department: 科室
medical_record_no: 病案号（如无则省略此字段）
type: 就诊记录
tags:
  - 就诊记录
  - 科室名
---

# YYYY-MM-DD 科室就诊（医院名称）

## 主诉
（从图片原文提取）

## 现病史
（从图片原文提取，若无则省略此节）

## 体格检查
（从图片原文提取，若无则省略此节）

## 诊断
- 诊断名称

## 治疗方案 / 医嘱
（从图片原文提取）

## 用药
| 药物 | 剂量 | 频次 | 疗程 |
|------|------|------|------|
| [[<patient>/药物/药物名]] | Xmg | 每日X次 | X天 |

## 备注
（其他临床备注，或注明 [图片不清晰，无法识别]。**不要**写病案号、户口地址、医保号等行政信息——病案号已在 frontmatter，行政信息按 Content Filter 章节丢弃）

## 原始扫描件
![[文件名.jpg]]
````

---

### File: Complex Visit Record

Path: `<patient-dir>/YYYY/YYYY-MM-DD-科室-医院简称.md`

````markdown
---
date: YYYY-MM-DD
hospital: 医院名称
department: 科室
medical_record_no: 病案号（如无则省略此字段）
type: 就诊记录
tags:
  - 就诊记录
  - 科室名
  - 主要诊断名
related:
  - "[[<patient>/诊断/诊断名1]]"
  - "[[<patient>/诊断/诊断名2]]"
---

# YYYY-MM-DD 科室就诊（医院名称）

## 主诉
（从图片原文提取）

## 现病史
（从图片原文提取）

## 体格检查
（从图片原文提取，若无则省略此节）

## 辅助检查
（化验、影像等，从图片原文提取；异常值保留原始标注如 ↑ H）

## 诊断
- [[<patient>/诊断/诊断名1]]
- [[<patient>/诊断/诊断名2]]

## 治疗方案 / 医嘱
（从图片原文提取）

## 用药
| 药物 | 剂量 | 频次 | 疗程 |
|------|------|------|------|
| [[<patient>/药物/药物名]] | Xmg | 每日X次 | 长期 |

## 备注
（其他临床备注，或注明 [图片不清晰，无法识别]。**不要**写病案号、户口地址、医保号等行政信息——病案号已在 frontmatter，行政信息按 Content Filter 章节丢弃）

## 原始扫描件
![[文件名.jpg]]
````

---

### 用药表 `疗程` 列填法规范

适用于 Simple 与 Complex 两种 visit 模板的 `## 用药` 表格。**严格按 OCR / 视觉模型字面填**：

| OCR 原文 | `疗程` 列填 |
|---------|-----------|
| "× 7 天" / "服 14 天" / "用 2 周" | `7 天` / `14 天` / `2 周`（保留单位） |
| "长期服用" / "维持" | `长期` |
| "必要时" / "PRN" | `必要时` |
| "遵医嘱" | `遵医嘱` |
| 只给瓶数/片数+频次但无时间区间（如 "30 片 每日 2 次"） | `未明确` |
| OCR 看不清该字段 | `[不清晰]` |

**关键区别：**
- `未明确`：OCR 看清了，但原文没写疗程（信息确实不在处方上）
- `[不清晰]`：OCR/视觉模型没读出来（看不清）
- `长期` / `必要时` / `遵医嘱`：OCR 原文写了这些字眼，照写

**不要**根据剂量+频次+总量自行推算"约 X 天"——这是字面外的推断。

---

### File: Concept Note (Diagnosis or Medication)

Create one concept note per **chronic diagnosis** and per **medication** (all medications, regardless of course duration).

**Before creating:** check if `<patient-dir>/诊断/名称.md` or `<patient-dir>/药物/名称.md` already exists.
- Exists → **append only** to the `## 就诊记录` section. Do NOT overwrite.

  Append format for subsequent visits (no label):
  - [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]
- Does not exist → create new file.

Path: `<patient-dir>/诊断/名称.md` or `<patient-dir>/药物/名称.md`

````markdown
---
type: 诊断
tags:
  - 诊断
first_seen: YYYY-MM-DD
---

# 诊断名

## 就诊记录
- [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]（首次确诊）

## 备注
````

For medications:

````markdown
---
type: 药物
tags:
  - 药物
first_seen: YYYY-MM-DD
last_prescribed: YYYY-MM-DD
---

# 药物名

**规格：** 规格（商品名，如有）｜**用法：** 用法｜**频次：** 频次

## 就诊记录
- [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]（首次用药）

## 备注
````

**概念笔记 frontmatter 维护规则**（适用于 `诊断/`、`药物/`、`医院/` 三类概念笔记）：

- **新建时：** `first_seen = 当前就诊日期`；药物额外有 `last_prescribed = first_seen`
- **已存在 → 追加新就诊到 `## 就诊记录` 时：**
  - **`first_seen`**：取 `min(当前值, 新就诊日期)`。若新就诊日期 < 当前 `first_seen`，把 `first_seen` 回填到更早的日期，**并把「首次用药」/「首次确诊」/「首次就诊」标签从原条目移到新（更早）那条**——只有真正第一次出现的就诊才带这个标签
  - **`last_prescribed`**（仅药物）：取 `max(当前值, 新就诊日期)`。只在新就诊日期 > 当前值时更新
- **`## 就诊记录` 列表本身：** 按就诊日期降序排列，新条目按其 date 定位插入（与就诊时间线规则一致）

---

### File: Hospital Concept Note

Create one hospital note per **distinct hospital** encountered. Check if `<patient-dir>/医院/简称.md` already exists before creating.

- **Exists** → append the new visit to `## 就诊记录`. Do NOT overwrite.
- **Does not exist** → create new file.

Path: `<patient-dir>/医院/医院简称.md`

````markdown
---
type: 医院
tags:
  - 医院
full_name: 医院全称
first_seen: YYYY-MM-DD
---

# 医院简称

**全称：** 医院全称
**院区：** 院区名（仅当 OCR / 视觉模型识别到院区时写；未识别到则**省略整行**，不要填"待补充"。若该医院有多个院区，已访问的每个院区都列出，用顿号分隔）

## 就诊记录
- [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]（科室，首次就诊）

## 备注
````

---

### File: 病历总览.md (MOC)

Path: `<patient-dir>/病历总览.md`

Check if file exists:
- **Exists** → update in place: 把新就诊**按日期降序定位插入** `## 就诊时间线`（不是简单 prepend——若新就诊日期比已有的某些条目更早，应插入到对应位置；若同一日期已有条目，按文件名拼音升序作 tiebreaker），refresh `## 个人信息` fields when newer data found (e.g., 最近体重 if a newer visit measured it; new 病案号 if visiting a new hospital), add new diagnoses/medications to their lists, append unreadable items to `## 待确认`. **每次改动后将 frontmatter `updated` 字段刷新到执行当日（YYYY-MM-DD）。**
- **Does not exist** → create fresh with this structure.

````markdown
---
type: 索引
updated: YYYY-MM-DD
sorting-spec: |
  病历总览
  % 2026
  % 2025
  % 2024
  % 2023
  % 2022
  % 2021
  % 2020
  % 2019
  % 2018
  % 2017
  % 2016
  % 2015
  % 2014
  % 2013
  % 2012
  % 2011
  % 2010
  % 诊断
  % 药物
  % 过敏
  % 检查
  % 影像
  % 手术
  % 疫苗
  % 体检
  % 医院
  target-folder: /检查
  % 血液
  % 尿液
  % 心电图
  % 内镜
  % 病理
  % 其他
  target-folder: /*
  ...
  % 扫描件
---

# 病历总览

## 个人信息
- **姓名：** <从患者文件夹名提取，如 病历-1.张三 → 张三>
- **性别：** <从就诊记录提取，无则填 "待补充">
- **出生日期：** <从就诊记录提取，无则填 "待补充">
- **血型：** <从就诊记录提取，无则填 "待补充">
- **身高 / 最近体重：** <从最近一次含 cm/kg 测量的就诊提取，格式：XXXcm / XXkg（YYYY-MM-DD 测量，BMI XX.XX）>
- **最近 BMI：** <若某次就诊只测了 BMI 没给 cm/kg，单独记在此行；格式：XX.X（YYYY-MM-DD 测量）；若身高/最近体重已含 BMI 或无独立 BMI 记录，省略此行>
- **过敏史：** <从 过敏/ 子目录或就诊记录提取，无则填 "暂无记录">
- **既往史 / 手术史：** <从就诊记录 备注/既往史 提取，无则填 "暂无记录">
- **病案号：** <格式：医院简称 病案号；多家医院用顿号分隔。注：visit note frontmatter 的 `medical_record_no` 是单次就诊的权威源，此处是跨就诊汇总>

## 就诊时间线
<!-- 按 date 降序排列；新就诊按其 date 定位插入到正确位置（不是固定 prepend）；同日多条按文件名拼音升序 -->
- [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称|YYYY-MM-DD · 科室 · 医院简称]]

## 诊断列表
<!-- 仅展示慢性病诊断概念笔记的索引；急性 / 短期诊断不建概念笔记，仅出现在各就诊记录的 ## 诊断 区块内 -->
- [[<patient>/诊断/诊断名]]

## 用药记录
- [[<patient>/药物/药物名]]

## 检查列表
<!-- 按 date 降序排列；新检查按其 date 定位插入到正确位置；同日多条按文件名拼音升序 -->
- [[<patient>/检查/类别/YYYY-MM-DD-检查项目]]

## 医院列表
<!-- 按医院简称拼音升序 -->
- [[<patient>/医院/医院简称]]

## 待确认
<!-- 图片模糊或无法识别的内容 -->
- [[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]：第X张图片部分内容不清晰
````

**Section rules:**
- **空 section 占位**：任一 section（`就诊时间线` / `诊断列表` / `用药记录` / `检查列表` / `医院列表` / `待确认`）在没有条目时，标题与 HTML 注释之间保留，但下方填一行 `_暂无记录_`（斜体）。有内容时移除该占位行。
- **用药记录条目格式**：仅写 `- [[<patient>/药物/药物名]]`，不附加用法、疗程、状态等说明文字。详情写在各药物概念笔记内。
- **用药记录排序**：按各药物笔记 frontmatter 的 `last_prescribed` 降序（最近开药的在前）；并列时按药名拼音升序。任何药物 frontmatter 的 `last_prescribed` 更新后，写入总览时需对该 section 重新排序。

---

## Idempotency

Before writing any **visit file**, ensure the year folder exists:

```bash
mkdir -p <patient-dir>/YYYY
```

Then check if the file already exists:

```bash
test -f <patient-dir>/YYYY/YYYY-MM-DD-科室-医院简称.md && echo "EXISTS"
```

If EXISTS, ask the user:
```
注意：YYYY-MM-DD-科室-医院简称.md 已存在。请选择：
1. 覆盖（以新提取内容替换）
2. 跳过（保留现有文件）
```

**Concept notes:** always merge (append new visit reference), never ask, never overwrite.

**`病历总览.md`** is always updated in place without prompting — it accumulates all visit history and is never overwritten.

---

## Write Failure Handling

Applies globally to every `mkdir`, file `Write` / `Edit`, `cp`, `sips`, or other filesystem operation in this skill (covers Pre-flight vault creation, Patient Resolution folder setup, Stage 2 visit/concept/MOC writes, Image Archive copy/conversion, Examination notes, Concept Note Archive index, and Reconcile write-back).

**Failure detection:** any non-zero exit code from shell commands, or any error reported by the Write/Edit tool.

**On failure:**

1. **立即停止**，不要进入下一步。
2. **向用户报告：**
   ```
   ❌ 写入失败
   失败操作：<command or tool call>
   目标路径：<absolute path>
   错误信息：<error output>
   
   本次已成功写入的文件（可手动回滚）：
   - <file1>
   - <file2>
   ...
   ```
3. **不要自动重试。** 等用户指令再处理。
4. **不要继续后续步骤**（Concept Note Archive / Reconcile / Manual OCR Verification / Completion Summary 全部跳过）—— 它们假定前序写入全部成功。

用户可选：
- 修复底层问题（权限/磁盘）后重新运行该 skill：Idempotency 会自动跳过已存在的文件
- 手动删除上面列出的部分文件以清理后重新运行
- 进一步诊断

---

## Examination Notes (检查)

Create an examination note for every test or study that has **actual results** in the scanned documents. Do not create notes for tests that are only *recommended* (e.g., "建议完善MRI").

**Category mapping:**

| Category folder | Examples |
|----------------|---------|
| 血液 | 血常规、生化全套、肝功能、肾功能、肿瘤标志物 |
| 尿液 | 尿常规、尿培养 |
| 心电图 | 常规心电图、动态心电图 |
| 内镜 | 胃镜、肠镜、支气管镜 |
| 病理 | 活检、细胞学 |
| 其他 | 肺功能、皮肤点刺、不属于以上类别的检查 |

> Imaging studies (X光、CT、MRI、PET-CT、超声/B超/彩超) go in `<patient-dir>/影像/`, not in `检查/`.

**Path:** `<patient-dir>/检查/<类别>/YYYY-MM-DD-检查项目.md`

Create the category subfolder only when writing the first note into it:
```bash
mkdir -p <patient-dir>/检查/<类别>
```

Same rule applies to `影像/`: create subfolders (e.g., `影像/超声/`) on demand, never pre-create empty ones.

**Note format:**

````markdown
---
date: YYYY-MM-DD
type: 检查结果
category: 类别
visit: "[[<patient>/YYYY/YYYY-MM-DD-科室-医院简称]]"
tags:
  - 检查
  - 类别
---

# YYYY-MM-DD 检查项目名

## 结果
（表格形式记录各指标；异常值保留原始标注如 ↑ ↓ H L）

| 项目 | 结果 | 参考范围 | 标志 |
|------|------|---------|------|
| 项目名 | 数值 | 参考范围 | ↑ |

## 备注
（结论或解读，或注明 [图片不清晰，无法识别]）
````

**Idempotency:** check if the file already exists before creating. If it does, follow the same overwrite/skip prompt as visit notes.

**Link from visit note:** in the `## 辅助检查` section of the visit record, replace plain-text references with wiki-links:
```
- [[<patient>/检查/血液/2023-05-12-血常规]]
```

**Update 病历总览:** 把新检查按 date 降序定位插入 `## 检查列表`（不是固定 prepend；同日多条按文件名拼音升序）。

---

## Image Archive

After writing each visit note, copy the source image(s) for that visit into the vault and embed them at the end of the note.

**Copy images into the year folder's `扫描件/` subfolder:**
```bash
mkdir -p <patient-dir>/YYYY/扫描件
```

**Format handling:** Obsidian renders these natively — copy as-is: `jpg`, `jpeg`, `png`, `gif`, `bmp`, `svg`, `webp`, `avif`.

For all other formats (`heic`, `heif`, `tif`, `tiff`, `nef`, `cr2`, `arw`, `dng`, or anything not in the list above), convert to JPG using macOS `sips` before archiving:

```bash
# For Obsidian-supported formats
cp "<source_image_path>" <patient-dir>/YYYY/扫描件/<basename>.<ext>

# For unsupported formats (HEIC, TIFF, RAW, etc.) — convert to JPG
sips -s format jpeg "<source_image_path>" --out <patient-dir>/YYYY/扫描件/<basename>.jpg
```

The basename keeps the original filename without extension (e.g. `IMG_2356.HEIC` → `IMG_2356.jpg`).

**Append to the end of the visit note** — embed with the **archived filename** (post-conversion extension if converted):
````markdown
## 原始扫描件
![[文件名.jpg]]
![[文件名2.jpg]]
````

If a visit has multiple source images, embed each one in order.

**If copy or conversion fails** (file not found, permission error, sips error): skip embedding and log in `<patient-dir>/病历总览.md` → `## 待确认`: `[[<patient>/YYYY/就诊文件名]]：原始图片无法存档，路径：<原始路径>`

---

## Unreadable Content

- Write `[图片不清晰，无法识别]` inline at every illegible position.
- Do NOT guess, infer, or fabricate any medical information.
- Log every occurrence in `<patient-dir>/病历总览.md` → `## 待确认`.

---

## Concept Note Archive

Applies to both `诊断/` and `药物/`. Runs automatically after all notes are written.

The same rule governs both folders:

| Folder | Index note | 病历总览 section |
|--------|-----------|----------------|
| `诊断/` | `诊断/其他诊断.md` | `## 诊断列表` |
| `药物/` | `药物/其他药物.md` | `## 用药记录` |

**For each folder:**

```bash
ls <patient-dir>/<folder>/*.md 2>/dev/null | grep -v "其他.*\.md" | wc -l
```

If count ≤ 20: skip.

If count > 20:
1. For each `.md` file (excluding the index note), count lines in `## 就诊记录` → visit count
2. Sort descending by visit count
3. Top 20 → listed normally in 病历总览 section
4. Rank 21+:
   - Create or overwrite the index note:

````markdown
---
type: <诊断索引 or 药物索引>
tags:
  - <诊断 or 药物>
updated: YYYY-MM-DD
---

# 其他<诊断 or 药物>

按就诊次数排序，以下条目出现次数低于前 20 位。

| 名称 | 就诊次数 |
|------|---------|
| [[<patient>/<folder>/名称]] | N 次 |
````

   - In 病历总览, replace rank 21+ direct links with:
     `- [[<patient>/<folder>/其他<诊断 or 药物>]]（其余 N 种）`

Individual `.md` files are **never moved or deleted** — only the overview and index note reflect the ranking. This preserves all internal links.

---

## Reconcile

Runs automatically at the end of every skill execution, before the completion summary.

For each of the following sections in `<patient-dir>/病历总览.md`:
- `## 就诊时间线`
- `## 待确认`

Extract every `[[link]]` or `[[link|display]]`, resolve the linked file path:
```bash
test -f <patient-dir>/<link>.md && echo "OK" || echo "MISSING"
```

Remove any line whose link resolves to a missing file. Write the cleaned content back to `病历总览.md`.

Report removed entries in the completion summary.

---

## Manual OCR Verification

Runs **after Reconcile, before the Completion Summary**. Always runs, regardless of OCR confidence.

Present every image's OCR text back to the user for manual review. The goal is to catch silent OCR errors that passed the confidence threshold (e.g. 0.8 confidence with one wrong character in a drug name).

**Format:**

```
归档已完成。以下是各扫描件的 OCR 提取结果，请逐张核对：

📄 <image1 filename>（confidence 0.XX）
<OCR text，原样展示包括 [不清晰] 标记>

📄 <image2 filename>（confidence 0.XX 或 "OCR 失败，已用视觉模型读取"）
<OCR text 或视觉模型读取的等价文本>

请选择：
1. 全部正确，继续
2. 需要修正（请描述哪张图、哪一处错误、正确内容）
```

**If the user replies with corrections:**

1. **含糊修正检测：** 若用户的回复中含 "错了/不对/有问题/不准/识别错" 等否定语，但**未给出明确替换值**，追问：
   ```
   请补充正确内容：「<原识别值>」应改为？
   ```
   不要猜测、不要根据上下文推断，问到拿到明确替换值再继续。

2. **应用修正：**
   - Identify which note(s) reference the affected content (visit note / concept note / 病历总览)
   - Apply the corrections in place
   - If link text changes (e.g. drug name was misread), rename the concept note file and update all wiki-links pointing to it

3. **复杂度重判定：** 修正应用完后，对每个受影响的就诊重跑 Complexity Rules（见 Stage 2）：
   - 如果判定结果改变（simple ↔ complex）：用新模板重生成 visit note，保留原 frontmatter 中的 `date / hospital / department / type`，按新复杂度补全 `tags / related` 字段及新增/移除的 section（现病史、辅助检查等）
   - 涉及的概念笔记 cross-link 同步更新
   - 向用户输出：`修正触发就诊复杂度重分类（<old>→<new>），visit note 已按新模板重生成`

4. **Reconcile：** 最后重跑一次 Reconcile 清理可能产生的失效链接。

**If the user replies "全部正确":** proceed to Completion Summary.

> This step is non-skippable. OCR confidence is a heuristic; human verification is the only reliable check for medication names, dosages, and diagnoses where a single-character error can be clinically significant.

---

## Completion Summary

After all files are written, report:

```
✅ 完成！本次处理结果：

就诊记录：N 个（新建 X，跳过 Y）
概念笔记：N 个（新建 X，更新 Y）
原始扫描件：N 张（已存档至 YYYY/扫描件/）
病历总览：已更新
清理失效条目：N 条（就诊时间线 X 条，待确认 Y 条）

⚠️ 待确认（N 处图片不清晰）：
  - 见 病历总览.md → 待确认 章节
```
