# 发布与升级验证

[更新记录](../CHANGELOG.md) · [贡献指南](../CONTRIBUTING.md)

## 本地准备

在`Scripts/package-app.sh`设置`VERSION`和单调递增的`BUILD_NUMBER`。同步更新中英文README、配置教程、隐私说明和截图。在`CHANGELOG.md`增加对应版本的二级标题，说明对旧数据和默认设置的影响。README中的下载入口指向最新公开版，发布前请保留源码版本说明。

在没有同名DMG的工作目录运行以下命令。打包脚本会保留既有同名镜像，重新验证时请先把旧产物归档。

```bash
python3 Scripts/check-project.py
PICWING_TEST_LANGUAGE=zh-Hans swift test
PICWING_TEST_LANGUAGE=en swift test --skip-build
./Scripts/package-app.sh --universal-dmg
./Scripts/verify-release.sh v0.5.0
```

最后一步只读挂载刚生成的DMG，检查Info.plist、架构、签名、实际装入的语言资源和两种语言的命令行帮助。它会在`dist/`生成同名`.dmg.sha256`文件、`release-notes.md`和`picwing.rb`。本地校验无需Git标签。单架构构建使用`./Scripts/package-app.sh`。

## 发布到GitHub

1. 合并已测试的提交，确认main的CI通过。准备与脚本一致的版本标签，例如`v0.5.0`，把标签指向已核对的提交。
2. 从GitHub Actions选择`Prepare draft release`，在main运行并填写已推送的标签。工作流要求标签指向main包含的提交。它会从标签重新构建，并核对远端提交未变。
3. 工作流通过[GitHub CLI](https://cli.github.com/manual/gh_release_create)创建草稿，附上DMG和校验文件。它不会覆盖已有Release。若中途失败，请先核对是否已有同名草稿及附件。
4. 下载草稿的两个附件，在同一目录运行`shasum -a 256 -c PicWing-v0.5.0-macOS-universal.dmg.sha256`，按实际版本替换文件名。校验和用于确认文件完整性。当前为临时签名，未经Apple公证。
5. 对照下面的验证范围，记录实际测试的系统、架构、图床和编辑器版本，再决定是否公开。发布后确认首页链接、下载文件与「通用与安全」中的版本一致。

## 0.5.0验证范围

| 环境 | 已完成或待验证 |
| --- | --- |
| Apple Silicon、macOS 27.2.1、Swift 6.4 | 中英文测试、上传与图床表单离屏截图、通用构建及镜像内资源检查 |
| macOS 15两种架构 | 已配置CI测试与打包。以对应提交的Actions结果为准 |
| Intel真机、最低支持系统macOS 14 | 待安装、首次启动、权限请求、开机启动和快捷键实测 |
| 0.3.0升级 | 自动化覆盖旧配置、旧缩略图和链接警告。仍需在独立账户安装旧DMG再升级，核对历史、图床、密钥和本地服务 |
| S3和GitHub | 测试覆盖请求、签名、公开读取和恢复。首版曾实测阿里云OSS。新版本仍需在专用测试桶与仓库验证写入、未登录读图和清理 |
| Typora和Obsidian | 已验证回环HTTP接口。请记录真实编辑器与插件版本，分别测试文件、粘贴和部分失败。参见[接入指南](picgo.md) |

依赖升级时请复查`Package.resolved`、Swift Markdown与cmark许可路径、Markdown回归测试和两种架构的构建结果。Dependabot按月检查Swift包及GitHub Actions。

## 后续分发

扩大分发前应准备Developer ID证书并完成[Apple公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。签名或装订公证票据后需要重新制作DMG，基于最终附件重新生成SHA-256。

`dist/picwing.rb`是用于自有Homebrew tap的[Cask草案](https://docs.brew.sh/Cask-Cookbook)。发布工作流会重新构建DMG，维护者本地生成的哈希可能不同。请以正式发布的附件为准，重新核对URL和SHA-256后再测试安装和升级。当前没有公开的Cask或后台自动更新。用户可以从「通用与安全→版本历史」查看新版本。
