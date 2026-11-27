# Source code offer — GPL-3.0

The `ffmpeg-kit-full-6.0.2-lts-<abi>.zip` assets in this repository contain
**GPL-3.0** binaries. They are built with `--enable-gpl --enable-x264`, which makes
the whole bundle subject to GPL-3.0.

FadCam itself is licensed **GPL-3.0**, so this combination is compatible. The
obligation is not permission to redistribute — it is **source availability**, which
this document satisfies as required by GPL-3.0 §6.

## What is being offered

The complete corresponding source code for every GPL-covered component compiled
into the ffmpeg bundle, at these exact revisions.

## Primary source — the build itself

Everything needed to reproduce the binaries is here:

| Component | Location | Revision |
|---|---|---|
| ffmpeg-kit (build system + JNI wrapper + patches) | <https://github.com/fadsec-lab/ffmpeg-kit-16KB> | `d633c47ca4b47acfc07542e9566b04dfe061af82` |
| its upstream fork parent | <https://github.com/AliAkhgar/ffmpeg-kit-16KB> | parent of the above |
| original project (archived) | <https://github.com/arthenica/ffmpeg-kit> | archived Jan 2025 |

The exact build command is in [`BUILDING.md`](BUILDING.md). Running it against the
pinned commit reproduces the published binaries.

## Libraries compiled into the bundle

Every one of these is fetched by the ffmpeg-kit build script from an
`arthenica`-maintained mirror at a pinned tag or commit. The pins below are read
directly from `scripts/source.sh` at commit `d633c47`, so they are exact.

| Library | License | Source repo | Pinned at |
|---|---|---|---|
| FFmpeg 6.0 | LGPL-2.1+ / GPL-2.0+ as configured | <https://github.com/arthenica/FFmpeg> | tag `n6.0` |
| x264 | GPL-2.0-or-later | <https://github.com/arthenica/x264> | `eaa68fad9e5d201d42fde51665f2d137ae96baf0` |
| openssl | Apache-2.0 | <https://github.com/arthenica/openssl> | tag `openssl-3.1.1` |
| freetype | FTL / GPL-2.0 | <https://github.com/arthenica/freetype2> | tag `VER-2-13-0` |
| lame | LGPL-2.0 | <https://github.com/arthenica/lame> | tag `RELEASE__3_100` |
| libiconv | LGPL-2.1 | <https://github.com/arthenica/libiconv> | tag `v1.17` |
| libtheora | BSD-3-Clause | <https://github.com/arthenica/theora> | tag `v1.1.1` |
| libvorbis | BSD-3-Clause | <https://github.com/arthenica/vorbis> | tag `v1.3.7` |
| libvpx | BSD-3-Clause | <https://github.com/arthenica/libvpx> | tag `v1.13.0` |
| libwebp | BSD-3-Clause | <https://github.com/arthenica/libwebp> | tag `v1.3.1` |
| opus | BSD-3-Clause | <https://github.com/arthenica/opus> | tag `v1.4` |
| soxr | LGPL-2.1 | <https://github.com/arthenica/soxr> | tag `0.1.3` |
| zimg | WTFPL / LGPL-2.1 | <https://github.com/arthenica/zimg> | tag `release-3.0.5` |
| libpng | libpng-2.0 | <https://github.com/arthenica/libpng> | tag `v1.6.40` |
| libjpeg-turbo | IJG / BSD-3-Clause | <https://github.com/arthenica/libjpeg-turbo> | tag `3.0.0` |
| smart-exception-java | Apache-2.0 | <https://github.com/arthenica/smart-exception-java> | Gradle dependency |

The mirrors are the ones `arthenica` used for the official builds; they are what
the build script actually clones, which is why they are listed instead of the
upstream projects. Pinning by tag or commit is part of `scripts/source.sh` in the
source above — not an assumption in this document.

To re-derive this table yourself:

```bash
curl -s https://raw.githubusercontent.com/fadsec-lab/ffmpeg-kit-16KB/d633c47/scripts/source.sh \
  | grep -E 'SOURCE_REPO_URL|SOURCE_ID|SOURCE_TYPE'
```

## License texts

Every license text shipped inside the ffmpeg-kit AAR is included unmodified in
[`LICENSES.zip`](LICENSES.zip) in the same release as the binaries. That is
`res/raw/license*.txt` and `res/raw/source.txt` from the AAR.

## Written offer

If you prefer source on physical media, or a link is unreachable, open an issue at
<https://github.com/fadsec-lab/fadcam-assets/issues> and a copy will be provided.
This offer is valid for as long as the release remains published, and in any case
for at least three years from the release date, per GPL-3.0 §6(b).

## What is not covered here

- **OpenCV** — Apache-2.0, no source-offer obligation.
- **RF-DETR Nano models** — Apache-2.0, no source-offer obligation.

## A note on patents

x264, x265 and FFmpeg include algorithms that may be patent-encumbered in some
jurisdictions. Redistributing them is unaffected by GPL-3.0; patent licensing is a
separate matter. This is recorded for completeness and is not legal advice.
