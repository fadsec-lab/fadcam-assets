# fadcam-assets

Binary assets for [FadCam](https://github.com/anonfaded/FadCam), downloaded on demand by
the app instead of being bundled in the APK.

**This is not an app release.** Do not download these files manually unless you are
debugging. The app fetches them, verifies the SHA-256 against a manifest shipped inside
the APK, and unpacks them into its own private storage.

## Quick start — if you just want everything

Download **`fadcam-assets-v1.0-all.zip`** from the release and unzip it. You get every
per-ABI bundle and both model graphs. This is for humans, mirrors, and offline setups; the
app itself never downloads this file, because it would mean fetching both ABIs and every
model regardless of the phone.

```
unzip fadcam-assets-v1.0-all.zip
├── opencv-5.1.0-arm64-v8a.zip
├── opencv-5.1.0-armeabi-v7a.zip
├── ffmpeg-kit-full-6.0.2-lts-arm64-v8a.zip
├── ffmpeg-kit-full-6.0.2-lts-armeabi-v7a.zip
├── rfdetr-nano-v1.0-graph-a.tflite
├── rfdetr-nano-v1.0-graph-b.tflite
└── LICENSES.zip
```

The `.zip` files each contain flat `.so` files. Unzipping them is only meaningful on the
device; on a desktop you just get a folder of shared libraries.

## What the app actually downloads

Only what the device can execute, one asset at a time, and only when you tap Download:

| Asset | arm64 | v7a | License |
|---|---|---|---|
| OpenCV (motion detection) | 11.95 MB | 9.75 MB | Apache-2.0 |
| ffmpeg-kit (Faditor, repair) | 11.99 MB | 11.43 MB | GPL-3.0 |
| RF-DETR Nano models | 53.62 MB | same | Apache-2.0 |

A typical arm64 phone therefore fetches about **77 MB total**, and only if it uses all
three features. Nothing downloads in the background and nothing downloads without a tap.

Per-ABI files exist precisely so a phone does not fetch code it cannot run. An arm64
device downloading both ABIs would waste 21 MB.

## Why the `.so` files are zipped but the models are not

| Payload | Raw | Zipped | Saving |
|---|---|---|---|
| OpenCV arm64 | 32.42 MB | 11.95 MB | **63%** |
| ffmpeg arm64 | 24.63 MB | 11.99 MB | **51%** |
| Models | 53.62 MB | 48.53 MB | 9.5% |

Shared libraries compress heavily (symbol tables, debug strings). `.tflite` holds
already-packed weights, so zipping a 46 MB model would need a 46 MB temp file *and* a
46 MB copy on disk for a 9.5% gain. Models ship raw, which also means the downloaded file
is already the verified artifact.

### Why every zip contains `libc++_shared.so`

Both OpenCV and ffmpeg need the C++ runtime, and once these libraries leave the APK
nothing else provides it (LiteRT does not depend on it). Each bundle carries its own copy
so it is self-contained. Both bundles use the **same** build — OpenCV's — so they can never
disagree about the runtime.

## Building the assets yourself

```bash
git clone https://github.com/fadsec-lab/fadcam-assets.git
cd fadcam-assets
./build-assets.sh /path/to/FadCam
```

It needs a FadCam checkout (for `app/libs/ffmpeg-kit-full-6.0-2.LTS.aar`), the OpenCV AAR
in the Gradle cache, and `models/` in this repo. Output lands in `dist/`.

Nothing is compiled or patched: the shared libraries are copied out of the AARs the app
already ships, so they are byte-identical. See [`BUILDING.md`](BUILDING.md) for provenance
and how the ffmpeg bundle was originally produced.

## Verifying a download

```bash
gh release download assets-v1.0 -p 'opencv-5.1.0-arm64-v8a.zip'
shasum -a 256 opencv-5.1.0-arm64-v8a.zip
```

Compare against `sha256` for that file in `manifest-v1.0.json`. The app does the same check
and refuses to load anything that does not match.

The checksum is published **here, alongside the binary**, and the app verifies against a
copy of this manifest **bundled inside the APK**. It never asks the server for a checksum
at download time, so a compromised host cannot serve both a malicious binary and a
matching checksum.

## Tag policy

Releases correspond to asset *sets*, not app versions: `assets-v1.0`, `assets-v1.1`, …

**A published tag is immutable.** It is never deleted, never force-pushed, and its files
are never replaced. Installed copies of the app pin these exact URLs, so removing one
breaks them permanently. Any change — a new model, an ffmpeg rebuild — becomes a new tag.

## Licensing

FadCam is GPL-3.0. Each component here is redistributable and the obligations are met:

- **OpenCV 5.1.0** — Apache-2.0, no source-offer obligation.
- **RF-DETR Nano** — Apache-2.0. Model from the
  [LiteRT community release](https://huggingface.co/litert-community/RF-DETR-Nano-LiteRT);
  architecture at [roboflow/rf-detr](https://github.com/roboflow/rf-detr).
- **ffmpeg-kit-full** — GPL-3.0, because it is built with `--enable-gpl --enable-x264`, which
  is compatible with FadCam's own GPL-3.0. Source availability is met by
  [`SOURCE-OFFER.md`](SOURCE-OFFER.md); the build is reproducible from
  [`BUILDING.md`](BUILDING.md).

Every license text for every library inside the ffmpeg bundle is in `LICENSES.zip`,
unmodified from the bundle.

### A note on patents

x264, x265 and FFmpeg contain algorithms that may be patent-encumbered in some
jurisdictions. This is a pre-existing property of shipping any H.264 encoder and is
unchanged by moving the binary out of the APK. Recorded so it is not overlooked; not legal
advice.
