---
name: release-apple
description: >-
  Guided release workflow for iOS and macOS Xcode repositories: summarizes
  user-facing release notes since the last release/v* tag, determines and
  confirms the next semantic version with the user, updates the repository's
  changelog files, and runs the bundled release.sh script to test, build
  Release (iOS Simulator or macOS), commit, and create the local
  release/vVERSION tag. Use when the user asks to release a new version,
  prepare a release, generate release notes, or cut a release tag.
---

# 通用自动发版工作流

使用本 Skill 内置脚本 [scripts/release.sh](./scripts/release.sh) 完成 iOS / macOS Xcode 项目的发版准备：生成并确认面向用户的更新记录、确定新版本号、更新发布记录文件，并执行测试、Release 构建、本地提交与打标签。

下文中 `<RELEASE_SCRIPT>` 指本 Skill 目录下的 `scripts/release.sh`。

先查阅目标仓库的发版文档和现有更新记录，确定必需的语言、对应文件和校验方式。没有仓库约定时，默认维护仓库根目录的 `CHANGELOG.md`，文案使用用户指定的语言；如未指定，沿用现有记录的语言，没有历史记录时使用对话语言。

仓库要求双语或多语言时，每种必需语言都必须有完整、非空的版本区块，且版本号与发布日期一致。一次性展示所有语言的终稿，全部确认后再写入；任一语言的文案、版本或日期改变，都要重新展示完整终稿并确认。缺少语言文件时，确认后创建该文件；无法确定必需语言、文件对应关系或完成任一必需文案时，先向用户确认，不得按剩余语言发版。

仓库的校验入口可调用本 Skill 内置的 [scripts/release-notes.sh](./scripts/release-notes.sh)：`bash <NOTES_SCRIPT> VERSION [--output-dir DIR] LOCALE=CHANGELOG [...]`，其中 `<NOTES_SCRIPT>` 是本 Skill 内该脚本的路径。为每种必需语言显式传入映射。脚本校验版本区块、非空列表和 `YYYY-MM-DD` 日期，并检查各文件的发布日期一致。指定输出目录时，全部校验通过后才生成各自的 `WhatToTest.<LOCALE>.txt`。

## 前置检查

1. 确认当前处于 Git 仓库中，且本 Skill 的 `<RELEASE_SCRIPT>` 具备可执行权限。
2. 检查工作区状态：`git status --porcelain`。
   - 如果存在未提交改动（除历史遗留的更新记录文件外），先提醒用户提交或暂存后再继续，避免后续发版脚本拦截。
3. 若仓库配置了 `origin` 远端，尝试执行 `git fetch --tags origin` 同步远端标签；若拉取失败，如实告知用户并确认是否继续。

## 执行步骤

### 1. 生成更新记录

1. 查找当前分支最近一次匹配 `release/v*` 的标签：
   ```sh
   git describe --tags --abbrev=0 --match 'release/v*'
   ```
   - 找到标签（记为 `<last_tag>`）时，收集 `<last_tag>..HEAD` 之间的提交。
   - 若当前分支尚无任何 `release/v*` 标签，则收集仓库从首次提交到 `HEAD` 的全部提交，并在向用户汇报时明确说明当前无历史 `release/v*` 标签。
2. 查看提交历史（优先排除合并提交；若结果为空再检查完整提交）：
   ```sh
   git log <range> --no-merges --format='%H%n%s%n%b---'
   ```
   - 如 `<last_tag>..HEAD` 没有任何新提交，直接告知用户并停止等待指示。
   - 若单条提交信息过于简略，可按需运行 `git show --stat <hash>` 辅助确认实际影响范围。
3. 按以下原则总结更新记录：
   - **面向用户、易懂**：使用各文件指定的语言自然清晰地描述用户可感知的变化，尽量减少内部术语、类名、函数名或文件路径。
   - **无序列表**：使用 Markdown 无序列表（`- ...`），每条保持简洁明了。
   - **排序规则**：按改动范围从大到小排序，**Feature（新功能）优先，Optimize（体验/性能优化）其次，Bugfix（问题修复）最后**。
   - **过滤规则**：对用户无感知的简单代码重构、格式整理、注释微调、Debug 改动或内部脚本整理直接忽略。若所有提交均对用户无感知，如实告知用户并询问如何填写。

### 2. 获取新版本号

1. 运行脚本只读查询当前版本号和 Build 号：
   ```sh
   <RELEASE_SCRIPT> --current-version
   ```
   输出格式为 `<MARKETING_VERSION> <CURRENT_PROJECT_VERSION>`。如需指定非默认工程、scheme 或目标平台，可使用环境变量 `RELEASE_PROJECT`、`RELEASE_SCHEME`、`RELEASE_DESTINATION`（未指定 `RELEASE_DESTINATION` 时，脚本会根据工程配置自动识别 `generic/platform=macOS` 或 `generic/platform=iOS Simulator`）。
