# Privacy, migration and cleanup

For the PicWing 0.5.0 development snapshot. [简体中文](privacy.md) · [Back to the project](../README.en.md)

**Treat images that pass the public link check as public.** Look for faces, addresses, one-time codes and QR codes before uploading. A failed link check can still leave the file in storage.

## When does PicWing send images?

| Action | What happens |
| --- | --- |
| Open the menu bar panel | PicWing checks the clipboard locally and previews the first image. It refreshes the preview while the panel is open and releases it when you close the panel. Previewing alone sends nothing. |
| Click the clipboard upload button | PicWing uploads every image on the list. If the clipboard changes, it refreshes the preview and waits for another click. |
| Press `⌘⇧U` or upload from the right-click menu | This uploads the images on the clipboard immediately, without a preview. The shortcut is on by default in the packaged app. You can turn it off in **General & Security**. |
| Choose files, drop images or submit files from an editor | PicWing sends the processed images to your selected storage. Menu bar and shortcut uploads copy verified links unless the clipboard changed during the upload. The editor API returns links in its response. |
| Test storage | **Test Connection** checks the bucket or repository. **Upload & Verify** writes a file. Copy its path in the storage editor. **Local Server → Test Upload** also writes a file and adds it to History. |

After writing an image and when you recheck a link, PicWing requests the public URL or CDN URL without storage credentials. It may read the first bytes of the image. GitHub uploads create commits that include the upload path.

**Markdown conversion** previews the document locally. After you confirm, PicWing downloads selected remote images and uploads the selected images. Downloads connect directly to the source, bypassing proxies. Requests can include URL query parameters hidden in the preview. PicWing replaces image URLs in a copy and leaves the original document intact.

## Two checks before publishing

Open **Settings → Uploads**.

- **Use the filename as alt text** is on by default. Even a randomized URL can produce `![client-draft](https://img.example.org/a1849f42.png)`. Turn this off to leave alt text blank in newly copied Markdown and HTML, including links copied from History. Add a suitable description before publishing. Existing documents, filenames in History and naming templates stay unchanged. Remove `{filename}` from the template to keep filenames out of URLs.
- **Remove photo location data** is on by default. PicWing removes standard GPS fields from the upload copy. If it detects location data it cannot remove safely, it skips that image. The original file stays intact. Visible details, comments and other metadata may still reveal a location.

## Editors and the local token

**Local Server** is off by default. When enabled, it listens only on this Mac, at `127.0.0.1:36677` by default. The upload token is reusable across restarts. **Copy Token** places it on the clipboard. Share it only with trusted clients using the `X-PicGo-Secret` header. Allowing older clients to upload without a token lets other local apps submit file paths. Clipboard uploads always require a token.

**Skip the request if your script has no files.** With a valid token, an empty body, a whitespace-only body and `{"list":[]}` all trigger clipboard uploads by default. Turning off **Treat an empty PicGo file list as a clipboard upload** blocks only the last case.

## Move to another Mac or uninstall

Open **General & Security → Show in Finder**. The packaged app stores its data in `~/Library/Application Support/PicWing/`.

- `configuration.json` contains storage addresses, repository details, access key IDs, preferences and Keychain account names. S3 secret keys, GitHub tokens and the local upload token use the Keychain service `com.picwing.credentials`.
- `history.json` holds the latest 200 entries, including filenames, links and formatted output. `history.thumbnails/` stores previews. `history.pending.json` holds records awaiting a merge, without thumbnails. Keep these files private.

**Migration.** Wait for uploads to finish, disable Local Server and quit PicWing. Back up any existing data on the new Mac before moving the folder. Copy just the configuration file if you only need preferences and storage settings. This folder excludes Keychain secrets. Re-enter missing credentials, test your storage and configure editors with the new Mac’s local token.

**Cleanup.** Use **History → Clear History** to clear local records and thumbnails. Remove remote files separately. Earlier GitHub commits may still contain images. To uninstall, disable opening at login and Local Server, then quit. When ready, remove the app, its data folder and the matching Keychain entries.

**Rotate the local token.** Disable Local Server and quit PicWing. Remove only the `local-http-upload-token` account under the Keychain service above. Re-enable the server and update your clients.

## Running from source

`swift run PicWing` uses a private clipboard, the separate `PicWing-Development` data folder and the `com.picwing.credentials.development` Keychain service. The shortcut and server start disabled on a fresh setup. Configuring real storage enables real uploads. Use `swift run PicWing --system-clipboard` only when you intend to test with the system clipboard.

`swift run PicWing --demo` always uses a private clipboard and simulated storage. It skips remote downloads and keeps history and Markdown copies in a temporary folder that it removes on normal exit. Demo links won’t work in published documents.

Redact private paths, domains, credentials and images before reporting a problem. [Report security issues privately](../SECURITY.md).
