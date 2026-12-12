# 用GitHub仓库托管图片

本页按PicWing 0.5.0开发版编写。准备一个专门放公开图片的仓库和一条已有且允许写入的分支。每次上传都会产生一次提交。即使日后删除文件，内容也可能留在提交历史中。

## 1　为目标仓库创建令牌

1. 进入GitHub个人设置中的「Developer settings → Personal access tokens → Fine-grained tokens」，新建细粒度令牌。
2. 选择目标仓库的所有者，设置合适的有效期，在「Repository access」里选「Only select repositories」，只选存图的仓库。使用组织仓库时，确认组织允许此令牌且已完成必要的审批。参见[GitHub个人令牌指南](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens)。
3. 在仓库权限中给「Contents」读写权限（Read and write），生成令牌并妥善保管。普通图片上传只需写入仓库内容。参见[GitHub仓库内容API](https://docs.github.com/en/rest/repos/contents#create-or-update-file-contents)。

## 2　在PicWing里填表

点击菜单栏的翅膀，点「添加图床」，选择「GitHub仓库」。已有图床时从「设置→图床管理」进入。

<img src="images/setup-github.png" alt="GitHub图床的仓库、分支和令牌输入框" width="560">

| 字段 | 示例或说明 |
| --- | --- |
| 仓库 | 填`owner/repo`，省略网站域名和`.git`后缀 |
| 分支 | 例如`main`，按实际分支填写 |
| GitHub Personal Access Token | 粘贴刚生成的令牌。保存配置时PicWing会将它存入钥匙串 |
| 高级设置→仓库路径前缀 | 可选，例如`images` |
| 高级设置→公开访问地址 / CDN | 首次验证可以留空，使用GitHub的原始文件地址。使用CDN时，填与仓库及分支对应的根地址 |

例如路径前缀为`images`，图片的对象键为`2026/12/photo.png`，仓库内路径就是`images/2026/12/photo.png`。如果CDN根地址是`https://img.example.com`，读者打开的是`https://img.example.com/images/2026/12/photo.png`。根地址里再次填写`images`会让路径重复。

## 3　验证并保存

1. 点「上传测试图并验证」。PicWing会把测试图提交到指定分支，再匿名检查公开链接。
2. **关闭表单前**点「复制路径」，记下测试图的完整路径。如果前缀为`images`，测试图就在`images/picwing-test/`下。它不进入普通上传历史。
3. 看到「测试图已写入，公开链接可读取」后，点「保存配置」。如需清理，到目标仓库和分支核对路径后删除测试图。

**可以连接、不能写入**　「只测连接」只检查能否读取仓库信息。检查令牌授权的仓库、内容写入权限、分支名和分支保护规则。

**写入成功、链接待检查**　检查分支和路径，确认未登录的读者能看到图片。向私有仓库写入的权限不会自动让读者获得访问权限。请勿将令牌拼进公开地址。

## 4　检查普通上传

回到菜单栏选中刚添加的图床，切到URL格式，上传一张无敏感信息的图片。核对仓库路径，在未登录的浏览器中打开链接。

从源码直接运行的开发版默认使用独立剪贴板。可以在「全部历史」中打开记录菜单，选「在浏览器打开链接」。演示模式仅模拟上传。

[上传排错](help.md) · [接入编辑器](picgo.md) · [隐私与数据](privacy.md) · [返回首页](../README.md)