2. 结合对话上下文与本次提交内容判断版本更新级别：
   - **大版本**（用户提及大版本、重大升级、Breaking 等）：`MAJOR + 1`（`X.0.0`）。
   - **小版本 / 补丁**（用户提及 bugfix、修复版、小版本、补丁，或本次改动仅包含问题修复）：`PATCH + 1`（`MAJOR.MINOR.(PATCH+1)`）。
   - **默认**（常规发版或包含新功能 / 优化且未另行指定）：`MINOR + 1`（`MAJOR.(MINOR+1).0`）。
   - **显式指定**：若用户直接指定了 `MAJOR.MINOR.PATCH`（及可选 `BUILD`），校验新版本号严格大于当前版本、Build 号为正整数后直接采用。
   - **无法判断时**：明确列出当前版本号和各级别候选版本号，直接询问用户选择，不要自行猜测。
3. Build 号默认省略，由 `<RELEASE_SCRIPT>` 自动在当前 Build 号基础上 `+1`；仅在用户明确要求指定时传入。

### 3. 确认更新记录终版

1. 将以下信息清晰展示给用户，等待用户确认：
   - 版本变更：`当前版本 -> 新版本号`（以及预计 Build 号、当天发布日期 `YYYY-MM-DD`）
   - 本次更新记录（包含按第 4 节确定的版本标题和完整无序列表）
2. 如果用户要求调整更新文案、增删条目、调整顺序或更改版本号/Build 号，按意见修改后**重新展示完整终版**，继续等待用户确认。
3. **硬性约束**：在收到用户明确回复「确认」或「继续」（或等效明确同意执行）之前，绝不修改更新记录文件，也不执行发版脚本。

### 4. 写入更新记录

用户确认后，将终版版本号（附带当天本地日期 `YYYY-MM-DD`）和更新记录写入各语言对应的文件（默认是仓库根目录的 `CHANGELOG.md`）：

- 版本号为二级标题，下方为无序列表。优先使用仓库发布流程要求的标题格式，否则沿用对应文件中最近一个版本区块的格式。例如，已有 `## [0.4.0] - 2026-10-06` 的文件，新版本标题也保留方括号：`## [1.2.0] - 2026-12-03`。新增语言文件可沿用同仓其他语言文件的版本标题格式；没有可参考的格式时，使用以下格式：
  ```markdown
  ## 1.2.0 - 2026-12-03

  - 新增……
  - 优化……
  - 修复……
  ```
- 文件处理规则：
  - 若文件不存在：创建新文件，默认 `CHANGELOG.md` 的首行一级标题固定为 `# CHANGELOG.md`，空一行后写入本次版本区块。
  - 若文件已存在：保留原标题和介绍，把新版本区块插在首个已有版本区块之前（没有已有版本区块时，追加在文件末尾），区块之间保留一个空行。
  - 若文件中已存在同一版本号的二级标题（不论是否带方括号，例如此前发版失败重跑），更新该区块并使用上面确定的标题格式，避免重复插入。

### 5. 运行发版脚本并创建提交与标签

1. 执行 `<RELEASE_SCRIPT>`，为每个必需的更新记录文件单独传入一次 `--include PATH`。仓库根目录下存在 `scripts/release-apple-validate.sh` 时，发版脚本会自动执行；仓库指定其他校验脚本时，通过 `--validate-with PATH` 添加。脚本在目标仓库根目录运行，接收解析后的版本号；校验失败时在修改工程和运行测试前停止。单文件示例：
   ```sh
   <RELEASE_SCRIPT> --include CHANGELOG.md <NEW_VERSION>
   ```
   若用户指定了 Build 号，则传入：
   ```sh
   <RELEASE_SCRIPT> --include CHANGELOG.md <NEW_VERSION> <BUILD>
   ```
2. 等待脚本执行完成。脚本会依次完成工作区校验、更新 Xcode 版本号、运行核心测试（存在 `Package.swift` 时）、按自动识别或指定的平台构建 `Release` 配置、提交工程文件与通过 `--include` 指定的更新记录文件，并创建本地附注标签 `release/v<NEW_VERSION>`。
3. **失败处理**：
   - 若脚本运行失败（如单测失败、编译失败、标签冲突或网络同步失败），清晰说明失败阶段与关键错误信息，并提示工程文件版本改动已由脚本自动回滚、更新记录文件的改动已保留。
   - **等待用户处理**，不要擅自跳过测试/构建、强行提交或手动打标签。
4. **成功汇报**：
   - 告知用户已创建的版本号、Build 号、本地 commit 及本地标签 `release/v<NEW_VERSION>`。
   - 提醒用户复核后手动推送，**除非用户明确要求，不要自动执行 `git push`**：
     ```sh
     git push origin HEAD
     git push origin release/v<NEW_VERSION>
     ```
