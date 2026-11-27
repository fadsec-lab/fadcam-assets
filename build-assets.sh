#!/usr/bin/env bash
# Builds every asset published for FadCam, plus one all-in-one zip.
#
# Nothing here compiles or patches a binary. Shared libraries are copied straight out of
# the AARs the app already ships, so every byte is identical to what the app runs. The one
# intentional substitution is libc++_shared.so, documented below.
#
# Usage:
#   ./build-assets.sh                 # expects the FadCam checkout as a sibling
#   ./build-assets.sh /path/to/FadCam
#
# Output goes to ./dist/, which is git-ignored. Attach its contents to a release.
#
# Reproducibility: file timestamps are normalised, so rebuilding with this script gives
# byte-identical zips to each other. They will NOT be byte-identical to an older published
# tag, because zip records a timestamp and the original upload used its own. That is why a
# rebuild always goes to a NEW tag: the shipped manifest pins the hashes of the files that
# were actually published, and replacing them under the same tag would break every install.
# ./build-assets.sh writes a fresh manifest-v1.0.json next to the binaries, so a new tag is
# self-consistent.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/dist"
FADCAM="${1:-$HERE/../../FadCam}"

FFMPEG_AAR="$FADCAM/app/libs/ffmpeg-kit-full-6.0-2.LTS.aar"
OPENCV_AAR="$(find "${HOME}/.gradle/caches/modules-2/files-2.1/org.opencv/opencv" \
  -name 'opencv-5.1.0.aar' 2>/dev/null | head -1)"
MODELS="$HERE/models"

echo "FadCam checkout : $FADCAM"
echo "opencv AAR      : ${OPENCV_AAR:-<not found>}"
echo

[[ -f $FFMPEG_AAR ]] || { echo "MISSING $FFMPEG_AAR"; echo "Pass the FadCam checkout path as \$1."; exit 1; }
[[ -n $OPENCV_AAR && -f $OPENCV_AAR ]] || {
  echo "MISSING opencv-5.1.0.aar in the Gradle cache."
  echo "Run a Full build once so Gradle downloads it, or pass it in."; exit 1; }
[[ -f $MODELS/rfdetr_nano_graph_a.tflite ]] || { echo "MISSING models/rfdetr_nano_graph_a.tflite"; exit 1; }
[[ -f $MODELS/rfdetr_nano_graph_b.tflite ]] || { echo "MISSING models/rfdetr_nano_graph_b.tflite"; exit 1; }

EXTRACT="$(mktemp -d)"
trap 'rm -rf "$EXTRACT"' EXIT

rm -rf "$OUT"
mkdir -p "$OUT"

unzip -q -o "$FFMPEG_AAR" 'jni/*' 'res/raw/*' -d "$EXTRACT/ffmpeg"
unzip -q -o "$OPENCV_AAR" 'jni/*' -d "$EXTRACT/opencv"

