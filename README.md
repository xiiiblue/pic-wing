# <img src="docs/images/picwing.png" width="52" align="absmiddle" alt=""> PicWing

PicWing是一款原生的macOS菜单栏图床工具。把截图或本地图片上传到S3兼容的对象存储或GitHub仓库后，即可复制Markdown、HTML或纯链接。支持PicGo协议的编辑器也可以通过本地接口上传。

[下载Mac通用DMG](https://github.com/xiiiblue/pic-wing/releases/latest) · 支持Apple Silicon和Intel，要求macOS 14或更新版本。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/upload-panel-dark.jpg">
  <img src="docs/images/upload-panel.jpg" alt="PicWing菜单栏上传面板，展示选图、剪贴板、复制格式和最近上传记录" width="444">
</picture>

## 快速开始

1. 从发布页下载DMG，打开后把PicWing拖到「应用程序」。发行包使用临时签名，首次启动可能出现macOS安全提示。[Apple关于打开下载应用的说明](https://support.apple.com/zh-cn/102445)
2. 打开PicWing，点菜单栏的飞鸟图标，再点「添加图床」。选择服务商，填写存储桶或仓库和访问密钥。使用R2时还要填读者能直接打开的公开地址。
3. 点「上传测试图并验证」。写入和公开读取均通过后保存。测试图片留在图床的`picwing-test/`目录，可按界面显示的对象键自行删除。
4. 在菜单栏确认图床和复制格式，选择图片或拖入文件。剪贴板里有多张图片时，可先点清单图标查看文件名。点「上传剪贴板」会提交显示的全部图片。

## 功能

- 常驻macOS菜单栏，可把图片文件拖到菜单栏图标或面板上传。
- 支持上传剪贴板图片、选择文件批量上传、全局快捷键 `⌘⇧U`。
- 支持将一篇Markdown中的本地和网络图片转存到当前图床，并另存带新链接的副本。
- S3 兼容对象存储：Cloudflare R2、AWS S3、MinIO，以及支持 S3 兼容 Endpoint 的阿里云 OSS / 腾讯云 COS。
- GitHub 仓库图床，支持自定义 CDN 域名（例如 jsDelivr）。
- AWS Signature Version 4使用`CryptoKit`实现。Markdown解析使用Swift Markdown。
- PicGo兼容服务默认关闭。开启后监听`127.0.0.1:36677`，上传请求默认需要令牌。
- 图片可按最大宽度等比缩放，可转成JPEG或PNG。JPEG和系统支持编码的WebP可调压缩质量。
- 按图床、批次和链接状态查找历史记录，可切换图库与列表，按当前格式复制筛选结果。
- `Secret Access Key` 和 GitHub Token 只写入 macOS 钥匙串，不写入配置文件。

## 转换Markdown文件

1. 点「转换Markdown…」，选择本机的UTF-8文档。预览窗口列出目标图床、去重后的图片清单和来源。此时不会上传图片或下载网络图片。
2. 核对清单，取消勾选不需要的图片。解析符号链接后位于文档目录外的文件默认不选。当前图床已验证的历史链接也默认跳过，可手动勾选再次转存。
3. 点「上传并转换」。PicWing只替换公开链接通过检查的引用，其余保留原文。副本放在原目录，例如`笔记-picwing.md`。遇到重名会自动补序号，原文档保持不变。
4. 关闭窗口后，用「查看Markdown任务」返回。取消任务后，可以继续未完成项，或另存已完成部分。修好域名后先到历史确认新地址，再继续处理。已写入的图片会复用上传结果。任务进度只在本次运行中保留。

支持行内图片、引用式图片、HTML的`<img src>`和Obsidian图片嵌入。相对路径以文档目录为准。遇到无法可靠定位的引用，PicWing保留原文并在清单中说明。

网络图片须通过公网HTTP或HTTPS访问。每次跳转都会重新检查地址，HTTPS链接不能降级到HTTP。每份文档最多8MB，最多10万处引用和100个不同的图片来源，单张图片上限50MB，副本上限64MB。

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

构建同时支持Apple Silicon和Intel的DMG时，运行 `./Scripts/package-app.sh --universal-dmg`。产物位于`dist/`。版本号与构建号统一在`Scripts/package-app.sh`设置。若已有同名DMG，脚本会停止并保留原文件。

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
- 上传需要对象写入权限。「只测连接」会尝试列出存储桶中的对象。只授予写入权限时，可以直接上传测试图并验证。
- 上传端点与公开地址用途不同。Endpoint用于写入，公开地址用于生成读图链接。R2必须填写自定义域名或r2.dev地址。地址可带路径前缀，请勿包含凭据、查询参数或片段。
- PicWing用匿名HEAD请求检查公开读取。遇到405、501或缺少明确类型的响应时，会尝试GET并只读取文件头。检查未通过时仍保留写入记录，可到上传历史复查。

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

## 图片处理与批次恢复

每批最多100张图片，单张上限50MB和8000万像素。缩放时会校正拍摄方向。选择「优先保留原格式」后，需要缩放且不能按原格式编码的图片会转为PNG。动图和多帧图片跳过缩放、压缩与转码。

**默认移除照片定位信息**，升级后也默认开启。PicWing只处理上传副本中的标准GPS字段。检测到位置且无法安全移除时，会跳过这张图并说明原因。画面、文件名、私有元数据或其他备注仍可能透露位置。请只在确认可以公开位置时关闭此开关。

「本批」按输入顺序显示结果。图床按顺序写入，公开链接最多同时检查3个。上传期间如果复制了其他内容，PicWing会保留剪贴板内容，可从本批按顺序复制可用链接。

- 重试只处理未写入的图片。切换默认图床后需确认原目标。原存储桶或仓库发生变化时，需重新选图。面板还保留上一批未完成的手动上传，退出应用后清除。
- 改用新域名时，在「全部历史」打开记录菜单，确认新旧地址。验证成功后才会更新本地链接，图片不会再次上传。旧版本缺少对象键或存储位置信息的记录仍使用原地址。
- 历史支持按图床、批次与状态筛选。选中一个批次后按输入顺序显示，批量复制只包括验证通过的链接。清空历史只删除本地记录和缩略图。

## PicGo 兼容 HTTP 接口

默认地址：

```text
http://127.0.0.1:36677/upload
```

在「本地服务」中开启服务、修改端口和复制上传令牌。端口范围为1到65535，点「应用端口」才会生效。新端口被占用时原服务继续运行。服务只绑定本机回环接口，并拒绝带浏览器页面来源的请求。命令行客户端可从环境变量`PICWING_UPLOAD_TOKEN`读取令牌，通过`X-PicGo-Secret`请求头发送。

**脚本用户请注意空列表。** 为兼容PicGo，带有效令牌的空请求体和`{"list":[]}`默认都会上传剪贴板。建议脚本在没有文件时跳过请求，并关闭「兼容PicGo空列表上传剪贴板」。关闭后空列表返回HTTP 400，带令牌的空请求体仍可上传剪贴板。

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

「本地服务」的「检查连接」只检查心跳。「测试上传」会通过本地接口向当前图床写入一张测试图，并检查公开链接。测试图会写入图床，安装编辑器插件后还可在编辑器里验证实际接入。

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

普通配置和上传历史都保存在`~/Library/Application Support/PicWing/`。可从「通用与安全」在访达中打开。

| 文件 | 用途 |
| --- | --- |
| `configuration.json` | 偏好、图床配置和钥匙串账户名 |
| `history.json` | 最近200条上传记录 |
| `history.thumbnails/` | 按记录ID保存的本地缩略图 |
| `history.pending.json` | 写入后待合并的记录，最多200条，不含缩略图 |

`Secret Access Key`、GitHub Token和本地上传令牌保存在macOS钥匙串，服务名为`com.picwing.credentials`。请勿把真实密钥写入文档、测试或截图。启动时不会为了预览读取剪贴板。打开面板才加载预览，关闭时释放预览数据。

旧配置缺少字段时会补齐默认值。配置损坏时，请恢复备份并重启应用。历史索引损坏时会保留原文件，可在修复后点「重试恢复」。磁盘完全不可写时，尚未保存的记录只能临时保存在内存中，退出前请先复制链接。

## 验证

自动化测试覆盖以下流程。

- AWS 官方 SigV4 示例和 AWS SigV4 test-suite 向量（真实计算 HMAC-SHA256，不通过 Mock 绕过）
- S3 PUT 请求签名头与 payload hash
- S3 Path-Style / Virtual-Hosted-Style URL 构造
- GitHub Contents API 请求体与自定义域名 URL
- 命名模板与不安全字符清理
- PNG/JPEG 识别、缩放和转码
- 应用图标尺寸与留白、菜单栏图标、测试图和深浅色界面的文字对比度
- 输出格式转义
- Markdown跨行引用、缩进、混合编码、目录外文件、取消后另存与续传
- 剪贴板版本变化、图床切换、密钥轮换、历史迁移与CDN修复
- GPS、色彩和方向、动图保护、长文件名和路径边界
- 配置写入合并、损坏文件恢复、端口冲突和切换时的在途请求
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
