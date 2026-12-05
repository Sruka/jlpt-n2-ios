# JLPT N2 每日练习（iOS 版）

「JLPT N2 每日练习」网页练习空间的 iOS 版本。每天 10 道题（5+5，约 15 分钟），
是常态化练习，不设考试日期、不倒计时。

- **今日**：今日卡片（日期、题数、类别、进度）、连续/累计天数、总正确率、
  各类别 A–F 正确率、历史记录。
- **练习**：一次一题，点选项即作答并锁定，答对/答错即时反馈，附中文解析；
  进入时自动跳到第一道未作答的题，离开自动保存进度。
- **结果**：百分制估分（见下）与答对 X / 10 题、正确率，全对显示「全对，漂亮。」；下方是错题回顾。
- **估分**：练完显示百分制估分，参考 JLPT 的换算思路——难题分值高、易题分值低。
  每道题在题库里自带难度系数 `difficulty`（1.0–2.0，见 `scripts/assign_difficulty.py`），
  估分 = 答对题目的系数之和 / 全部题目的系数之和 × 100。仅供参考，不是 JLPT 官方分数。
- **错题**：所有答错过的题，最新在前，点开看完整卡片。
- **高亮 / 划线 / 查词**：双击文章或题干选中文字，可加黄色高亮或红色划线，
  也可以点「Moji辞書」在 Moji辞書 App 里打开选中的词（未安装时用 Safari 打开 Moji 网页版）；
  点一下已标记的文字可以改样式或取消。标记保存在本机，各处回顾时都会显示。
- **数据只存本机**：答题记录与标记用 SwiftData 存放在设备上，不上云。
- **备份**：今日页右上角菜单可导出 / 导入备份（JSON 文件），卸载重装、
  换手机时用导入恢复；导入只补缺失的记录，不覆盖本机已有数据。

## 题库：远程更新，不用重装

**不需要买云服务器。** 题库按周拆成一个个小文件，放在仓库里：

```
Questions/
  manifest.json                  # 清单，列出各周文件
  2026/11/week-2026-11-09.json   # 一周一个文件（周一至周日）
  ...
```

- **新增题目**：把 10 道题追加到**当周文件**（保持原有结构：顶层 `meta` +
  `questions` 数组，每题有 `id` / `group` / `options` / `correctIndex` 等字段），
  先跑 `python3 scripts/assign_difficulty.py <当周文件>` 加难度系数，
  再跑 `python3 scripts/validate_questions.py` 校验，提交到 `main` 分支即可。
  新一周开始时新建一个周文件，并把它的相对路径追加到 `manifest.json` 的 `files` 末尾。
- **App 自动取到**：App 启动、以及回到前台时（距上次尝试满 6 小时才再拉）
  在后台先拉 `manifest.json`，再并行拉各周文件合并，校验结构通过且套数不少于
  当前题库时才缓存到本机并用新题库出题；如果拉取时首页已经渲染完，题库更新后
  今日题集会自动刷新。拉取有 10 秒超时，GitHub raw 直链不通时自动试 jsDelivr 镜像。
  不用重装 App，也不用重新打包。**我的页还有个「立即同步」按钮**，点一下马上拉，
  不用等 6 小时。
- **离线兜底**：拉取失败或没网时，先用上次缓存的远程题库（如果有），再没有就
  用 App 内置的题库（打包时一并带进去的 `Questions/` 文件夹）。
  整个过程静默进行，不阻塞界面、不弹失败提示。
- **今日选套**：按日期选——优先当天日期的套；当天没有新题时，补做日期早于
  今天、且还没做完的最早一套；都没有时今日页会提示「今天没有新题」并可去
  复习错题。日历里没做完的套点开可直接补做。
- **校验**：拉取到的题库要过 `BankValidator` 检查（题号唯一、每套 10 题、
  答案文本与选项一致等），不通过不应用；推送前请先跑
  `python3 scripts/validate_questions.py`，详见 `docs/questions-schema.md`。

### 改远程题库地址

远程地址只有一个地方定义，改一处即可：

`JLPTN2Practice/Config.swift` → `AppConfig.remoteManifestURLStrings`
（按序尝试的 manifest 地址数组：第 1 个是 GitHub raw 直链，第 2 个是 jsDelivr 镜像）

```swift
static let remoteManifestURLStrings = [
    "https://raw.githubusercontent.com/Sruka/jlpt-n2-ios/main/Questions/manifest.json",
    "https://cdn.jsdelivr.net/gh/Sruka/jlpt-n2-ios@main/Questions/manifest.json",
]
```

仓库名以最终创建的为准：如果仓库名或分支名变了，把上面这行里的
`Sruka/jlpt-n2-ios` / `main` 换成实际值即可。
注意：GitHub raw 直链要求仓库是公开的（或该文件可公开访问），否则 App 拉不到。

## 从源码构建（GitHub Actions，无需 Mac）

### 1. 创建仓库并推送

```bash
# 在 GitHub 新建一个空仓库（建议名 jlpt-n2-ios，公开仓库，以便 App 拉取题库）
git init
git add .
git commit -m "JLPT N2 每日练习 iOS App"
git branch -M main
git remote add origin https://github.com/Sruka/jlpt-n2-ios.git
git push -u origin main
```

