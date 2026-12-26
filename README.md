# ONE提醒 1.2.1 · AI 语音提醒

ONE提醒是一款适用于 **Windows x64** 的桌面待办应用。事项和设置保存在本机。关掉主窗口后，应用可以留在系统托盘里继续提醒你。

- **智能提醒**　说出「明天下午三点提醒我开会」，Gemini 会直接从录音提取事项和时间，缺少信息时继续追问。打字也可以单独启用 AI。
- **快速记录**　普通模式下输入标题，按 `Enter` 保存。之后可以补充备注、选择分类或置顶事项。
- **安排提醒**　可设单次、每天或每周提醒。临时走不开，可以把这一次提醒往后推。
- **查看日程**　从「今天」开始安排当天的事，用「即将到期」查看未来 7 天的提醒。
- **查找记录**　按标题、备注或分类搜索，也能找到已完成的事项。

## 使用

### 安装与升级

1. 找到 Windows x64 压缩包，例如 `ONE提醒-1.2.1-windows-x64.zip`，右键单击并选择「全部解压缩」。
2. 打开解压后的文件夹，双击 `shike.exe` 启动，无需运行安装程序。
3. 如果想从桌面启动，请为 `shike.exe` 创建快捷方式。保留同目录的 `shike_ui.exe`、DLL 文件和 `data` 文件夹。

升级时，先右键单击任务栏通知区域里的「ONE提醒」图标，选择「退出」，再解压并启动新版。只关闭主窗口，旧版仍可能在后台运行。同一个 Windows 账户下，新版会沿用已有事项和设置。

### AI 智能提醒

1. 打开「全部事项」或某个分类，点击快速添加栏左侧的「AI」。也可从「设置」进入「配置 AI 服务」。
2. 填写中转服务地址、文字模型、语音模型和 API Key。两个模型共用同一个服务和密钥。打字使用兼容 OpenAI Chat Completions 的模型，语音默认使用 `DM Gemini-3.6-flash`。请填写中转提供的完整模型名称。升级后已有文字配置和密钥会继续生效。
3. 地址请带协议，例如 `https://example.com`，应用会补上 `/v1`。若填 `https://example.com/relay/v1`，文字使用 `/relay/v1/chat/completions`，语音使用 `/relay/v1beta/models/模型名:streamGenerateContent`。语音需要中转支持 Gemini 原生接口和音频输入。
4. 打开「打字时默认启用 AI」并保存。按钮亮起后输入「明天下午三点提醒我开会，记得带电脑」并按 `Enter`。应用会按电脑本地时间创建一条提醒，沿用当前分类。核对底部的事项和时间，如有误可点「撤销」。
5. 如果只说「明天提醒我开会」，在追问出现后补充「下午三点」即可。支持语音和打字回答。点「返回原文」可以重新编辑。说「帮我记一下买牛奶」会保存为普通待办。

每次输入一件事。可用「半小时后提醒我取快递」「每天早上八点提醒我吃药」「每周五 18:00 提醒我写周报」。暂不支持批量、每月或工作日重复，也不能通过 AI 修改或删除已有事项。

普通打字添加待办仅使用本机。使用 AI 时会发送本次输入、当次对话的前文和当前时间。请选用可信的 HTTPS 服务，远程 HTTP 会明文传输密钥、音频和事项内容。已保存的提醒离线也会生效。

### 使用麦克风

麦克风始终使用 Gemini，关闭打字 AI 也不影响语音。无需下载本地语音模型。首次录音前会说明接收方。即使使用本机中转，音频仍可能被转发给上游。确认后开始录音，说完点「结束录音」，或等 30 秒自动提交。点击右侧叉号取消录音可阻止上传。已经发送的音频无法撤回。

应用仅在内存中处理音频。识别失败时可点「重试」重发本次录音，或点击叉号放弃。失败时不会自动保存普通待办。若麦克风无法启动，请检查 Windows 默认输入设备及桌面应用的麦克风权限。

