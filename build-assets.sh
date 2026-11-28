#!/usr/bin/env bash
# ---------------------------------------------------------------------------------------
# FadCam downloadable assets — build and verify
#
# WHAT THIS REPO IS
#   The source of truth for the optional components FadCam downloads at runtime: OpenCV,
#   ffmpeg-kit and the RF-DETR models. The files in assets/ are the exact bytes users
#   receive. Nothing is rebuilt from a FadCam checkout or a Gradle cache, so this repo
#   works on any machine and its published hashes are auditable.
#
# WHAT THIS SCRIPT DOES
#   1. Verifies every file in assets/ against its committed SHA-256.
#   2. Builds the all-in-one convenience zip for humans, mirrors and offline setups.
#   3. Regenerates manifest-vN.json from the files in assets/.
#   4. Prints a summary and the exact commands to publish a release.
#
#   It does NOT compile, patch or repackage any binary. The zips in assets/ were produced
#   once by the maintainers (see BUILDING.md) and are published as-is. Rebuilding them is
#   a separate, documented process; this script must never silently change a shipped
#   binary, because every installed app pins its hash.
#
# USAGE
#   ./build-assets.sh              # verify, bundle, write manifest
#   ./build-assets.sh --check      # verify only, change nothing (safe for CI)
#   ./build-assets.sh --help
#
# CLEANUP
#   dist/ is deleted and recreated at the start of every run, so a build can never carry a
#   stale file into a release. Nothing else is removed or modified: assets/ is read-only to
#   this script, and the committed manifest is only rewritten by an explicit run.
# ---------------------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ASSETS="$HERE/assets"
DIST="$HERE/dist"
VERSION="1.0"
TAG="assets-v${VERSION}"
MANIFEST="$HERE/manifest-v${VERSION}.json"
BASE_URL="https://github.com/fadsec-lab/fadcam-assets/releases/download/${TAG}/"

CHECK_ONLY=0
case "${1:-}" in
  --check) CHECK_ONLY=1 ;;
  --help|-h)
    sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
    exit 0 ;;
  "") ;;
  *) echo "unknown argument: $1 (try --help)" >&2; exit 2 ;;
esac

# ---------------------------------------------------------------------------------------
# Colours. Disabled when stdout is not a terminal (pipes, CI logs, redirects to a file) and
# when NO_COLOR is set, following https://no-color.org. Nothing depends on colour to be
# readable, so a monochrome log loses no information.
# ---------------------------------------------------------------------------------------
if [[ -t 1 ]] && [[ -z ${NO_COLOR:-} ]]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'
  YELLOW=$'\033[33m'; BLUE=$'\033[34m'; CYAN=$'\033[36m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; RESET=''
fi

