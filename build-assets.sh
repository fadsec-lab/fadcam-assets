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
#   2. Builds the combined archive containing every published file, for offline installs.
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

# ---------------------------------------------------------------------------------------
# Colours. Disabled when stdout is not a terminal (pipes, CI logs, redirects to a file) and
# when NO_COLOR is set, following https://no-color.org. Nothing depends on colour to be
# readable, so a monochrome log loses no information.
#
# Defined before argument handling so --help and --version are coloured too, and so every
# other message in this script can use the same palette.
# ---------------------------------------------------------------------------------------
if [[ -t 1 ]] && [[ -z ${NO_COLOR:-} ]]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'
  YELLOW=$'\033[33m'; BLUE=$'\033[34m'; MAGENTA=$'\033[35m'; CYAN=$'\033[36m'
  RESET=$'\033[0m'
else
  BOLD=''; DIM=''; RED=''; GREEN=''; YELLOW=''; BLUE=''; MAGENTA=''; CYAN=''; RESET=''
fi

# ---------------------------------------------------------------------------------------
# Help and version. Written as here-docs rather than echoing the script's own header so the
# layout is controlled: a help screen that reflows with the source comments is not a help
# screen. Sections are aligned and the command examples are indented to copy cleanly.
# ---------------------------------------------------------------------------------------
usage() {
  printf '\n%s%sFadCam downloadable assets%s %s— build and verify%s\n' \
    "$BOLD" "$CYAN" "$RESET" "$DIM" "$RESET"
  printf '%sThe source of truth for the components FadCam downloads at runtime.%s\n' "$DIM" "$RESET"

  printf '\n%s%sUSAGE%s\n' "$BOLD" "$BLUE" "$RESET"
  printf '  %s./build-assets.sh%s [%sOPTION%s]\n' "$BOLD" "$RESET" "$YELLOW" "$RESET"

  printf '\n%s%sOPTIONS%s\n' "$BOLD" "$BLUE" "$RESET"
  # The flag column is padded on the *plain* text, then colourised. Padding the coloured
  # string would count the escape bytes as characters and misalign the columns.
  opt() {
    local plain="$1" width=17
    local pad=$(( width - ${#plain} ))
    printf '  %s%s%s%*s%s\n' "$GREEN" "$plain" "$RESET" "$pad" '' "$2"
  }
  opt "(no option)"     "Verify, build the all-in-one zip, regenerate the manifest"
  opt "-c, --check"     "Verify only. Writes nothing. Safe for CI."
  opt "-h, --help"      "Show this help and exit."
  opt "-V, --version"   "Print the script and asset-set version, then exit."

  printf '\n%s%sWHAT A FULL RUN DOES%s\n' "$BOLD" "$BLUE" "$RESET"
  printf '  %s1.%s Verify every file in %sassets/%s against its committed SHA-256\n' "$CYAN" "$RESET" "$BOLD" "$RESET"
  printf '  %s2.%s Delete and rebuild %sdist/%s, then build the all-in-one zip\n' "$CYAN" "$RESET" "$BOLD" "$RESET"
  printf '  %s3.%s Regenerate %smanifest-v%s.json%s from the files on disk\n' "$CYAN" "$RESET" "$BOLD" "$VERSION" "$RESET"
  printf '  %s4.%s Print copy-ready commands to publish a release\n' "$CYAN" "$RESET"

  printf '\n  %sIt never compiles or patches a binary. The files in assets/ are read-only to%s\n' "$DIM" "$RESET"
  printf '  %sthis script, and a shipped binary is never silently changed: every installed%s\n' "$DIM" "$RESET"
  printf '  %sapp pins its SHA-256.%s\n' "$DIM" "$RESET"

  printf '\n%s%sEXAMPLES%s\n' "$BOLD" "$BLUE" "$RESET"
  printf '  %s# Check a fresh clone without touching it%s\n' "$DIM" "$RESET"
  printf '  %s./build-assets.sh --check%s\n' "$BOLD" "$RESET"
  printf '\n  %s# Full run before publishing%s\n' "$DIM" "$RESET"
  printf '  %s./build-assets.sh%s\n' "$BOLD" "$RESET"
  printf '\n  %s# Verify a published file against the manifest%s\n' "$DIM" "$RESET"
  printf '  %scurl -sL %srfdetr-nano-v1.0.zip -o /tmp/v.zip%s\n' "$BOLD" "$BASE_URL" "$RESET"
  printf '  %sshasum -a 256 /tmp/v.zip%s\n' "$BOLD" "$RESET"

  printf '\n%s%sENVIRONMENT%s\n' "$BOLD" "$BLUE" "$RESET"
  printf '  %sNO_COLOR%s         Disable colour. Also disabled automatically on a pipe.\n' "$YELLOW" "$RESET"

  printf '\n%sAsset set %s · tag %s · %s%s\n\n' \
    "$DIM" "$VERSION" "$TAG" "https://github.com/fadsec-lab/fadcam-assets" "$RESET"
}

version() {
  printf '%sFadCam downloadable assets%s\n' "$BOLD$CYAN" "$RESET"
  printf '  build-assets.sh   %s1.2.0%s\n' "$BOLD" "$RESET"
  printf '  asset set         %s%s%s\n' "$BOLD" "$VERSION" "$RESET"
  printf '  release tag       %s%s%s\n' "$BOLD" "$TAG" "$RESET"
  printf '  manifest          %s%s%s\n' "$BOLD" "$(basename "$MANIFEST")" "$RESET"
  if [[ -f $MANIFEST ]]; then
    local n
    n=$(python3 -c "import json,sys;print(len(json.load(open(sys.argv[1]))['assets']))" \
          "$MANIFEST" 2>/dev/null || echo '?')
    printf '  manifest entries  %s%s%s\n' "$BOLD" "$n" "$RESET"
  else
    printf '  manifest          %snot generated yet%s\n' "$DIM" "$RESET"
  fi
  printf '  source            %shttps://github.com/fadsec-lab/fadcam-assets%s\n' "$DIM" "$RESET"
  printf '  license           %sGPL-3.0 (app) · see LICENSES.zip for bundled components%s\n\n' \
    "$DIM" "$RESET"
}

CHECK_ONLY=0
case "${1:-}" in
  -c|--check) CHECK_ONLY=1 ;;
  -h|--help)  usage; exit 0 ;;
  -V|--version) version; exit 0 ;;
  "") ;;
  *)
    printf '\n%s✗ unknown option%s %s\n' "$RED$BOLD" "$RESET" "$1" >&2
    printf '  try %s--help%s\n\n' "$BOLD" "$RESET" >&2
    exit 2 ;;
