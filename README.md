# <img src="docs/images/picwing.png" width="52" align="absmiddle" alt=""> PicWing

[English](README.en.md) · [安装包](https://github.com/xiiiblue/pic-wing/releases/latest) · [更新记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md)

PicWing是一款原生macOS菜单栏图床工具。将截图、图片文件或Markdown里的图片上传到自己的S3兼容存储或GitHub仓库，复制Markdown、HTML或URL。无需注册PicWing账号。

**[PicWing 0.5.0](https://github.com/xiiiblue/pic-wing/releases/tag/v0.5.0)**　支持macOS 14及更新版本，提供Apple Silicon与Intel通用安装包。使用0.3.0时请看[对应版本的使用说明](https://github.com/xiiiblue/pic-wing/blob/v0.3.0/README.md)，其中没有新版的英文界面或Markdown转换。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/upload-panel-dark.jpg">
  <img src="docs/images/upload-panel.jpg" alt="PicWing菜单栏上传面板，展示选图、剪贴板、复制格式和最近上传记录" width="444">
</picture>

## 第一次上传

1. 在macOS 14或更新版本上下载通用DMG，打开后把PicWing拖到「应用程序」。支持Apple Silicon和Intel。当前构建使用临时签名，未经Apple公证。遇到安全提示时参阅[Apple关于打开下载应用的说明](https://support.apple.com/zh-cn/102445)。
2. 点菜单栏的翅膀，选择「添加图床」。按[Cloudflare R2](docs/r2.md)、[GitHub仓库](docs/github.md)或[其他S3兼容存储](docs/s3.md)的步骤，配置一个适合放公开图片的位置。
3. 点「上传测试图并验证」。确认写入和公开读取都成功后，先复制测试路径，再保存配置。测试图会留在图床中，清理方法见[上传排错](docs/help.md)。
4. 在面板选择复制格式，再拖入一张不含私人信息的图片。用未登录的浏览器打开链接，确认读者也能看到图片。

0.5.0支持简体中文和英文，跟随macOS语言偏好。安装后可在「系统设置→通用→语言与地区→应用程序」为PicWing指定语言，退出并重新启动后生效。

## 常用操作

| 我想做什么 | 去哪里 |
| --- | --- |
| 上传截图、批量复制 | 拖到菜单栏或面板，或按`⌘⇧U`上传剪贴板里的全部图片。想先核对文件名，请打开面板查看清单 |
| 转存Markdown里的图片 | 点「转换Markdown…」，预览并选择要处理的图片，另存副本。[命名、压缩和Markdown指南](docs/upload.md) |
| 接入Typora、Obsidian或脚本 | 在设置中按需开启本地服务。[PicGo接口、授权与部分失败处理](docs/picgo.md) |
| 图片已上传，链接却打不开 | 在「全部历史」复查链接，域名变更时可以先验证新地址。[常见问题](docs/help.md) |
| 隐藏文件名、处理定位信息或换机 | 查看[隐私、换机与卸载](docs/privacy.md)。清空历史只删除本机记录 |
| 提交问题 | [报告缺陷或建议](https://github.com/xiiiblue/pic-wing/issues/new/choose) · [私密报告安全问题](SECURITY.md) |

## 不用图床账号试用

在安装了Xcode开发工具的Mac上，进入源码目录运行下列命令。

```bash
swift run PicWing --demo
```

点菜单栏的翅膀，用预置图片体验上传、历史和复制。演示模式不连接真实图床，生成的`demo.invalid`链接仅供示例，使用独立剪贴板。退出后清理临时历史与文档副本。

直接运行`swift run PicWing`会进入独立开发环境。配置真实图床后会发生真实上传。构建、测试、系统剪贴板与新增图床的说明见[贡献指南](CONTRIBUTING.md)。

## 项目与许可

[开发与翻译](CONTRIBUTING.md) · [发布流程与验证范围](docs/release.md) · [社区行为准则](CODE_OF_CONDUCT.md) · [MIT许可证](LICENSE)
