<div align="center">

# Pagehum

**Your reading list, read aloud. On your Mac and iPhone, with speech generated on your device.**

Listen to web articles, PDFs, and research papers with local Kokoro voices, or turn any text into audio from the Mac terminal.

[![SwiftUI](https://img.shields.io/badge/Built_with-SwiftUI-blue)](#build-the-app)
[![Kokoro + MLX](https://img.shields.io/badge/Speech-Kokoro_%2B_MLX-purple)](#how-it-works)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-green.svg)](LICENSE)

**[Download for Mac](https://github.com/Mieraidihaimu/pagehum/releases/download/v0.2.0/Pagehum-0.2.0-macOS-arm64.app.zip)** · [Hear a voice sample](https://github.com/Mieraidihaimu/pagehum/releases/download/v0.1.0/pagehum-sample.m4a) · [Download CLI](https://github.com/Mieraidihaimu/pagehum/releases/tag/v0.1.0) · [Build from source](#build-the-app)

</div>

<!-- TODO: Record a short Mac demo GIF (import an article or PDF, start listening, show highlighted text) and place it here. No demo GIF exists in the repo yet. -->

<!-- TODO: Add Mac app screenshots here. The images below are existing iPhone screenshots, not Mac captures. -->

<p align="center">
  <img src="docs/screenshots/add.png" width="240" alt="Adding an article or PDF to Pagehum on iPhone" />
  <img src="docs/screenshots/library.png" width="240" alt="Pagehum listening library on iPhone" />
  <img src="docs/screenshots/listen.png" width="240" alt="Pagehum reading an article aloud with highlighted text on iPhone" />
</p>

<p align="center"><em>iPhone screenshots. Mac screenshots are still needed.</em></p>

## Why Pagehum

- **Listen to papers, not just plain text.** Current source can browse arXiv papers and import PDFs. Pagehum reads two-column layouts left column first and can skip numbered citations. Click a word in the original PDF to listen from that sentence.
- **Keep your reading queue.** Import web articles, discover tech blogs from Hacker News, Lobsters, and direct feeds, and keep articles and PDFs in a searchable library and listening queue.
- **Generate speech locally.** Kokoro runs on Apple's MLX framework, with no speech API key or cloud TTS service. Importing web content and downloading voice models use the network.
- **Export audio from the terminal.** Convert text, files, clipboard contents, or article URLs to M4A or WAV.

The latest prebuilt Mac app is **Pagehum 0.2.0** from 18 November 2026. Features added on `main` after that build — including arXiv browsing, two-column PDF reading, original-PDF listening, Audio-Clean citation skipping, and library backup — currently need a [source build](#build-the-app) until a newer Mac release is published.

## Get started

Pagehum for Mac requires **Apple Silicon (M1 or later) and macOS 15.6 or later**.

1. [Download Pagehum 0.2.0 for Mac](https://github.com/Mieraidihaimu/pagehum/releases/download/v0.2.0/Pagehum-0.2.0-macOS-arm64.app.zip) (20.0 MB), unzip it, and move **Pagehum.app** to **Applications**. A SHA-256 checksum is on the [release page](https://github.com/Mieraidihaimu/pagehum/releases/tag/v0.2.0).
2. Open the app. This early prerelease is ad hoc signed and not notarized, so macOS may block it. If you trust the download, use **System Settings → Privacy & Security → Open Anyway**. See [Apple's first-launch instructions](https://support.apple.com/en-us/102445).
3. Add an article, PDF, or pasted text and start listening with a built-in system voice. For Kokoro voices, select **Download natural voices** in Pagehum Settings.

**iPhone:** the iOS app targets iOS 18.6 or later and currently has to be [built from source](#build-the-app). There is no App Store release yet, and libraries move between devices through manual backups rather than automatic sync.

**Mac command line:** [download the 0.1.0 CLI](https://github.com/Mieraidihaimu/pagehum/releases/tag/v0.1.0) (315.4 MB, includes voice models, unsigned and not notarized). Keep the extracted `pagehum` directory together and run these commands inside it:

```sh
./pagehum voices
./pagehum generate --text "Your reading list, read aloud." -o hello.m4a
```

## What you can do

- **Listen to your reading list.** Import a web article, PDF, or pasted text into the app.
- **Browse arXiv papers.** Open **Add → Browse arXiv papers**. **Top** shows the current month’s papers from [Hugging Face](https://huggingface.co/papers), with the most upvoted papers first. **Classics** offers a small selection in AI and physics. Search the collection by title, author or arXiv ID, expand a summary, then choose **Download PDF** to save and open the paper in Pagehum. In-app arXiv imports support PDFs up to 64 MB with selectable text.
- **Listen to research papers.** Choose a PDF with selectable text. Pagehum detects two-column layouts, reads the left column first, and joins sentences across lines and pages. Audio-Clean skips numbered citations during speech. Scans need text recognition before import.
- **Read along.** Use the reader, playback controls, and text highlighting.
- **Check figures while listening.** Newly imported PDFs open in **Original PDF**. Tap or click a word to play from that sentence. Choose **Reader** for the extracted text or **Split** in a wide window to compare both. Turn off **Follow playback** with the arrow button to zoom in on a graph without the page scrolling away. Turn it back on to return to the current sentence.
- **Keep a library and queue.** Search saved content and choose what plays next.
- **Back up your library.** Export and import saved posts, reading progress, favorites, and listening history from Settings → Library Backup. Audio and voice models are excluded.
- **Discover tech blogs.** Choose Hacker News, Lobsters, or direct feeds from GitHub Engineering, Cloudflare Engineering, Julia Evans, and Martin Fowler. Preview articles before saving them or import several in one tap.
- **Export audio from your Mac.** Feed the CLI text, a file, stdin, or an article URL; get M4A or WAV.
- **Choose English voices.** The CLI supports American and British English voice styles and lists them with `pagehum voices`.

### Local storage

Open **Settings → Storage** to see how much space each category uses.

- **Offline Audio** lists saved articles and their sizes across all saved voices. Choose **Select** to delete individual saves or select all. Audio in use or in the listening queue stays protected.
- **Playback cache** holds temporary speech and timing files. Clearing it leaves saved audio and documents intact. Pagehum rebuilds the cache as you listen.
- **Stored PDFs** lists original PDF copies by size. Remove one or all copies while keeping the extracted text, listening position and offline audio. Your source files stay untouched.

Open **Browse arXiv papers → Saved** to read a downloaded PDF offline or download a removed copy again. If the paper’s text has changed, Pagehum keeps your existing text and position. For a PDF imported from your device, reimport the original file to restore the page view.

| Component | Requirements |
| --- | --- |
| macOS app and CLI | Apple Silicon, macOS 15.6+, Xcode 26.1+ with the Metal toolchain |
| iOS app | Physical device with MLX support; app target is iOS 18.6+ |
| Bundled iOS share extension | iOS 18.6+, matching the app |

MLX speech generation does not run in the iOS Simulator; there the app falls back to Apple's built-in voices.

### Build the app

1. Open Xcode once to finish setup. Install the Metal toolchain if needed.

   ```sh
   xcodebuild -downloadComponent MetalToolchain
   ```

2. Clone the source and run the model setup script from the repository root. A standard Git clone contains the source code. The Kokoro model and voice files are downloaded separately.

   ```sh
   git clone https://github.com/Mieraidihaimu/pagehum.git
   cd pagehum
   ./scripts/download-models.sh
   ```

   The script downloads about **342 MB** from this repository's `kokoro-v1.0` release, or from a pinned upstream revision if that is unavailable. It verifies SHA-256 checksums and saves `kokoro-v1_0.safetensors` and `voices.npz` in `Resources/`. Debug app builds and the CLI package use those files. If Xcode reports a missing model resource, rerun the script from the checkout you are building. It reuses files that pass verification.

3. Open the project in Xcode.

   ```sh
   open Pagehum.xcodeproj
   ```

4. Select **Pagehum-macOS** and **My Mac**, or **Pagehum-iOS** and an iPhone simulator or connected iPhone. Press **⌘R** to build and run. If Xcode asks for signing, select your team under **Signing & Capabilities**. For a physical iPhone, set your own bundle identifiers for the app and share extension and configure the same app group in both targets and their Swift code. See [compatibility notes for development installs](CONTRIBUTING.md#compatibility).

To build the app without downloading model files first, choose **Release** under **Product → Scheme → Edit Scheme → Run → Info**. Release builds use system voices until you select **Download natural voices** in Pagehum Settings on a supported device.

### Verify the iPhone release

```sh
./scripts/verify-ios.sh
```

This runs the iPhone simulator regression suite, builds an unsigned device Release archive,
and checks its packaging. Debug voice weights are excluded for this test run, so no model
asset download is needed. Install an iPhone simulator runtime and the Metal toolchain in Xcode.
The same checks run in GitHub Actions. See [iPhone release preparation](docs/IOS_RELEASE.md)
for physical-device checks and TestFlight signing.

Sharing a web link saves it for import when you next open Pagehum. The extension confirms
that it saved the link; it does not launch the app. Failed imports keep the link available for retry.

### Back up or transfer your library

On iPhone and Mac, open **Settings → Library Backup → Export Library Backup** to save a
JSON file. Choose iCloud Drive in the file picker to make it available on another device,
then use **Import Library Backup** there. Import previews the record counts before merging
and pauses playback when you confirm.

The backup includes saved article/PDF text, source links or PDF names, dates, favorites,
completion status, sentence/text resume positions, and daily listening totals. It excludes
audio files, voice weights, original PDF files, playback queues, and device preferences.
Backups contain your saved text and history, so store them somewhere you trust.

Import preserves existing posts and matches on source type, source URL/name, and exact text.
Matching posts keep the most recently played progress, the earliest added date, and favorites
from either library. A changed article body is kept separately so resume offsets stay valid.
For overlapping days, import keeps the higher listening total instead of adding totals;
repeated imports do not double-count, but independent listening on two devices is not summed.
Files are versioned and limited to 50 MB. See [backup format and iCloud notes](docs/LIBRARY_BACKUP.md).

Automatic iCloud/CloudKit sync is not enabled. Apple's free Personal Team provisioning does
not support app-level iCloud; it requires [Apple Developer Program membership](https://developer.apple.com/help/account/membership/program-enrollment/).
Saving a backup to iCloud Drive through the system file picker works without adding iCloud
capabilities to Pagehum.

### Use the command line

Run `./scripts/download-models.sh` before building the CLI from source if you skipped the model setup above.

```sh
./scripts/build-cli.sh
export PATH="$PWD/.build/pagehum-cli:$PATH"

pagehum voices
pagehum generate --text "Your reading list, read aloud." -o hello.m4a
pagehum generate --file notes.txt --quality high -o notes.m4a
pagehum generate --url "https://example.com/article" -o article.m4a
pbpaste | pagehum generate --stdin -o clipboard.wav
```

The default export is 24 kHz mono AAC at a target 48 kbps. Compact and high quality presets use 32 and 64 kbps; WAV exports 16-bit PCM. Keep the entire `.build/pagehum-cli` directory together when moving the tool: its model bundle, package resources, and frameworks are required.

See the [CLI guide](docs/CLI.md) for all options and verification commands.

## How it works

```text
Article URL / PDF / text           Text / file / stdin / URL
           │                                 │
     Native SwiftUI reader              pagehum CLI
           │                                 │
           └────────── SpeechCore ────────────┘
                            │
                       Kokoro + MLX
                            │
                  Local playback / audio export
```

`Pagehum/` contains the app and reader, `PagehumCLI/` contains export commands, and the `Packages/SpeechCore` Swift package is the only code that depends on Kokoro and MLX; the app reaches it through a small `SpeechEngine` interface. `PagehumShare/` handles iOS sharing.

## Current limits

- Web extraction can fail on dynamic, blocked, or non-article pages. It does not bypass login or paywalls.
- Tech blog discovery runs on request.
- English is the supported CLI language set. Voice quality and pronunciation depend on the model and input.
- This is an early project. See [contribution and test notes](CONTRIBUTING.md) before working on playback or packaging.

## Contributing

Bug reports, reader improvements, accessibility work, and reproducible playback fixes are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), or [open an issue](https://github.com/Mieraidihaimu/pagehum/issues) describing what you tried and what happened.

If Pagehum helps you get through your reading list, a star helps others discover it.

## Credits and license

Pagehum builds on [mlalma/KokoroTestApp](https://github.com/mlalma/KokoroTestApp). It extends that foundation with a reading library, article extraction, listening queues, a desktop interface, and CLI audio export.

Thanks to [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M), [Kokoro iOS](https://github.com/mlalma/kokoro-ios), [MLX Swift](https://github.com/ml-explore/mlx-swift), [MisakiSwift](https://github.com/mlalma/MisakiSwift), [MLXUtilsLibrary](https://github.com/mlalma/MLXUtilsLibrary), and [Swift Argument Parser](https://github.com/apple/swift-argument-parser). The reader includes Mozilla Readability and DOMPurify with their license files.

Pagehum source is licensed under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for provenance; dependencies and model assets retain their respective licenses.
