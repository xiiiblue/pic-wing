# <img src="docs/images/picwing.png" width="52" align="absmiddle" alt=""> PicWing

[简体中文](README.md) · [Download](https://github.com/xiiiblue/pic-wing/releases/latest) · [Setup](docs/setup.en.md) · [Privacy](docs/privacy.en.md)

Upload screenshots and images from the macOS menu bar to your own S3-compatible storage or GitHub repository. Copy a Markdown image, an HTML tag or a URL. No PicWing account required.

**These screenshots and instructions cover the 0.5.0 source tree.** Check the version on the [release page](https://github.com/xiiiblue/pic-wing/releases/latest). The [0.3.0 release](https://github.com/xiiiblue/pic-wing/blob/v0.3.0/README.md) has a Chinese interface and predates Markdown conversion.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/upload-panel-en-dark.jpg">
  <img src="docs/images/upload-panel-en.jpg" alt="PicWing showing two clipboard images and a list of recent uploads" width="444">
</picture>

## Upload your first image

1. On macOS 14 or later, open the universal DMG and drag PicWing into Applications. It supports Apple silicon and Intel. Current builds use an ad hoc signature and are not notarized. See [Apple’s guidance for downloaded apps](https://support.apple.com/en-us/102445) if macOS displays a warning.
2. Click the wing in the menu bar. Choose **Add Storage** and follow the illustrated [Cloudflare R2 or GitHub setup guide](docs/setup.en.md). Choose a destination for public images.
3. Click **Upload & Verify**. This writes a real file and checks anonymous access. Copy its path before saving if you plan to clean it up.
4. Select a copy format and drop an image onto the panel. Open the resulting link in a signed-out browser to verify that readers can see it.

PicWing 0.5.0 follows your macOS language preferences. To override them, add PicWing in **System Settings → General → Language & Region → Applications** and relaunch it. English and Simplified Chinese are available.

## Common tasks

- **Upload the clipboard** with `⌘⇧U`. The shortcut uploads every supported image immediately. Use the panel to review the list first.
- **Convert Markdown** to upload selected images and save a separate copy. Unverified references stay unchanged. Review remote sources before continuing.
- **Recheck a link** in **All History** if a file was written but the link check failed. Removing a history entry leaves the remote file intact.
- **Connect an editor** using the optional [PicGo-compatible local server](docs/setup.en.md#connect-an-editor-or-script). A response can indicate partial failure even when the HTTP status is 200.
- **Before publishing**, check the image, URL and alt text. Markdown and HTML include the original filename by default. See [privacy, migration and cleanup](docs/privacy.en.md).

## Try it without credentials

With Xcode installed, run the following commands from the repository root.

```bash
swift test
swift run PicWing --demo
```

The demo uses a sample image, simulated storage and a private clipboard. Its links use `demo.invalid`. Demo history and temporary Markdown copies are removed on normal exit.

`swift run PicWing` uses a separate development profile. A configured provider **will receive real uploads**. Add `--system-clipboard` only to test copying and pasting across apps. See the [contributing guide](CONTRIBUTING.md) for development and translation checks.

[Report an issue](https://github.com/xiiiblue/pic-wing/issues/new/choose) · [Report a vulnerability privately](https://github.com/xiiiblue/pic-wing/security/advisories/new) · [MIT license](LICENSE)
