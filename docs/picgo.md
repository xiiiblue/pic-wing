# 用PicGo接口接入编辑器和脚本

PicWing在本机接收文件路径或剪贴板上传请求，把图片写入菜单栏当前选中的图床，并返回公开链接。返回的链接始终是URL，菜单栏的Markdown或HTML格式不会改变响应。接口上传成功后不会自动把链接复制到剪贴板。

本文对应当前源码。旧版本可能没有`uploaded`或`linkWarningCode`。本机HTTP测试覆盖了授权、文件列表、剪贴板和部分失败。**尚未用真实图床完成Typora和Obsidian端到端测试**，文末列出了验证方法。

## 先在PicWing内确认服务可用

1. 打开安装版PicWing，确认当前图床允许公开测试图片。在「设置→本地服务」启用上传服务。演示模式不会启动该服务。
2. 点「检查连接」。这一步只检查本机服务能否响应。
3. 点「测试上传」。这一步会在当前图床**写入真实文件**，再检查公开链接。到「全部历史」找到这张图并确认能在未登录时打开。测试后按实际路径到图床清理文件。删除本地历史会保留远端图片。
4. 从「本地服务」复制接口地址和令牌。地址默认是`http://127.0.0.1:36677/upload`。改端口后点「应用端口」，切换失败时以运行状态显示的端口为准。

上传令牌通过`X-PicGo-Secret`请求头发送。请勿把它填进URL、笔记、截图或公开日志。图床的S3密钥和GitHub令牌只需在PicWing里配置。

从源码调试外部编辑器时，先退出已有开发进程，再用`swift run PicWing --system-clipboard`启动。默认开发版使用独立剪贴板，令牌无法粘贴到其他应用。

## 如何选授权方式

| 客户端能力 | 推荐设置 |
| --- | --- |
| 支持自定义请求头 | 保留默认授权，添加`X-PicGo-Secret`并填入当前本地上传令牌 |
| 只能提交文件路径，无法发送请求头 | 如能接受同机其他程序也有权提交本地图片，可在使用期间开启「允许旧版PicGo客户端免令牌上传文件」 |
| 只能请求上传剪贴板，无法发送请求头 | 此方式不受支持。改用菜单栏上传，或使用可传令牌的客户端 |

旧版兼容仅允许省略令牌的文件列表。发送了错误令牌仍会收到HTTP 401。网页来源请求也会被拒绝，带有`Origin`或`Sec-Fetch-Site`的插件请求可能收到403。无需使用编辑器时可以关闭本地上传服务。

## Typora

