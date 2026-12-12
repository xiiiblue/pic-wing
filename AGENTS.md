# PicWing agent notes

- Use `swift test` for the complete verification suite.
- Use `swift build --target PicWingApp` for a fast debug compile of the app target.
- Use `./Scripts/package-app.sh` to produce a Release `.app` bundle in `dist/PicWing.app`.
- Do not add third-party AWS SDKs; SigV4 is implemented in `PicWingCore` with CryptoKit.
- Do not store provider secrets in `AppConfiguration` or test fixtures; use `KeychainStore` account references.
- 修改中文界面或英文翻译后，同步两份`Localizable.strings`，运行`python3 Scripts/check-project.py`和[中英文测试](CONTRIBUTING.md)。
- 无账号试用请用`swift run PicWing --demo`。运行打包版会使用正式配置、历史和钥匙串。
