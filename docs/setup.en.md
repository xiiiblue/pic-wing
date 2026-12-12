# Upload your first image with PicWing

For the PicWing 0.5.0 development snapshot. [Privacy and cleanup](privacy.en.md) · [Back to the project](../README.en.md)

Start with a small image you can make public. Set up either [Cloudflare R2](#cloudflare-r2) or [GitHub](#github), then [verify the upload](#verify-the-upload). Once it works, you can [connect an editor or script](#connect-an-editor-or-script).

Click the wing in the macOS menu bar and choose **Add Storage**. If you already have a destination, open **Settings → Storage → Add Storage**.

## Cloudflare R2

Use a bucket dedicated to public images. Check its contents before enabling public access.

1. In Cloudflare, copy the **S3 API endpoint** for your bucket. A typical endpoint is `https://<account-id>.r2.cloudflarestorage.com`. Buckets in a specific jurisdiction have their own endpoint.
2. Create an R2 API token with **Object Read & Write** scoped to the target bucket. Keep the **Access Key ID** and **Secret Access Key** together. [Cloudflare’s S3 credentials guide](https://developers.cloudflare.com/r2/api/tokens/) covers permissions and jurisdictional endpoints.
3. In the bucket settings, connect a custom domain such as `https://img.example.org`. For testing, you can enable the rate-limited `r2.dev` development URL instead. See [Cloudflare’s public bucket guide](https://developers.cloudflare.com/r2/buckets/public-buckets/).
4. Select **Cloudflare R2** in PicWing and fill out the form.

<img src="images/setup-r2-en.png" alt="Cloudflare R2 settings with separate fields for the S3 endpoint and public URL" width="560">

| Field | What to enter |
| --- | --- |
| Endpoint | The S3 API endpoint used to write files. Enter the bucket name separately. |
| Region | Leave this set to `auto`. |
| Bucket | Just the bucket name, such as `my-images`. |
| Public URL (required) | The custom domain or development URL readers can open without signing in. |
| Access Key ID and Secret Access Key | The S3 credentials from step 2. PicWing saves the secret in macOS Keychain when you save the configuration. |

If **Test Connection** fails, check the endpoint, bucket name and access scope. This test tries to list objects. On S3-compatible services, a write-only key may still work with **Upload & Verify**.

## GitHub

Choose a public repository for images and an existing branch that accepts commits. Each upload creates a commit. Removing an image later may leave it in the repository history.

1. In GitHub, open **Settings → Developer settings → Personal access tokens → Fine-grained tokens**. Create a token for the repository owner, choose an expiration date and limit repository access to the image repository. An organization may need to approve it. See [GitHub’s token guide](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens).
2. Grant **Contents → Read and write** under repository permissions. Generate the token and keep it private. See [GitHub’s file upload permissions](https://docs.github.com/en/rest/repos/contents#create-or-update-file-contents).
3. Choose **GitHub** in PicWing, or **GitHub Repository** in the menu for additional storage.

<img src="images/setup-github-en.png" alt="GitHub storage settings with fields for repository, branch and personal access token" width="560">

| Field | What to enter |
| --- | --- |
| Repository | `owner/repo` without the website address or `.git` suffix. |
| Branch | The exact branch name, such as `main`. |
| GitHub Personal Access Token | Your fine-grained token. PicWing stores it in Keychain when you save. |
| Advanced → Repository Path Prefix | Optional folder, such as `images`. |
| Advanced → Public URL / CDN | Leave blank to use GitHub’s raw file links. For a CDN, enter the base URL for the repository and branch. |

PicWing appends the path prefix automatically. With `images` as the prefix, `https://img.example.org` as the base and `2026/12/photo.png` as the object key, readers get `https://img.example.org/images/2026/12/photo.png`. Including `images` in both fields would repeat the folder name.

**Test Connection** checks access to repository information. If writing fails, check the token’s repository scope, contents permission, selected branch and branch rules.

## Verify the upload

1. Click **Upload & Verify**. PicWing writes a real test image and requests its public URL without your storage credentials. A successful write alone does not mean readers can see it.
2. **Before closing the form**, click **Copy Path**. Find the test image under `picwing-test/` in your bucket or repository, after any GitHub path prefix. This test stays out of upload history. Use the copied path to remove it from storage when you’re done.
3. When **Test image uploaded and public link verified** appears, click **Save**.
4. Return to the menu bar and select the destination at the top. Set the copy format to **URL**, then click **Choose Images** or drop a file on the panel.
5. Open the copied link in a private browser window while signed out. For writing, switch to Markdown or HTML and copy the link again from **All History**.

When running from source, `swift run PicWing` uses a private clipboard by default. Open a record’s menu in **All History** and select **Open Link in Browser**. Run `swift run PicWing --system-clipboard` to test copying into other apps. Demo mode only simulates uploads.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| **Uploaded · Check link** | The file exists. Check public access and the URL path. Ensure R2 serves the correct bucket or GitHub serves the correct branch. Never put a token in the public URL. Choose **Recheck** in History to verify again without uploading. |
| **Incomplete** | Fix the reported problem and retry only missing items. If the request timed out, check storage first to avoid duplicates. |
| **Done**, but no copied link | PicWing preserves clipboard changes made during uploads. Copy the link from **All History**. Editor uploads return URLs in the response. |
| The domain changed | In a record’s menu choose **Verify with Current Domain…**, compare both addresses and click **Verify and Update**. This requires a saved object key and the original storage location. Update published posts separately. |

If you want to keep filenames private, check both the URL template and **Settings → Uploads → Use the filename as alt text**. See [what PicWing sends and saves](privacy.en.md).

## Connect an editor or script

Open **Settings → Local Server** and turn on the service. **Check Connection** tests only the local endpoint. **Test Upload** writes an image to the current destination and adds it to History.

In your PicGo Server client, set the URL to `http://127.0.0.1:36677/upload`. If you changed the port in PicWing, update the URL to match. Click **Copy Token** in PicWing and send the value in the `X-PicGo-Secret` header. Keep this token separate from your storage credentials.

The optional compatibility switch for older clients lets other apps on this Mac upload local files without a token. Clipboard uploads always require a token.

To test in macOS Terminal with zsh, run `read -rs PICWING_UPLOAD_TOKEN`, paste the local token and press Return. Replace the example paths with files you can share.

```bash
printf 'X-PicGo-Secret: %s\n' "$PICWING_UPLOAD_TOKEN" |
  curl --noproxy '*' -sS -H @- -H 'Content-Type: application/json' \
    --data-binary '{"list":["/absolute/path/a.png","/absolute/path/b.jpg"]}' \
    'http://127.0.0.1:36677/upload'
unset PICWING_UPLOAD_TOKEN
```

**Skip the request if there are no files.** With a valid token, an empty or whitespace-only body uploads the clipboard. By default, `{"list":[]}` does too. Turning off **Treat an empty PicGo file list as a clipboard upload** makes the empty list return HTTP 400.

Check `success` even for HTTP 200. On success, `result` contains URLs in input order. Here both files were written, but only the first URL passed verification.

```json
{
  "success": false,
  "result": [],
  "message": "One link needs checking",
  "uploaded": [
    {"index": 0, "url": "https://img.example.org/a.png"},
    {"index": 1, "url": "https://img.example.org/b.jpg", "linkWarningCode": "networkError", "linkWarning": "Try again later."}
  ]
}
```

Read the zero-based `uploaded[].index` values before retrying. In this example, recheck the second link in History. Uploading either file again could create a duplicate.

| `linkWarningCode` | Next step |
| --- | --- |
| `networkError` or `checkCancelled` | Recheck the existing URL later. |
| `unreadableLink` | Check anonymous access, the path and the CDN. |
| `validationUnavailable` | The provider lacks a link check. Verify the URL in History. |

Older versions may only return `linkWarning`. Keep the message for the user and avoid matching English or Chinese wording in code. HTTP 401 indicates a token problem. For HTTP 403, check whether the client sends browser-origin headers or requests the clipboard without a token.

The local HTTP protocol has automated tests. End-to-end behavior with specific Typora and Obsidian versions remains unverified. Further guides in Chinese cover [R2](r2.md), [GitHub](github.md), [troubleshooting](help.md) and [PicGo editor integration](picgo.md).