[Typora官方上传说明](https://support.typora.io/Upload-Image/)将PicGo.app列为简体中文界面选项，要求默认端口36677。部分版本会尝试启动PicGo.app。

1. 保持PicWing运行并监听36677，确认没有其他应用占用该端口。
2. 在Typora的「偏好设置→图像」中选择PicGo.app。PicGo-Core走命令行，不会直接连接这里的HTTP接口。
3. 如果当前版本只能发送文件列表且不能设置请求头，按上表决定是否开启旧版兼容。再点「验证图片上传选项」，这一步可能写入多张测试图。
4. 查看PicWing上传历史，核对实际请求是否到达PicWing。如果Typora要求安装或启动特定客户端，直接接入可能不可用。此时可以保存Markdown文件，用PicWing的「转换Markdown」生成带外链的副本。

## Obsidian

以社区插件[Image auto upload](https://github.com/renmu123/obsidian-image-auto-upload-plugin/blob/master/readme-zh.md)为例。[插件清单](https://github.com/renmu123/obsidian-image-auto-upload-plugin/blob/master/manifest.json)在本文核对时为4.1.0，作者的说明也提示未在Mac上测试。

1. 安装并启用插件，将上传器选为PicGo的应用或服务模式。将接口地址设为PicWing显示的完整地址，保留末尾的`/upload`。PicWing使用当前图床，不通过URL参数指定图床。
2. 先在测试笔记中引用一张可以公开的本地图片，尝试上传该文件。若插件支持请求头，请填写本地上传令牌。只支持路径列表的情况见上表。
3. 再单独验证粘贴图片。有些客户端会请求读取系统剪贴板，有些会先保存临时文件再提交路径。前一种方式始终要求令牌。确认粘贴行为符合预期后再启用自动上传。

## 从终端发送请求

以下命令适用于macOS的zsh。使用默认端口，改过端口时请同步修改命令。先做无需令牌的心跳检查，预期返回`{"result":"alive","success":true}`。心跳也支持POST。

```bash
curl --noproxy '*' -sS 'http://127.0.0.1:36677/heartbeat'
```

确认PicWing正在该端口监听后，运行下面的命令，再粘贴「复制令牌」取得的值并回车。终端不会显示输入内容。

```bash
read -rs PICWING_UPLOAD_TOKEN
```

将路径换成自己电脑上允许公开的图片。请求通过标准输入传入令牌，命令文本不含真实令牌。

```bash
printf 'X-PicGo-Secret: %s\n' "$PICWING_UPLOAD_TOKEN" |
  curl --noproxy '*' -sS -H @- -H 'Content-Type: application/json' \
    --data-binary '{"list":["/absolute/path/a.png","/absolute/path/b.jpg"]}' \
    'http://127.0.0.1:36677/upload'
```

请求体使用UTF-8 JSON，`list`里放本地图片的绝对路径。每次最多100张，单张最多50MB、8000万像素。请求体上限为1MiB，包含文件路径，无需发送图片字节。自写HTTP客户端时请发送准确的`Content-Length`，不支持分块传输。

**没有待上传的文件时，脚本应当直接退出。** 不要发送空白请求来探测服务。带有效令牌时，以下输入会产生不同效果。

| 请求体 | 默认设置 | 关闭「兼容PicGo空列表上传剪贴板」后 |
| --- | --- | --- |
| 空请求体或只有空白字符 | 上传剪贴板图片 | 上传剪贴板图片 |
| `{"list":[]}` | 上传剪贴板图片 | HTTP 400 |
| `{"list":["/absolute/path/a.png"]}` | 上传指定文件 | 上传指定文件 |

如果确实需要上传剪贴板，请先确认当前剪贴板中只有准备公开的图片。发送带令牌的空请求体会提交其中全部可用图片。

```bash
printf 'X-PicGo-Secret: %s\n' "$PICWING_UPLOAD_TOKEN" |
  curl --noproxy '*' -sS -H @- -X POST 'http://127.0.0.1:36677/upload'
```

测试结束后运行`unset PICWING_UPLOAD_TOKEN`，并确认剪贴板中没有遗留令牌。

## 判断结果和决定重试范围

**HTTP 200也可能代表上传未全部完成。** 先判断JSON里的`success`。成功时`result`与输入文件顺序一致。

```json
{
  "success": true,
  "result": ["https://img.example.org/a.png", "https://img.example.org/b.jpg"]
}
```

下面是两个文件都已写入，但第二个公开链接暂时无法访问时的响应示例。文案随语言和版本变化。

```json
{
  "success": false,
  "result": [],
  "message": "已上传 2 张 · 1 个链接未通过检查",
  "uploaded": [
    {"index": 0, "url": "https://img.example.org/a.png"},
    {
      "index": 1,
      "url": "https://img.example.org/b.jpg",
      "linkWarning": "图片已写入，暂时无法验证链接，请稍后重试。",
      "linkWarningCode": "networkError"
    }
  ]
}
```

`uploaded[].index`从0开始计数。上例中两个索引均已写入，可以使用第一个链接，在「全部历史」复查第二个链接，**无需重传任一文件**。如果提交了第三张图片，而第三个索引没有返回，先核对历史和远端文件，再决定是否只重试第三张。网络中断或缺少`uploaded`时，无法仅凭响应判定远端是否写入。

脚本可按`linkWarningCode`选择提示。仅有`linkWarning`、原因码未知或来自旧版本时，保留原提示并复查。不要解析`message`或`linkWarning`的自然语言来控制重试。

| 原因码 | 含义与处理 |
| --- | --- |
| `networkError` | 网络检查失败，稍后复查 |
| `unreadableLink` | 链接未通过读图检查，核对公开权限、地址前缀和CDN |
| `checkCancelled` | 写入后取消了链接检查，手动复查 |
| `validationUnavailable` | 图床扩展未实现公开链接检查，可从历史单独复查 |
| `pending` | 用于历史暂存，图片已写入，尚未得到最终检查结果 |
| `checkFailed` | 用于历史复查失败，检查错误详情后再试 |

## 常见错误

| 现象 | 下一步 |
| --- | --- |
| 无法连接 | 在PicWing确认监听状态、当前端口和本机地址，先执行心跳检查 |
| HTTP 400 | 检查JSON格式、列表数量、空列表策略和请求大小 |
| HTTP 401 | 检查本地上传令牌，切换开发版或安装版后重新复制 |
| HTTP 403 | 检查是否来自网页环境，或是否在兼容模式下无令牌请求剪贴板 |
| HTTP 404或405 | 上传请用`POST /upload`，健康检查用`GET /heartbeat`或`POST /heartbeat` |
| HTTP 200且`success=false` | 核对`uploaded`、图床状态、文件路径和是否有其他上传正在进行 |

反馈编辑器接入问题时请列出PicWing、macOS、编辑器及插件版本，说明是文件上传还是剪贴板上传、是否开启兼容、失败阶段和HTTP状态。请删掉令牌、原始图片、真实路径和私人链接，再[提交问题](https://github.com/xiiiblue/pic-wing/issues/new/choose)。
