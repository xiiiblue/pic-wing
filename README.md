# PicWing

PicWing是一款原生的macOS菜单栏图床工具。把截图或本地图片上传到S3兼容的对象存储或GitHub仓库后，即可复制Markdown、HTML或纯链接。支持PicGo协议的编辑器也可以通过本地接口上传。

[下载Mac通用DMG](https://github.com/xiiiblue/pic-wing/releases/latest) · 支持Apple Silicon和Intel，要求macOS 14或更新版本。

<img src="docs/images/upload-panel.jpg" alt="PicWing菜单栏上传面板，展示选图、剪贴板、复制格式和最近上传记录" width="420">

## 快速开始

1. 从发布页下载DMG，打开后把PicWing拖到「应用程序」。发行包使用临时签名，首次启动可能出现macOS安全提示。[Apple关于打开下载应用的说明](https://support.apple.com/zh-cn/102445)
2. 打开PicWing，在菜单栏点「配置图床」，选择服务商。填好存储桶或仓库和访问密钥。如需通过CDN读图，在高级设置里填写公开访问地址。
3. 点「上传测试图」，确认写入和公开链接检查均通过，然后复制Markdown、保存配置。

## 功能

- 菜单栏常驻，无 Dock 图标；支持把图片文件直接拖到菜单栏图标上传。
- 支持上传剪贴板图片、选择文件批量上传、全局快捷键 `⌘⇧U`。
- 支持将一篇Markdown中的本地和网络图片转存到当前图床，并另存带新链接的副本。
- S3 兼容对象存储：Cloudflare R2、AWS S3、MinIO，以及支持 S3 兼容 Endpoint 的阿里云 OSS / 腾讯云 COS。
- GitHub 仓库图床，支持自定义 CDN 域名（例如 jsDelivr）。
- AWS Signature Version 4使用`CryptoKit`实现。Markdown解析使用Swift Markdown。
- PicGo兼容服务默认关闭。开启后监听`127.0.0.1:36677`，上传请求默认需要令牌。
- 图片可按最大宽度等比缩放，可转成JPEG或PNG。JPEG和系统支持编码的WebP可调压缩质量。
- 命名模板、输出格式、最近上传历史、原生系统通知。
- `Secret Access Key` 和 GitHub Token 只写入 macOS 钥匙串，不写入配置文件。

## 转换Markdown文件

从菜单栏面板的「Markdown图片转换」卡片点击「选择文档…」，选中本机的UTF-8 Markdown，再点「上传并转换」。PicWing使用当前图床处理图片，在原目录生成如`笔记-picwing.md`的副本。遇到重名时自动补序号。

- 支持标准行内图片、引用式图片、HTML的`<img src>`和Obsidian图片嵌入。相对路径以Markdown所在目录为准。
- 网络图片须通过公网HTTP或HTTPS访问。同一文档重复引用一个地址时，只上传一次。
- 公开链接检查通过后才替换引用。失败或未完成的项保留原地址，可在「本批明细」查看原因。完成后可从上传面板在Finder中定位转换文件。
- 每份Markdown最多8 MB，每批最多处理100个不同的图片地址，单张图片上限50 MB。

## 项目结构

```text
Sources/
  PicWingCore/       核心库：SigV4、S3/GitHub Provider、图片管道、历史、HTTP 服务、Keychain
  PicWingApp/        macOS 菜单栏应用、Popover、设置窗口、快捷键、通知
Tests/
  PicWingCoreTests/  核心单元测试与本地 HTTP 集成测试
  PicWingAppTests/   批量上传、剪贴板和失败恢复测试
Scripts/
  package-app.sh     Release 构建并打包 dist/PicWing.app
```

## 编译、测试与运行

构建需要Xcode提供的macOS开发工具，Swift包要求5.9或更新的工具链。GitHub Actions在macOS 15的Apple Silicon和Intel环境中运行测试和打包检查。

```bash
swift test
swift build
swift run PicWing
```

菜单栏应用会长期运行；在终端中测试时可按 `Ctrl+C` 结束。直接使用 `swift run` 时没有完整的 `.app` Bundle，系统通知和开机自启能力可能受 macOS 限制。建议使用打包版本获得完整行为：

```bash
./Scripts/package-app.sh
open dist/PicWing.app
```

构建同时支持Apple Silicon和Intel的DMG时，运行 `./Scripts/package-app.sh --universal-dmg`。产物位于 `dist/`。

## 图床配置

### S3 兼容服务示例

| 服务 | Endpoint 示例 | Region 示例 | Path-Style |
| --- | --- | --- | --- |
| AWS S3 | `https://s3.us-east-1.amazonaws.com` | `us-east-1` | 通常关闭 |
| Cloudflare R2 | `https://<account-id>.r2.cloudflarestorage.com` | `auto` | 通常关闭 |
| MinIO | `http://127.0.0.1:9000` | `us-east-1` | 通常开启 |
| 阿里云 OSS（S3 兼容） | `https://s3.oss-cn-hangzhou.aliyuncs.com` | `cn-hangzhou` | 关闭；OSS S3 兼容模式要求虚拟托管风格 |
| 腾讯云 COS（S3 兼容） | `https://cos.ap-guangzhou.myqcloud.com` | `ap-guangzhou` | 通常关闭，也可按服务要求开启 |

注意：

- 阿里云 OSS 应使用 `s3.oss-<region>.aliyuncs.com` 形式的 S3 兼容 Endpoint，而不是原生 OSS Endpoint。
- Bucket 需要允许对应密钥执行对象写入和必要的读取/列表操作。
- 如果希望通过CDN或自定义域名访问图片，在「图片公开访问地址 / CDN 前缀」中填写域名，可带路径前缀。上传发往对象存储Endpoint，生成的链接会采用公开访问地址。
- Markdown读者需要能匿名读取图片。R2请填写公开访问地址，私有S3存储桶或GitHub仓库需要另行提供可公开读取的CDN地址。PicWing上传后会向最终URL发送一次匿名HEAD请求。检查失败时，历史仍会保留上传结果，配置好访问权限后可以在历史里重新检查链接。

### GitHub 示例

- 仓库：`owner/repo`
- 分支：通常为 `main`
- 路径前缀：例如 `images`
- Token：至少需要目标仓库内容的读写权限
- jsDelivr 自定义域名示例：`https://cdn.jsdelivr.net/gh/owner/repo@main`；PicWing 会自动拼接 GitHub 路径前缀和对象键

## 命名模板

默认模板：

```text
{year}/{month}/{timestamp}-{uuid}.{ext}
```

支持占位符：

- `{year}`：四位年份
- `{month}`：两位月份
- `{day}`：两位日期
- `{timestamp}`：Unix 秒级时间戳
- `{uuid}`：无连字符 UUID
- `{filename}`：原文件名（不含扩展名，自动清理不安全字符）
- `{ext}`：实际上传文件的扩展名

模板中的 `/` 会作为对象键路径分隔符；空格和控制字符等不安全字符会被清理为 `-`。

如果生成的路径没有包含完整的`{uuid}`，PicWing会在文件名末尾加上唯一后缀。对AWS S3和Cloudflare R2的标准端点，上传还会使用条件写入来防止同名对象被覆盖。

每批最多处理100张图片，单张文件最大50 MB，并限制在8000万像素以内。照片缩放时会应用拍摄方向。动图和多帧图片保留原始文件。菜单栏上传可以取消，也可以只重试未完成项。上传期间剪贴板有变化时，可以从历史里复制成功的链接。

菜单栏面板的「本批明细」显示每张图片的状态。图床写入按输入顺序进行，最多同时检查3张图片的公开链接。已写入但公开链接未通过检查的图片可从上传历史重新检查。

## PicGo 兼容 HTTP 接口

默认地址：

```text
http://127.0.0.1:36677/upload
```

在“本地服务”设置里可以开启服务、修改端口和复制上传令牌。服务只绑定本机回环接口，并拒绝浏览器页面来源的请求。命令行客户端可从环境变量`PICWING_UPLOAD_TOKEN`读取令牌，通过`X-PicGo-Secret`请求头发送。

旧配置中已开启的服务会保持开启，升级后默认要求令牌。若编辑器无法发送请求头，可显式启用“允许旧版PicGo客户端免令牌上传文件”。启用后，本机程序可以提交本地文件路径。上传剪贴板图片始终需要令牌。

### 上传一个或多个本地文件

```bash
curl -X POST 'http://127.0.0.1:36677/upload' \
  -H "X-PicGo-Secret: $PICWING_UPLOAD_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"list":["/absolute/path/image1.png","/absolute/path/image2.jpg"]}'
```

成功响应：

```json
{"success":true,"result":["https://cdn.example.com/image1.png","https://cdn.example.com/image2.jpg"]}
```

成功时，`result`与输入列表数量一致、顺序相同。失败响应附带`message`。部分文件已写入图床时，`uploaded`会额外返回已上传项的URL、从0开始的输入索引和可能的`linkWarning`。编辑器可继续按PicGo的`success`和`result`处理，脚本可据此只重试尚未写入的文件。

```json
{"success":false,"result":[],"message":"错误原因"}
```

### 上传当前剪贴板图片

```bash
curl -X POST 'http://127.0.0.1:36677/upload' \
  -H "X-PicGo-Secret: $PICWING_UPLOAD_TOKEN"
```

本地HTTP接口通过响应返回链接，系统剪贴板的自动复制适用于菜单栏或全局快捷键发起的上传。

### 健康检查

```bash
curl -X POST 'http://127.0.0.1:36677/heartbeat'
# {"result":"alive","success":true}
```

## 接入编辑器

以下是PicGo协议的接入方式。PicWing已验证本地HTTP接口，Typora和Obsidian各版本的端到端集成仍需验证。

「本地服务」的「检查本地连通」只检查心跳。「验证图片上传」会通过本地接口向当前图床写入一张测试图，并检查公开链接。测试图会写入图床，安装编辑器插件后还可在编辑器里验证实际接入。

### Typora

PicWing 实现的是 PicGo Server 的 `/upload` 协议。Typora 的 PicGo.app 集成会使用这个协议：

1. 保持PicWing运行，在“本地服务”设置中启用上传服务。Typora无法发送令牌请求头时，启用旧版兼容选项。
2. 端口保持 `36677`（或与 Typora/插件配置一致）。
3. 在 Typora 的“偏好设置 → 图像”中，将上传服务选为 PicGo.app（该选项通常在简体中文界面中提供）。
4. 点击 Typora 的“验证图片上传选项”。

部分Typora版本会检查PicGo.app的安装路径。遇到这种情况，请先确认当前版本是否支持连接兼容服务。

### Obsidian

以社区插件 `Image auto upload` 为例：

1. 保持PicWing运行并启用本地HTTP服务。插件无法发送令牌请求头时，启用旧版兼容选项。
2. 在 Obsidian 中安装并启用 `Image auto upload`。
3. 插件上传器选择 PicGo(app) / PicGo Server 模式。
4. 将上传接口设置为：

   ```text
   http://127.0.0.1:36677/upload
   ```

5. 开启粘贴时自动上传，并用一张测试图片验证。

## 数据位置与安全

- 普通配置：`~/Library/Application Support/PicWing/configuration.json`
- 上传历史：`~/Library/Application Support/PicWing/history.json`（默认最多 200 条）
- 图床密钥和本地上传令牌：macOS钥匙串，service为`com.picwing.credentials`

配置文件不会保存 `Secret Access Key` 或 GitHub Token。错误日志和界面不会主动打印密钥；请不要把真实密钥写入 README、测试代码或截图。

旧配置缺少字段时会补齐默认值。配置或历史文件无法读取时，PicWing会保留原文件并在设置里提示。修复配置文件后重启应用，历史文件恢复可读后会随下一次上传重试保存本次运行中尚未落盘的记录。

## 验证

自动化测试覆盖以下流程。

- AWS 官方 SigV4 示例和 AWS SigV4 test-suite 向量（真实计算 HMAC-SHA256，不通过 Mock 绕过）
- S3 PUT 请求签名头与 payload hash
- S3 Path-Style / Virtual-Hosted-Style URL 构造
- GitHub Contents API 请求体与自定义域名 URL
- 命名模板与不安全字符清理
- PNG/JPEG 识别、缩放和转码
- 输出格式转义
- 历史上限与删除
- PicGo `/upload` 与 `/heartbeat` 的真实 `URLSession` 本地 HTTP 集成请求
- 本地上传令牌、旧客户端限制、部分失败的结果顺序、历史写入失败后的保留行为，以及旧配置迁移、匿名链接检查、照片方向与动图保护

运行：

```bash
swift test
swift build -c release --product PicWing
```

首版已在真实阿里云OSS验证图片写入和HTTPS公开读取。其他图床请在实际使用的服务商、存储策略和访问域名下测试。

## 许可证

PicWing采用[MIT许可证](LICENSE)。安全问题请按[安全问题报告](SECURITY.md)私下提交。
