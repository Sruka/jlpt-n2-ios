# JLPT N2 每日练习（iOS 版）

「JLPT N2 每日练习」网页练习空间的 iOS 版本。每天 10 道题（5+5，约 15 分钟），
是常态化练习，不设考试日期、不倒计时。

- **今日**：今日卡片（日期、题数、类别、进度）、连续/累计天数、总正确率、
  各类别 A–F 正确率、历史记录。
- **练习**：一次一题，点选项即作答并锁定，答对/答错即时反馈，附中文解析；
  进入时自动跳到第一道未作答的题，离开自动保存进度。
- **结果**：答对 X / 10 题与正确率，全对显示「全对，漂亮。」；下方是错题回顾。
- **错题**：所有答错过的题，最新在前，点开看完整卡片。
- **高亮 / 划线 / 查词**：双击文章或题干选中文字，可加黄色高亮或红色划线，
  也可以点「Moji辞書」在 Moji辞書 App 里打开选中的词（未安装时用 Safari 打开 Moji 网页版）；
  点一下已标记的文字可以改样式或取消。标记保存在本机，各处回顾时都会显示。
- **数据只存本机**：答题记录与标记用 SwiftData 存放在设备上，不上云。

## 题库：远程更新，不用重装

**不需要买云服务器。** 题库就是仓库里的一个文件：

```
Questions/questions.json
```

- **新增题目**：直接在仓库里更新 `Questions/questions.json`（保持原有结构：
  顶层 `meta` + `questions` 数组，每题有 `id` / `group` / `options` /
  `correctIndex` 等字段），提交到 `main` 分支即可。
- **App 自动取到**：App 启动时（有网时）在后台拉取这个文件，校验结构通过后
  缓存到本机并用新题库出题；如果拉取时首页已经渲染完，题库更新后今日题集
  会自动刷新。不用重装 App，也不用重新打包。
- **离线兜底**：拉取失败或没网时，先用上次缓存的远程题库（如果有），再没有就
  用 App 内置的题库（打包时一并带进去的 `Questions/questions.json`）。
  整个过程静默进行，不阻塞界面、不弹失败提示。
- **轮换不变**：按 `setDate` 分组，基准日 2026-11-08，
  今日套数下标 = 距基准日天数 mod 当前题库套数。远程题库以后套数变多时，
  按新套数取模即可，旧题的答题记录与标记按题号保留。

### 改远程题库地址

远程地址只有一个地方定义，改一处即可：

`JLPTN2Practice/Config.swift` → `AppConfig.remoteQuestionsURLString`

```swift
static let remoteQuestionsURLString =
    "https://raw.githubusercontent.com/runatsu/jlpt-n2-ios/main/Questions/questions.json"
```

仓库名以最终创建的为准：如果仓库名或分支名变了，把上面这行里的
`runatsu/jlpt-n2-ios` / `main` 换成实际值即可。
注意：GitHub raw 直链要求仓库是公开的（或该文件可公开访问），否则 App 拉不到。

## 从源码构建（GitHub Actions，无需 Mac）

### 1. 创建仓库并推送

```bash
# 在 GitHub 新建一个空仓库（建议名 jlpt-n2-ios，公开仓库，以便 App 拉取题库）
git init
git add .
git commit -m "JLPT N2 每日练习 iOS App"
git branch -M main
git remote add origin https://github.com/runatsu/jlpt-n2-ios.git
git push -u origin main
```

如果仓库名不是 `jlpt-n2-ios`，先按上面「改远程题库地址」一节改好
`Config.swift` 里的 URL 再推送。

### 2. 触发构建

- 推送到 `main` 分支会自动触发；
- 或在仓库页面点 **Actions → Build unsigned IPA → Run workflow** 手动触发。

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

## 本地开发

- Xcode 26+，iOS 26.0+，Swift 5。
- 打开 `JLPTN2Practice.xcodeproj`，选 `JLPTN2Practice` scheme，
  用真机或模拟器运行即可。
- 零外部依赖，没有 SPM 包。

## 工程结构

```
JLPTN2Practice.xcodeproj/      Xcode 工程（scheme：JLPTN2Practice）
JLPTN2Practice/
  JLPTN2PracticeApp.swift      入口（SwiftData 容器）
  Config.swift                 远程题库 URL、轮换基准日等常量（只改这里）
  Info.plist                   Bundle ID / 显示名等
  Assets.xcassets/             App 图标、主题色
  Models/
    Question.swift             题库数据模型、类别 A–F
    BankStore.swift            题库加载：内置 → 缓存 → 远程拉取 + 校验
    Persistence.swift          SwiftData 模型（答题记录、标记）与统计
  Views/
    ContentView.swift          TabView（今日 / 错题）
    HomeView.swift             今日卡片、统计、历史记录
    PracticeView.swift         练习页（一次一题）
    QuestionCardView.swift     题目卡片（文章、题干、选项、解析）
    ResultsView.swift          结果页与错题回顾
    HistoryView.swift          历史详情（整套只读回顾）
    MistakesView.swift         错题列表与详情
    MarkableTextView.swift     UITextView 原生选词 + 高亮/划线工具栏
Questions/
  questions.json               内置题库（270 题，27 套），同时也是远程题库的源文件
.github/workflows/build-ipa.yml  GitHub Actions：构建未签名 IPA
```

- Bundle ID：`com.runatsu.jlpt-n2-practice`
- 显示名：`JLPT N2 每日练习`
- Deployment target：iOS 26.0