build_opencv() {
  local abi="$1" outfile="$2"
  local stage="$EXTRACT/opencv-$abi"
  mkdir -p "$stage"
  cp "$EXTRACT/opencv/jni/$abi/libopencv_java5.so" "$stage"/
  cp "$EXTRACT/opencv/jni/$abi/libc++_shared.so" "$stage"/
  ( cd "$stage" && TZ=UTC touch -t 198001010000 ./*.so && zip -9 -q -j "$OUT/$outfile" ./*.so )
  echo "  built $outfile"
}

build_ffmpeg() {
  local abi="$1" outfile="$2"
  local stage="$EXTRACT/ffmpeg-$abi"
  mkdir -p "$stage"
  cp "$EXTRACT/ffmpeg/jni/$abi"/libav*.so "$stage"/
  cp "$EXTRACT/ffmpeg/jni/$abi"/libsw*.so "$stage"/
  cp "$EXTRACT/ffmpeg/jni/$abi"/libffmpegkit*.so "$stage"/
  # Intentional substitution: OpenCV's libc++_shared.so, not ffmpeg's.
  # The two AARs ship different builds of it (clang 18.0.4 vs 18.0.3). Both work with
  # both libraries, verified on device. One shared build for both bundles means they can
  # never disagree about the C++ runtime. Costs 1.2 MB of duplication.
  cp "$EXTRACT/opencv/jni/$abi/libc++_shared.so" "$stage"/
  ( cd "$stage" && TZ=UTC touch -t 198001010000 ./*.so && zip -9 -q -j "$OUT/$outfile" ./*.so )
  echo "  built $outfile"
}

echo "Building per-ABI bundles:"
build_opencv arm64-v8a   opencv-5.1.0-arm64-v8a.zip
build_opencv armeabi-v7a opencv-5.1.0-armeabi-v7a.zip
build_ffmpeg arm64-v8a   ffmpeg-kit-full-6.0.2-lts-arm64-v8a.zip
build_ffmpeg armeabi-v7a ffmpeg-kit-full-6.0.2-lts-armeabi-v7a.zip

# Models ship raw: .tflite compresses ~9.5%, not worth making the user hold a 46 MB temp
# file plus a 46 MB copy while unzipping. Raw also means the downloaded file *is* the
# verified artifact.
cp "$MODELS/rfdetr_nano_graph_a.tflite" "$OUT/rfdetr-nano-v1.0-graph-a.tflite"
TZ=UTC touch -t 198001010000 "$OUT"/rfdetr-*.tflite
cp "$MODELS/rfdetr_nano_graph_b.tflite" "$OUT/rfdetr-nano-v1.0-graph-b.tflite"
echo "  copied models"

mkdir -p "$EXTRACT/licenses"
cp "$EXTRACT"/ffmpeg/res/raw/*.txt "$EXTRACT/licenses"/
( cd "$EXTRACT/licenses" && TZ=UTC touch -t 198001010000 ./*.txt && zip -9 -q "$OUT/LICENSES.zip" ./*.txt )
echo "  built LICENSES.zip"

echo "Building all-in-one zip:"
( cd "$OUT" && zip -9 -q -X fadcam-assets-v1.0-all.zip \
    opencv-*.zip ffmpeg-*.zip rfdetr-*.tflite LICENSES.zip )
echo "  built fadcam-assets-v1.0-all.zip"

# The manifest must be generated from the files just built, never hand-maintained, or the
# published hashes drift from the published binaries.
python3 - "$OUT" <<'PYEOF'
import hashlib, json, os, sys

out = sys.argv[1]

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

OPENCV_MEMBERS = ["libc++_shared.so", "libopencv_java5.so"]
FFMPEG_MEMBERS = [
    "libavcodec.so", "libavdevice.so", "libavfilter.so", "libavformat.so",
    "libavutil.so", "libc++_shared.so", "libffmpegkit.so",
    "libffmpegkit_abidetect.so", "libswresample.so", "libswscale.so",
]

assets = []
for abi in ("arm64-v8a", "armeabi-v7a"):
    for aid, fn, name, ver, lic, members in (
        ("opencv", "opencv-5.1.0-%s.zip" % abi, "OpenCV", "5.1.0", "Apache-2.0", OPENCV_MEMBERS),
        ("ffmpeg", "ffmpeg-kit-full-6.0.2-lts-%s.zip" % abi, "ffmpeg-kit-full", "6.0-2.LTS", "GPL-3.0", FFMPEG_MEMBERS),
    ):
        path = os.path.join(out, fn)
        assets.append(dict(id=aid, abi=abi, file=fn, sha256=sha256(path),
                           size=os.path.getsize(path), license=lic, name=name,
                           version=ver, members=members))

for graph, label in (("a", "graph_a"), ("b", "graph_b")):
    fn = "rfdetr-nano-v1.0-graph-%s.tflite" % graph
    path = os.path.join(out, fn)
    assets.append(dict(id="models", abi="universal", file=fn, sha256=sha256(path),
                       size=os.path.getsize(path), license="Apache-2.0",
                       name="RF-DETR Nano " + label, version="1.0"))

manifest = dict(schema=1, assetSet="assets-v1.0",
                baseUrl="https://github.com/fadsec-lab/fadcam-assets/releases/download/assets-v1.0/",
                assets=assets)
with open(os.path.join(out, "manifest-v1.0.json"), "w") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
print("  built manifest-v1.0.json (%d entries)" % len(assets))
PYEOF

echo
echo "--- $OUT ---"
ls -la "$OUT" | awk 'NR>3 {printf "  %-46s %7.2f MB\n", $9, $5/1048576}'