### 手动设置提醒

1. 点击右上角「新建事项」或按 `Ctrl + N`，输入标题，例如「提交周报」。
2. 打开「提醒」，选择下次提交的日期。点击时间框，用滚轮或鼠标点选小时和分钟，也可以直接输入。再把「单次」改为「每周」。
3. 点击「保存」或按 `Ctrl + Enter`。到点后，点击「完成本次」，应用会自动排好下一周的提醒。

如果只需提醒一次，保留「单次」即可。也可以直接点「10 分钟后」「1 小时后」或「明天 09:00」快速设定时间。

### 整理和查找事项

- 在「全部事项」或某个分类的快速添加栏里使用普通模式，写下标题，按 `Enter` 保存。在分类里添加的事项会自动归入该分类。
- 点击事项可修改内容，点击左侧圆圈可标记完成。点错时可点击「撤销」，也可以在「已完成」中恢复单次事项。
- 点击「我的分类」旁的加号新建分类。删除分类会保留其中的事项。
- 点击列表右上方的排序菜单，可按提醒时间、创建时间或事项名称排列待办。置顶的待办优先显示。
- 按 `Ctrl + K` 或 `Ctrl + F` 搜索标题、备注和分类名称，结果包含已完成的事项。在搜索框里按 `Esc` 清空搜索。

「今天」包含今天已过提醒时间的待办。「即将到期」从当前时刻算起，只显示未来 7 天的待办提醒。要找昨天漏掉的事或没有提醒时间的待办，请打开「全部事项」。

### 收到提醒后

提醒会在主屏幕中央单独弹出，保持置顶，直到你处理。主窗口会保持原状，你可以继续在原来的窗口打字。多条提醒会依次显示。

- 已经办好了，单次事项点「完成」，重复事项点「完成本次」。
- 想稍后处理，点「10 分钟后提醒」。例如，每天 09:00 的提醒今天延后到 09:10，完成本次后，明天仍在 09:00 提醒。
- 只想关掉弹窗，点弹窗右上角的关闭按钮。事项仍在待办中，重新打开主窗口不会重复弹出这次提醒。

在左下角「设置」中可以开关提醒声音，修改「稍后提醒间隔」（默认 10 分钟），或将外观切换为「跟随系统」「浅色」「深色」。修改后点击「保存」。

### 关闭窗口后还会提醒吗？

系统托盘可用时，关闭主窗口后仍会提醒。若有未保存的编辑，应用会先请你确认。已经弹出的提醒窗会继续显示。点击托盘图标可以重新打开清单，右键菜单还可以直接新建事项。

- 选择托盘菜单里的「退出」或「设置」里的「退出应用」后，后台提醒会停止。下次启动时，仍未处理的过期提醒会补弹。
- 电脑睡眠期间，应用不会唤醒电脑。电脑恢复运行后会检查错过的提醒。
- 如果「设置」提示系统托盘不可用，或出现「后台提醒同步失败」提示，请保持主窗口打开。

### 备份与迁移

事项、分类和常规设置保存在 `%LOCALAPPDATA%\Shike\notes.json`。在「设置」中可以查看并复制实际文件路径。保存时，应用会将上一份有效数据保留为 `notes.json.bak`。AI 服务配置保存在本机当前用户的 Windows 凭据管理器中，不随清单迁移。换电脑后需要重新配置，点「清除配置」并确认即可删除本机凭据。

1. 从托盘退出应用，按 `Win + R`，输入 `%LOCALAPPDATA%\Shike` 并按回车。
2. 将整个 `Shike` 文件夹复制到备份位置。
3. 换电脑时，先在新电脑上退出应用。若已有数据，请先单独备份，复制文件不会合并两份清单。将备份的 `Shike` 文件夹复制到新电脑的 `%LOCALAPPDATA%` 下，再启动应用核对清单。