如果仓库名不是 `jlpt-n2-ios`，先按上面「改远程题库地址」一节改好
`Config.swift` 里的 URL 再推送。

### 2. 触发构建

在仓库页面点 **Actions → Build unsigned IPA → Run workflow** 手动触发。
推送代码到 `main` 分支不会自动构建（push 触发已暂停）。

构建在 `macos-26` runner 上用当前 Xcode 编译 Release 版，
不签名（`CODE_SIGNING_ALLOWED=NO`，不需要开发者账号和证书）。

### 3. 下载 IPA

构建完成后，在那次 Workflow run 的页面底部 **Artifacts** 里下载
`jlpt-n2-practice-unsigned-ipa`，解压得到 `JLPTN2Practice-unsigned.ipa`。

## 安装到 iPhone（SideStore 重签名）

IPA 是未签名的，需要用自己的免费 Apple ID 重签名后安装：

1. 手机上装好 [SideStore](https://sidestore.io/)（需先用电脑端 AltServer
   或 SideServer 配对一次，具体步骤见 SideStore 官网）。
2. 把 `JLPTN2Practice-unsigned.ipa` 传到手机（隔空投送 / 文件 App 均可）。
3. 在 SideStore 里打开这个 IPA，用自己的 Apple ID 签名并安装。
   免费 Apple ID 的签名有效期为 7 天，到期前在 SideStore 里刷新即可；
   App 的答题记录与标记保存在本机，刷新签名不会丢失。

## 备份与恢复

今日页右上角菜单 → **导出备份**：把全部答题记录与标记存成一个 JSON 文件
（默认文件名 `JLPT-N2-备份-YYYY-MM-DD.json`），用文件 App / 隔空投送等
方式自己保存好。**导入备份**：选之前导出的 JSON 文件导入；导入只补
缺失的记录，不会覆盖本机已有的数据；文件损坏或格式不对时会弹提示。

免费 Apple ID + SideStore 重签：刷新签名不会丢数据，但卸载重装、换手机
会丢全部本机记录，记得定期导出一份。

## 本地开发

- Xcode 26+，iOS 26.0+，Swift 5。
- 打开 `JLPTN2Practice.xcodeproj`，选 `JLPTN2Practice` scheme，
  用真机或模拟器运行即可。
- 零外部依赖，没有 SPM 包。
- **改 SwiftData 模型之前**：先加 `VersionedSchema` + `SchemaMigrationPlan`
  （目前容器创建失败会直接崩溃）；新增的可选字段可走轻量迁移。
- 单元测试在 `Tests/JLPTN2PracticeTests.swift`，工程里还没有测试 target，
  需在 Xcode 里新建 Unit Testing Bundle target 后再把该文件加进去。

## 题库来源

`Questions/` 里各周文件中的题目是为本 App 编写的原创练习题，
不是官方真题或教材原文。代码用 MIT 协议开源（见 `LICENSE`），
题库内容不在该协议范围内，如需转载或商用请先联系作者。

## 工程结构

```
JLPTN2Practice.xcodeproj/      Xcode 工程（scheme：JLPTN2Practice）
JLPTN2Practice/
  JLPTN2PracticeApp.swift      入口（SwiftData 容器、前台刷新）
  Config.swift                 远程题库 URL（多源）、日期格式等常量（只改这里）
  Info.plist                   Bundle ID / 显示名等
  Assets.xcassets/             App 图标、主题色
  Models/
    Question.swift             题库数据模型、类别 A–F
    BankStore.swift            题库加载：内置 → 缓存 → 远程拉取 + 校验 + 断路器
    Persistence.swift          SwiftData 模型（答题记录、标记）与统计、备份导出/导入
  Views/
    ContentView.swift          TabView（今日 / 错题）
    HomeView.swift             今日卡片、统计、日历打卡、备份菜单
    PracticeView.swift         练习页（一次一题）
    QuestionCardView.swift     题目卡片（文章、题干、选项、解析）
    ResultsView.swift          结果页与错题回顾
    HistoryView.swift          历史详情（整套只读回顾）
    CalendarHistoryView.swift  日历打卡（哪天做了、哪天没做）
    ProfileView.swift          我的页（手动同步题库、版本）
    MistakesView.swift         错题列表与详情
    MarkableTextView.swift     UITextView 原生选词 + 高亮/划线工具栏
Questions/
  manifest.json                题库清单（各周文件的相对路径）
  2026/11/week-2026-11-09.json  一周一个文件（周一至周日），按年/月分文件夹
scripts/
  validate_questions.py        题库校验脚本（推送前跑一遍）
  assign_difficulty.py         给当周文件每道题加难度系数
  split_questions_by_week.py   单文件题库按周拆分（一次性迁移脚本）
docs/
  questions-schema.md          周文件与 manifest 的字段与校验规则
.github/workflows/
  build-ipa.yml                GitHub Actions：构建未签名 IPA（仅手动触发）
  validate-questions.yml       GitHub Actions：题库变动时自动校验
Tests/
  JLPTN2PracticeTests.swift    单元测试（需另建测试 target，见上）
LICENSE                        代码 MIT 协议（题库内容不在此协议内）
```

- Bundle ID：`com.runatsu.jlpt-n2-practice`
- 显示名：`JLPT N2 每日练习`
- Deployment target：iOS 26.0
