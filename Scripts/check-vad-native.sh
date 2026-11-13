#!/bin/bash
# Run on the architecture of the built whisper.cpp static libraries.
# Example: VAD_NATIVE_LIB_DIR=build VAD_WHISPER_SOURCE=libwhisper/whisper.cpp \
#   bash Scripts/check-vad-native.sh /path/to/16khz-mono-speech.wav
set -euo pipefail
cd "$(dirname "$0")/.."
: "${VAD_NATIVE_LIB_DIR:?Set VAD_NATIVE_LIB_DIR to the whisper.cpp build directory}"
: "${VAD_WHISPER_SOURCE:=libwhisper/whisper.cpp}"
: "${VAD_OMP_DIR:=$(brew --prefix libomp)/lib}"
if [[ $# == 0 ]]; then echo 'Provide at least one 16 kHz mono speech WAV fixture.' >&2; exit 64; fi
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/osw-vad-native.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
libraries=()
for name in whisper ggml ggml-base ggml-cpu ggml-blas ggml-metal; do
    library="$(find "$VAD_NATIVE_LIB_DIR" -name "lib$name.a" -type f -print -quit)"
    test -n "$library"
    libraries+=("$library")
done
xcrun swiftc -swift-version 5 -module-cache-path "${SWIFT_MODULE_CACHE_PATH:-$check_dir/module-cache}" \
    -import-objc-header "$VAD_WHISPER_SOURCE/include/whisper.h" \
    -I "$VAD_WHISPER_SOURCE/ggml/include" \
    Scripts/Tests/VAD/AppSupport.swift OpenSuperWhisper/Whis/WhisperVAD.swift \
    OpenSuperWhisper/Utils/SileroVAD.swift Scripts/Tests/VAD/NativeRunner.swift \
    "${libraries[@]}" -L "$VAD_OMP_DIR" -lomp -lc++ \
    -Xlinker -rpath -Xlinker "$VAD_OMP_DIR" \
    -framework Accelerate -framework Metal -framework MetalKit \
    -o "$check_dir/native-vad-checks"
"$check_dir/native-vad-checks" "$PWD/OpenSuperWhisper/ggml-silero-v5.1.2.bin" "$@"
