# 伴读 · Kindle Reading Companion

一个 macOS 上的 Kindle 阅读 AI 伴侣。它通过 macOS 辅助功能（Accessibility）读取 Kindle 当前可见页的文字，并用 DeepSeek（或任意 OpenAI 兼容接口）提供解释、翻译、词汇搭配、总结、主题提炼和自由提问。

界面会智能跟随 Kindle 窗口：

- **收起时**：右侧显示一个小圆标（支持按住上下拖动位置；全屏时自动移至右下角避开翻页按钮）。
- **展开后**：面板显示在 Kindle 右侧，顶部和底部与 Kindle 窗口对齐。
- **全屏/宽屏自动贴边抽屉**：当 Kindle 全屏或双栏铺满屏幕时，鼠标移回书页阅读或点击书页会自动将伴读面板贴边隐藏到屏幕最右侧边缘，鼠标移至屏幕右边缘即刻自动滑出。
- **120Hz 零延迟同步跟随**：拖动 Kindle 窗口时同步锁定硬件光标，无滞后感。
- **状态同步**：最小化、隐藏、切换到其他应用或退出 Kindle 时，伴读悬浮图标和面板会自动一起隐藏，切回或恢复 Kindle 后自动恢复。

## 功能

- 自动读取 Kindle 当前页，翻页后自动更新
- 记住本次阅读最近翻过的 8 页，支持跨页追问
- **一键动作**：解释 / 翻译 / 词汇搭配（音标·变体·短语） / 总结 / 主题提炼
- **查词与自由提问**：在输入框直接输入英文单词/短语即可获得词典级五要素解析卡片，输入中文或句子则基于当前页自由提问
- **自动保存与导出读书笔记**：每次问答自动保存在本地 `~/Documents/KindleCompanionNotes`，支持一键导出 Markdown 读书笔记
- DeepSeek 流式输出（支持切换模型与开启深度思考）
- API Key 安全保存在本机 macOS Keychain（钥匙串）中
- 黑白灰基底 + 墨绿色点缀，自动适配浅色/深色外观

## 构建与安装

需要 macOS 14+ 和 Xcode Command Line Tools。

```bash
./scripts/build-app.sh
./scripts/install-app.sh
open ~/Applications/伴读.app
```

## 首次使用

1. 打开 Kindle，进入一本书的阅读页。
2. 把 Kindle 切到前台，右侧会出现一个绿色小圆标（也可以点击顶部菜单栏的「伴读」图标）。
3. 点击圆标打开面板，点击右上角齿轮 `⚙️` 进入设置。
4. 填入你自己的 DeepSeek API Key 并保存（Key 仅保存在你本机的 macOS Keychain 中）。
5. macOS 首次运行会请求「辅助功能」权限：
   **系统设置 → 隐私与安全性 → 辅助功能 → 开启「伴读」**。

## DeepSeek 配置

默认使用官方 OpenAI 兼容接口：

```text
Base URL: https://api.deepseek.com
Endpoint: /chat/completions
模型: deepseek-flash（默认）/ deepseek-v4-pro
```

设置中可以切换模型、自定义兼容的 API Base URL，或开启「深度思考」。

## 数据与隐私

- **只需要「辅助功能」一项权限**，仅读取 Kindle 窗口中**当前可见页**的文字，不接触 Kindle 书籍文件，也不绕过 DRM。
- 只有在点击动作或发送问题时，才会把当前页、最近翻过的页面（最多 8 页）和你的问题发给你配置的 API 接口。
- API Key 仅保存在本机 macOS Keychain 中，代码不包含任何密钥或远端服务。
