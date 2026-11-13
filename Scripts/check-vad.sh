#!/bin/bash
# Check production trimming, conversion and cleanup with deterministic segments.
# The native Silero accuracy smoke test is Scripts/Tests/VAD/NativeRunner.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/osw-vad.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "${SWIFT_MODULE_CACHE_PATH:-$check_dir/module-cache}" \
    Scripts/Tests/VAD/AppSupport.swift Scripts/Tests/VAD/FakeContext.swift \
    OpenSuperWhisper/Utils/SileroVAD.swift Scripts/Tests/VAD/Runner.swift \
    -o "$check_dir/vad-checks"
"$check_dir/vad-checks"
