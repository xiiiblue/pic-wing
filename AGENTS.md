# PicWing agent notes

- Use `swift test` for the complete verification suite.
- Use `swift build --target PicWingApp` for a fast debug compile of the app target.
- Use `./Scripts/package-app.sh` to produce a Release `.app` bundle in `dist/PicWing.app`.
- Do not add third-party AWS SDKs; SigV4 is implemented in `PicWingCore` with CryptoKit.
- Do not store provider secrets in `AppConfiguration` or test fixtures; use `KeychainStore` account references.
