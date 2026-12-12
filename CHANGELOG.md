# PicWing更新记录

[下载已发布版本](https://github.com/xiiiblue/pic-wing/releases) · [隐私与迁移](docs/privacy.md)

## 0.5.0

### 从0.3.0升级

- 保留图床、历史和钥匙串引用。首次读取时，PicWing会尝试将旧索引里的内嵌缩略图移到单独的文件夹。降级前请先备份本机数据目录。
- 上传默认移除标准照片GPS字段。文件名用作图片说明的行为默认保留，可在「上传与处理」关闭。若命名模板含有`{filename}`，链接仍可能包含文件名。
- 保留本地服务开关。带有效令牌的空请求体会触发剪贴板上传，空列表也默认如此，可在「本地服务」单独关闭空列表兼容。
- 新上传路径按本地时区的公历生成年月日。已有对象保持原地址。

### 新功能与修复

- 简体中文与英文跟随macOS语言偏好。重绘菜单栏、上传面板和设置页，支持多张剪贴板图片预览。
- 支持预览并转存Markdown中的本地和网络图片，另存副本。批次取消后可重试未写入项，已写入的图片可复查链接。
- 历史可按图床、批次和链接状态筛选，支持更换公开域名后重新验证。快捷键冲突会保留启用偏好。
- PicGo的已写入条目和本地历史增加可选的`linkWarningCode`。旧记录和`linkWarning`仍可读取。新增图床若未实现公开链接校验，将显示待检查。
- 开发环境与日常数据隔离。运行`swift run PicWing --demo`可离线体验模拟上传。

### English

PicWing now supports English and Simplified Chinese. It adds Markdown conversion, batch retries, link rechecks, history filters and an offline demo. Existing settings and Keychain references are preserved. Standard GPS tags are removed by default. Review filename-based alt text and clipboard request settings before publishing. New path dates follow the local Gregorian calendar.

## 0.3.0

[发布说明与安装包](https://github.com/xiiiblue/pic-wing/releases/tag/v0.3.0) · [对应教程](https://github.com/xiiiblue/pic-wing/blob/v0.3.0/README.md)

支持S3兼容存储、GitHub仓库、剪贴板与批量上传、命名模板和本地PicGo接口。

## 0.2.0

[首个公开版本](https://github.com/xiiiblue/pic-wing/releases/tag/v0.2.0)
