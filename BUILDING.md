# Provenance of the published binaries

This document records how the files in `assets/` were originally produced, so they can be
rebuilt years from now without guessing. **It is not part of the normal workflow.**

The normal workflow is `./build-assets.sh` from the repo root, which verifies the committed
binaries and regenerates the manifest. It never rebuilds them: every installed app pins the
published SHA-256, so silently changing a shipped binary would break every user. A rebuild
is a deliberate, versioned event that produces a new tag.

Read on only if you need to reproduce or re-derive a binary from source.

---

## Building the ffmpeg-kit bundle

The `ffmpeg-kit-full-6.0.2-lts-<abi>.zip` assets are produced by this recipe,
verbatim, from a pinned commit. It is recorded so the binaries can be rebuilt
years from now without guessing.

Nothing in this repository was patched or hand-modified after the build. The
files in the zip are copied straight out of the AAR that the build produces.

## Source

| | |
|---|---|
| Fork used | [`fadsec-lab/ffmpeg-kit-16KB`](https://github.com/fadsec-lab/ffmpeg-kit-16KB) |
| Pinned commit | `d633c47ca4b47acfc07542e9566b04dfe061af82` |
| Commit date | 2025-12-16 |
| Commit message | `fix: update NDK version to r27 and allow missing dependencies in build script` |
| Upstream fork parent | [`AliAkhgar/ffmpeg-kit-16KB`](https://github.com/AliAkhgar/ffmpeg-kit-16KB) |
| Original project | [`arthenica/ffmpeg-kit`](https://github.com/arthenica/ffmpeg-kit) (archived Jan 2025) |
| FFmpeg version | 6.0 |
| ffmpeg-kit version | 6.0-2.LTS |
| NDK | r27 (`27.3.13750724`) |
| NDK API level | 28 |
| ABIs | `arm64-v8a`, `armeabi-v7a` (no x86) |
| Output | `fadcam-assets` → `ffmpeg-kit-full-6.0.2-lts-<abi>.zip` |
| Transitive dep | `com.arthenica:smart-exception-java` (already a Gradle dep of the app) |

The fork exists because upstream was archived and its prebuilt binaries were
removed from Maven Central (`com/arthenica/ffmpeg-kit-full/` returns 404).

## Build command

```bash
git clone https://github.com/fadsec-lab/ffmpeg-kit-16KB.git
cd ffmpeg-kit-16KB
git checkout d633c47ca4b47acfc07542e9566b04dfe061af82

JAVA_HOME=<jdk17> \
ANDROID_SDK_ROOT=$SDK \
ANDROID_NDK_ROOT=$SDK/ndk/27.3.13750724 \
./android.sh \
  --disable-x86 --disable-x86-64 --disable-arm-v7a-neon \
  --enable-openssl --enable-freetype --enable-lame --enable-libiconv \
  --enable-libtheora --enable-libvorbis --enable-libvpx --enable-libwebp \
  --enable-opus --enable-soxr --enable-libpng --enable-jpeg --enable-zimg \
  --enable-x264 --enable-gpl --enable-android-media-codec \
  --api-level=28
```

The AAR appears at:

```
prebuilt/bundle-android-aar/ffmpeg-kit/ffmpeg-kit.aar
```

(Confirmed from `android.sh` line 393–396 of the pinned commit: it copies
`android/ffmpeg-kit-android-lib/build/outputs/aar/ffmpeg-kit-release.aar` to
`${BASEDIR}/prebuilt/$(get_aar_directory)/ffmpeg-kit/ffmpeg-kit.aar`. The FadCam
repository renames it to `ffmpeg-kit-full-6.0-2.LTS.aar` when vendoring it under
`app/libs/`.)

## From AAR to zip

The published zip is not the AAR. It is the AAR's `jni/<abi>/` shared objects,
re-zipped flat (no directory structure):

```bash
unzip -q ffmpeg-kit.aar 'jni/*' -d aar
cd aar/jni/arm64-v8a
cp libav*.so libsw*.so libffmpegkit*.so <stage>/
# see the note below about libc++_shared.so
cd <stage> && zip -9 ../ffmpeg-kit-full-6.0.2-lts-arm64-v8a.zip ./*.so
```

Ten `.so` files per ABI:

```
libavcodec.so  libavdevice.so  libavfilter.so  libavformat.so  libavutil.so
libswresample.so  libswscale.so
libffmpegkit.so  libffmpegkit_abidetect.so  libc++_shared.so
```

### One deliberate substitution

`libc++_shared.so` inside the published ffmpeg zips is **OpenCV's** copy, not the
one from the ffmpeg AAR. The two AARs ship different builds of it (clang 18.0.4
versus 18.0.3), and both work with both libraries — verified on device
(`FFmpegKit.execute("-version")` returns 0).

One shared build is used for both bundles so they can never disagree about the
C++ runtime. If you rebuild, take `libc++_shared.so` from `opencv-5.1.0.aar`
(`org.opencv:opencv:5.1.0`) rather than from the ffmpeg AAR, and keep it identical
in the OpenCV bundle.

## Properties of the published binaries

| Property | Value | How it was checked |
|---|---|---|
| ELF alignment, arm64 | `p_align = 0x4000` on every `.so` | `llvm-readelf -l` on each file |
| ELF alignment, v7a | `p_align = 0x1000` for OpenCV's two; `0x4000` for ffmpeg's | same |
| Mutable / writable? | Loaded read-only (`setReadOnly()` before `System.load`) | app-side |
| `.note.android.ident` | `api=28`, `ndk=r27d`, `build=13750724` | `llvm-readelf -n` |
| `--enable-gpl` | yes, `libx264` present | symbol check |

16 KB alignment is only required for **64-bit** ABIs, so the v7a files being
4 KB aligned is expected and harmless.

## Why the app needs no patched loader

`System.load(absolutePath)` makes a library resident under its soname. ffmpeg-kit's
own `NativeLoader` then calls `System.loadLibrary("avcodec")` and friends, and the
dynamic linker resolves those to the already-resident copies.

So the AAR is used exactly as built, with no changes to `NativeLoader`. This was
verified on device with the libraries absent from the APK entirely, so nothing
could be satisfied from a bundled copy. The only requirement is load order:
`libc++_shared.so` first, then leaves, then roots.