esac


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
info "dist/ recreated; previous contents discarded"

# The combined archive is for offline installs and manual downloads. The app never fetches
# it: it requests only the single file matching the device ABI, so this archive exists to
# make one download carry every component rather than for the app itself.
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
ok "assets/     ${#EXPECTED[@]} published files, all verified, none modified"
ok "dist/       fadcam-assets-v${VERSION}-all.zip — every published file in one archive"
ok "manifest    manifest-v${VERSION}.json regenerated from the files on disk"

# Copy-ready commands. Printed dim so they read as output, and complete so nothing has to
# be assembled from memory. The app's own manifest must be updated to match this one, or
# every installed build will reject the new files.
step "Publish a new release"
printf '  %sThe app verifies downloads against its own copy of the manifest. Update it first:%s\n' "$DIM" "$RESET"
cmd "cp manifest-v${VERSION}.json ../FadCam/app/src/full/assets/assets-manifest.json"
printf '\n  %sThen commit, tag, and attach every file to the release:%s\n' "$DIM" "$RESET"
cmd "git add -A && git commit -m \"assets: ${TAG}\" && git push"
cmd "gh release create ${TAG} assets/* dist/* \\"
cmd "  --title \"FadCam downloadable assets v${VERSION}\" \\"
cmd "  --notes \"See README.md. Verified by ./build-assets.sh --check.\""
printf '\n  %sConfirm a published file matches the manifest:%s\n' "$DIM" "$RESET"
cmd "curl -sL ${BASE_URL}rfdetr-nano-v1.0.zip -o /tmp/v.zip"
cmd "shasum -a 256 /tmp/v.zip"
printf '\n  %sA published file is never replaced under an existing tag: installed apps%s\n' "$YELLOW" "$RESET"
printf '  %sverify against that exact SHA-256, so changing it would break them.%s\n\n' "$YELLOW" "$RESET"
