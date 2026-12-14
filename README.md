# 闪记 (FlashLedger) — 个人极简离线智能 iOS 记账软件

专为个人自用打造的纯原生 `SwiftUI + SwiftData + Vision + AppIntents` 记账工具：
- **支付页截屏无感快记**：付款后轻敲手机背面两下 / 按操作按钮，纯离线 0.2 秒识别**微信、支付宝、美团/拼多多/京东/淘宝、Apple Pay**主实付金额（利用字高权重自动过滤底部红包与满减广告），屏幕顶部弹出悬浮卡片点一下即入账。
- **一句话自然语言快记**：支持如 `早饭豆浆油条 8.5`、`打车 68块5`、`发工资 +12000`，离线拆解金额、分类与备注。
- **3 秒算式数字键盘**：一级扁平分类点一次即选中，内置 `+` / `-` 算式合并计算，支持开启「启动 App 自动弹键盘」。
- **本地自学习词库**：改过一次某家店的分类后永久记住，越用越准，全程**零联网、免 API Key**。
- **沙盒外自动防丢备份**：无需 `$99` 付费开发者账号的 CloudKit 权限，绑定系统「文件 → iCloud 云盘」文件夹后每次记账自动静默更新 `flashledger_backup.json` 与 Excel 可读的 `flashledger_transactions.csv`，自签重装一键无损恢复。

---

## 一、从当前 Windows 打包安装到 iPhone（免折腾老 Mac）

工程已内置 [build-ipa.yml](./.github/workflows/build-ipa.yml) 云端自动打包配置：

1. **推送到 GitHub 私有仓库**
   在当前项目目录打开终端执行：
   ```powershell
   git init
   git add .
   git commit -m "feat: initial FlashLedger iOS app"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<你的私有仓库名>.git
   git push -u origin main
   ```
2. **下载云端编译好的 `.ipa`**
   - 推送后打开 GitHub 仓库的 **Actions** 标签页，等待 `Build Unsigned IPA for SideStore` 变绿（约 1~2 分钟）。
   - 点进该次运行记录，在底部 **Artifacts** 下载 `FlashLedger-Unsigned-IPA`（解压得到 `FlashLedger.ipa`）。
3. **导入手机 SideStore 安装**
   - 将 `FlashLedger.ipa` 发到 iPhone（隔空投送、iCloud 云盘或微信文件传输助手保存到「文件」）。
   - 打开手机上的 **SideStore**，点击 `+` 选择 `FlashLedger.ipa` 即可自动签名安装，并由 SideStore 每 7 天后台自动续签。

> 如果后续也想在 Mac 本地用 Xcode 打开调试，只需在 Mac 终端项目根目录运行 `brew install xcodegen && xcodegen generate`，即可生成标准 `FlashLedger.xcodeproj`。

---

## 二、首次装机必做 2 步配置（共 2 分钟）

1. **绑定 iCloud 云盘自动备份目录（防丢双保险）**
   - 打开「闪记 → 设置 → 绑定『文件 / iCloud 云盘』备份文件夹」。
   - 在弹出的系统文件选择器中，进入 `iCloud 云盘`，新建一个 `FlashLedgerBackup` 文件夹并点右上角「打开」即可。
2. **绑定「轻敲背面 / 操作按钮」截屏快记**
   - 打开 iPhone 自带「快捷指令」App → 右上角 `+` 新建指令：
     1. 添加系统动作：**截屏**
     2. 添加「闪记」动作：**识别支付截图记账**（输入自动连上「截屏」）
   - 进入系统「设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下」（或「设置 → 操作按钮 → 快捷指令」），选中刚刚创建的快捷指令即可！