## 开发者说明

<details>
<summary>展开查看本地开发、测试、打包和代码结构</summary>

### 本地开发

验证环境为 Flutter 3.50.4、Dart 3.14.4 和 Visual Studio 的 Windows C++ 桌面工具链。

录音使用 Windows 自带的 WinMM。构建和运行均无需下载本地推理库或语音模型。

调试前先从托盘退出已运行的版本，避免单实例机制唤起旧窗口。在项目根目录运行以下命令。

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

### 打包 Windows x64 发布版

```powershell
.\build_release.ps1 -NoOpen
```

[打包脚本](build_release.ps1) 会执行 `flutter build windows --release`，收集程序、资源及 VC++ 运行库，在 `dist\` 下生成可运行的文件夹和 ZIP。同名产物已存在时，新包名会追加时间戳。省略 `-NoOpen` 可在完成后用资源管理器定位 ZIP。

版本号取自 [pubspec.yaml](pubspec.yaml)。发布包里的 `使用说明.txt` 取自本文的「使用」章节，编辑时请保留该二级标题，并确保这一节单独阅读时也能看懂。

### 原生测试

在 Visual Studio 的 x64 开发人员 PowerShell 中还可以运行原生测试。

```powershell
New-Item -ItemType Directory -Force build | Out-Null
cl /std:c++17 /utf-8 /EHsc /Fo:build\ /Fe:build\reminder_schedule_test.exe test\reminder_schedule_test.cpp windows\runner\reminder_schedule.cpp
.\build\reminder_schedule_test.exe
cl /std:c++17 /utf-8 /EHsc /Fo:build\ /Fe:build\alarm_codec_test.exe test\alarm_codec_test.cpp
.\build\alarm_codec_test.exe
cl /std:c++17 /utf-8 /EHsc /Iwindows\flutter\ephemeral\cpp_client_wrapper\include /Fo:build\ /Fe:build\ai_credentials_test.exe test\ai_credentials_test.cpp
.\build\ai_credentials_test.exe
```

### 代码结构

- `lib/main.dart` 负责应用入口、窗口内交互和持久化操作。
- `lib/smart_input.dart` 管理输入、录音状态和追问。`lib/recognition.dart` 调用中转服务并校验识别结果。`lib/ai_settings.dart` 和 `windows/runner/ai_credentials.h` 管理独立的服务配置。
- `windows/runner/speech.cpp` 通过 WinMM 录制单声道 PCM，`lib/speech.dart` 检查音量并封装 WAV，`lib/gemini_audio.dart` 发送录音并解析 Gemini 的响应。
- `lib/notes.dart`、`lib/agenda.dart`、`lib/reminders.dart` 负责本地文件、周期计算、视图筛选与提醒队列。
- `lib/sidebar.dart`、`lib/list_view.dart`、`lib/art.dart`、`lib/editor.dart`、`lib/preferences.dart` 提供清单、图形、编辑器和偏好设置。
- `windows/runner/tray_host.cpp` 是 shike.exe 的入口，负责单实例、托盘和界面进程的启停。`reminder_schedule.cpp` 负责到期判断、重复周期和时间变化。没有待提醒事项时不轮询。
- `windows/runner/main.cpp` 和 `flutter_window.cpp` 位于 shike_ui.exe，使用 `shike/desktop` 与 Dart 通信。主窗口只在启动及保存后同步计划，系统时间变化时重读计划。
- 托盘和主窗口通过 Windows 消息传递事项 ID、到期时间、原定时间和周期。只有主窗口进程读写清单，托盘不另存一份提醒文件。
- `windows/runner/reminder_window.cpp` 使用 `shike_ui.exe` 的独立进程显示提醒。它接收当前事项并返回操作，一批提醒处理完后退出。
- `test/` 覆盖数据恢复、提醒队列、日程筛选、编辑器与主窗口交互。

</details>
