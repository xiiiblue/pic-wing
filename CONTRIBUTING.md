# 参与PicWing开发

欢迎改进教程、校对翻译、复现问题或贡献代码。先在[Issues](https://github.com/xiiiblue/pic-wing/issues)搜索已有讨论。安全问题请走[私密报告入口](SECURITY.md)。参与讨论前请阅读[社区行为准则](CODE_OF_CONDUCT.md)。

Contributions in English and Chinese are welcome. Use the commands below to build and test on macOS. Start with `--demo` for simulated uploads. Please keep credentials, real uploads, personal paths and private images out of reports and tests.

## 第一次运行

准备macOS 14或更新版本、Xcode及macOS SDK。项目声明Swift工具版本5.9。首次构建要获取Swift Markdown等锁定依赖。提交代码时建议克隆自己的Fork。

```bash
git clone https://github.com/xiiiblue/pic-wing.git
cd pic-wing
swift test
swift build --target PicWingApp
swift run PicWing --demo
```

点击菜单栏的翅膀，用预置的图标试一次剪贴板上传。检查本批结果、切换复制格式、从历史移除记录。退出应用再启动，演示记录应为空。自动化测试只需要本机临时目录、模拟图床和回环网络。

| 启动方式 | 数据与剪贴板 | 适用场景 |
| --- | --- | --- |
| `swift run PicWing --demo` | 临时数据、模拟图床和独立剪贴板。正常退出清理历史及Markdown副本 | 无需账号体验上传。不会下载网络图片 |
| `swift run PicWing` | 数据存于`~/Library/Application Support/PicWing-Development/`，钥匙串服务为`com.picwing.credentials.development`。使用独立剪贴板，禁用全局快捷键 | 开发调试。配置真实图床后会真实上传，本地服务默认关闭 |
| `swift run PicWing --system-clipboard` | 仍用开发数据，允许读取或写入系统剪贴板，并可启用快捷键 | 测试截图、快捷键或向编辑器粘贴令牌 |
| `./Scripts/package-app.sh`后运行`dist/PicWing.app` | 正式版配置、历史、钥匙串和剪贴板 | 发布前验收。建议用独立的macOS测试账户 |

编辑器测试请使用独立端口，不要与日常版共用快捷键或端口。开发版不启用开机启动。打包应用也可以通过`dist/PicWing.app/Contents/MacOS/PicWing --demo`在模拟模式启动。

## 选择第一项贡献

- **新教程**　用空白表单、假域名和示例图片，写清写入、读图、复制与清理步骤。更新对应语言的README入口。不要把配置、私人链接和真实账号放进截图。
- **界面**　`Sources/PicWingApp/Views`放SwiftUI视图，`StatusBarController.swift`管理菜单栏交互。检查深色、浅色、长图床名、1张和100张图片，以及最小设置窗口。
- **新增图床**　阅读`Sources/PicWingCore/Storage/StorageProvider.swift`，分别实现连接、写入和匿名公开链接检查。漏实现最后一项会把链接标为待检查。模拟写入成功、公开读取失败和复查成功，确认不会重复写入。可参考`StorageProviderTests`与`UploadServiceTests`。
- **上传与恢复**　`PicWingCore/Upload`负责图片处理、上传及链接检查，`PicWingApp/Services/UploadSession.swift`连接界面、历史和PicGo。应同时验证成功、部分失败、取消与重试。
- **凭据和配置**　配置只保存账户引用。生产密钥由`KeychainStore`管理。测试中使用内存替身和运行时生成的值，参考`DevelopmentTests`。S3签名继续使用现有CryptoKit实现。
- **兼容性**　PicWingCore仍在0.x阶段。新增持久化字段要给旧数据提供默认值，接口新增字段尽量可选。若改变现有行为或公开API，请在更新记录中交代迁移办法。

## 修改翻译

1. Swift代码通过`L("中文原文")`取值，动态内容用`L("复制为%@", format.displayName)`。保留用户命名、对象路径、模板占位符、响应字段与原因码。
2. 同步编辑`Sources/PicWingCore/Resources/{zh-Hans,en}.lproj/Localizable.strings`。键使用中文原文，英文可用`%2$@`和`%1$@`调整次序。单数、复数分别检查。
3. 运行以下检查。`PICWING_TEST_LANGUAGE`只影响Debug构建。开发版切换语言前先退出上一次启动的进程。

```bash
python3 Scripts/check-project.py
PICWING_TEST_LANGUAGE=zh-Hans swift test
PICWING_TEST_LANGUAGE=en swift test --skip-build
PICWING_TEST_LANGUAGE=en swift run PicWing --demo
```

## 提交前

一个PR聚焦一件事，说明复现方式、变化、测试结果和未验证的环境。改文档请检查链接。改源码请运行`swift test`。涉及资源、图标或打包时还需运行`./Scripts/package-app.sh`。更多步骤见[发布验证清单](docs/release.md)。