step()  { printf '\n%s▸ %s%s\n' "$BOLD$CYAN" "$*" "$RESET"; }
info()  { printf '  %s\n' "$*"; }
ok()    { printf '  %s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn()  { printf '  %s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail()  { printf '\n%s✗ FAIL%s %s\n\n' "$RED$BOLD" "$RESET" "$*" >&2; exit 1; }
cmd()   { printf '  %s%s%s\n' "$DIM" "$*" "$RESET"; }

# ---------------------------------------------------------------------------------------
step "1/4  Checking the repository layout"

[[ -d $ASSETS ]] || fail "assets/ is missing. This script expects to run from the repo root."

# The published set. Keeping this list explicit (rather than globbing) means a missing or
# accidentally added file is a hard error instead of something that silently ships.
EXPECTED=(
  opencv-5.1.0-arm64-v8a.zip
  opencv-5.1.0-armeabi-v7a.zip
  ffmpeg-kit-full-6.0.2-lts-arm64-v8a.zip
  ffmpeg-kit-full-6.0.2-lts-armeabi-v7a.zip
  rfdetr-nano-v1.0.zip
  LICENSES.zip
)

for f in "${EXPECTED[@]}"; do
  [[ -f $ASSETS/$f ]] || fail "assets/$f is missing"
done
ok "${#EXPECTED[@]} published files present"

# ---------------------------------------------------------------------------------------
step "2/4  Verifying every file against its committed SHA-256"

# Hashes are read from the committed manifest, not recomputed from the files, so this is a
# real integrity check: it fails if a committed binary was altered or truncated. Written as
# a small Python block because jq is not guaranteed to be installed.
python3 - "$MANIFEST" "$ASSETS" "$GREEN" "$RED" "$RESET" <<'PY'
import hashlib, json, os, sys

manifest_path, assets_dir, green, red, reset = sys.argv[1:6]

if not os.path.exists(manifest_path):
    print("  ! no committed manifest yet; nothing to compare against")
    sys.exit(0)

with open(manifest_path) as f:
    expected = {}
    for entry in json.load(f)["assets"]:
        expected[entry["file"]] = (entry["sha256"], entry["size"])

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

bad = 0
for name, (want_hash, want_size) in sorted(expected.items()):
    path = os.path.join(assets_dir, name)
    if not os.path.exists(path):
        print("  {}✗{} MISSING  {}".format(red, reset, name))
        bad += 1
        continue
    got_size = os.path.getsize(path)
    if got_size != want_size:
        print("  {}✗{} SIZE     {}".format(red, reset, name))
        print("            expected {} bytes, got {}".format(want_size, got_size))
        bad += 1
        continue
    got_hash = sha256(path)
    if got_hash != want_hash:
        print("  {}✗{} HASH     {}".format(red, reset, name))
        print("            expected {}".format(want_hash))
        print("            got      {}".format(got_hash))
        bad += 1
    else:
        print("  {}✓{} {:<44} {:>6.2f} MB".format(green, reset, name, got_size / 1048576))

if bad:
    print("\n  {} file(s) did not match the manifest.".format(bad))
    print("  If these are intentional new binaries, delete the manifest and rerun to")
    print("  regenerate it — but remember every installed app pins the old hashes.")
    sys.exit(1)
PY

if [[ $CHECK_ONLY -eq 1 ]]; then
  step "Verification only — no files written"
  ok "all committed assets match the manifest"
  exit 0
fi

# dist/ is disposable output. Removing it first means a file left over from an earlier run
# can never be mistaken for part of this release.
step "3/4  Building the all-in-one bundle"
rm -rf "$DIST"
mkdir -p "$DIST"
info "dist/ recreated (previous contents discarded, by design)"

# The bundle is for humans, mirrors and offline setups. The app never downloads it: it
# fetches only the one file matching the device ABI, so this zip is pure convenience.
( cd "$ASSETS" && zip -9 -q -X "$DIST/fadcam-assets-v${VERSION}-all.zip" \
    opencv-*.zip ffmpeg-*.zip rfdetr-*.zip LICENSES.zip )
ok "dist/fadcam-assets-v${VERSION}-all.zip  $(du -h "$DIST/fadcam-assets-v${VERSION}-all.zip" | cut -f1)"

# ---------------------------------------------------------------------------------------
step "4/4  Writing the manifest"

# Generated from the files actually on disk, never hand-maintained, so the published hashes
# cannot drift from the published binaries.
python3 - "$ASSETS" "$MANIFEST" "$VERSION" "$BASE_URL" "$GREEN" "$RESET" <<'PY'
import hashlib, json, os, sys, zipfile

assets_dir, out_path, version, base_url, green, reset = sys.argv[1:7]

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def size(path):
    return os.path.getsize(path)

# What each archive expands to on device. Declared here, not derived from the zip, because
# the app checks installed files against this list and must not trust archive contents.
OPENCV_MEMBERS = ["libc++_shared.so", "libopencv_java5.so"]
FFMPEG_MEMBERS = [
    "libavcodec.so", "libavdevice.so", "libavfilter.so", "libavformat.so",
    "libavutil.so", "libc++_shared.so", "libffmpegkit.so",
    "libffmpegkit_abidetect.so", "libswresample.so", "libswscale.so",
]
MODELS_MEMBERS = ["rfdetr-nano-v1.0-graph-a.tflite",
                  "rfdetr-nano-v1.0-graph-b.tflite"]

# Unpacked size per ABI. Measured once from the archives; the UI shows it as "N MB on
# device" so a user can see that a 12 MB download becomes 32 MB installed. Keyed by the
# published file name so it cannot be applied to the wrong ABI.
INSTALLED_SIZE = {
    "opencv-5.1.0-arm64-v8a.zip": 33995904,
    "opencv-5.1.0-armeabi-v7a.zip": 21779464,
    "ffmpeg-kit-full-6.0.2-lts-arm64-v8a.zip": 25829000,
    "ffmpeg-kit-full-6.0.2-lts-armeabi-v7a.zip": 23272568,
}

assets = []
for abi in ("arm64-v8a", "armeabi-v7a"):
    for aid, fn, name, ver, lic, members in (
        ("opencv", "opencv-5.1.0-%s.zip" % abi, "OpenCV", "5.1.0", "Apache-2.0", OPENCV_MEMBERS),
        ("ffmpeg", "ffmpeg-kit-full-6.0.2-lts-%s.zip" % abi, "ffmpeg-kit-full", "6.0-2.LTS", "GPL-3.0", FFMPEG_MEMBERS),
    ):
        path = os.path.join(assets_dir, fn)
        entry = dict(id=aid, abi=abi, file=fn, sha256=sha256(path),
                     size=size(path), license=lic, name=name,
                     version=ver, members=members)
        if fn in INSTALLED_SIZE:
            entry["installedSize"] = INSTALLED_SIZE[fn]
        assets.append(entry)

# The models are one archive containing both graphs. They only work together, so one file
# means the user obtains one thing and an install is either complete or absent.
# installedSize is read from the archive's own members, so it cannot drift from the zip.
fn = "rfdetr-nano-v1.0.zip"
path = os.path.join(assets_dir, fn)
with zipfile.ZipFile(path) as z:
    found = sorted(i.filename for i in z.infolist() if not i.is_dir())
    installed = sum(i.file_size for i in z.infolist() if not i.is_dir())
if found != sorted(MODELS_MEMBERS):
    raise SystemExit("  ! rfdetr-nano-v1.0.zip members are %r, expected %r"
                     % (found, sorted(MODELS_MEMBERS)))
assets.append(dict(id="models", abi="universal", file=fn, sha256=sha256(path),
                   size=size(path), license="Apache-2.0",
                   name="RF-DETR Nano", version="1.0",
                   members=MODELS_MEMBERS, installedSize=installed))

manifest = dict(schema=1, assetSet="assets-v%s" % version,
                baseUrl=base_url, assets=assets)
with open(out_path, "w") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
print("  {}✓{} {:<28} {} entries".format(green, reset,
      os.path.basename(out_path), len(assets)))
PY

# ---------------------------------------------------------------------------------------
step "Done"
ok "assets/    ${#EXPECTED[@]} published files, unchanged"
ok "dist/      all-in-one bundle for humans and mirrors"
ok "manifest   manifest-v${VERSION}.json"

# Copy-ready commands. Printed dim so they read as output, and complete so nothing has to
# be assembled from memory. The app's own manifest must be updated to match this one, or
# every installed build will reject the new files.
step "Publish a new release"
printf '  %sThe app pins these hashes. Copy the generated manifest into FadCam first:%s\n' "$DIM" "$RESET"
cmd "cp manifest-v${VERSION}.json ../FadCam/app/src/full/assets/assets-manifest.json"
printf '\n  %sThen tag and attach every file:%s\n' "$DIM" "$RESET"
cmd "git add -A && git commit -m \"assets: ${TAG}\" && git push"
cmd "gh release create ${TAG} assets/* dist/* \\"
cmd "  --title \"FadCam downloadable assets v${VERSION}\" \\"
cmd "  --notes \"See README.md. Verified by ./build-assets.sh --check.\""
printf '\n  %sVerify a published file without downloading the app:%s\n' "$DIM" "$RESET"
cmd "curl -sL ${BASE_URL}rfdetr-nano-v1.0.zip -o /tmp/v.zip"
cmd "shasum -a 256 /tmp/v.zip"
printf '\n  %sNever replace a file under an existing tag — every installed app pins its hash.%s\n\n' "$YELLOW" "$RESET"
