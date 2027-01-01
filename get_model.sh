#!/bin/bash
# Tải LaMa (Apache-2.0, github.com/advimman/lama) bản Core ML, kiểm tra SHA-256 rồi biên dịch cho iOS 16.
set -euo pipefail
B=https://github.com/talhaturkyolu/lama-coreml-mirror/releases/download/v1
D=LaMa.mlpackage/Data/com.apple.CoreML
mkdir -p $D/weights
get() { [ -f "$2" ] || curl -fsSL --retry 3 -o "$2" "$B/$1"; echo "$3  $2" | shasum -a 256 -c -; }
get Manifest.json LaMa.mlpackage/Manifest.json c814fff3cedf827c044094545ef80b0280b6cb8dd0e5c0bcf69fd31921191e58
get model.mlmodel $D/model.mlmodel 06a100ef99e0fd16326a3a8c4a687d13f7b26f544ea906a75338932d8554f953
get weight.bin $D/weights/weight.bin d0541f6044a94cd4982bfdac074fc1ccfe11d8f1f590c299d6b5071b501fc184
rm -rf Resources/LaMa.mlmodelc Resources/Sharp.mlmodelc Resources/SamEnc.mlmodelc Resources/SamDec.mlmodelc
xcrun coremlcompiler compile LaMa.mlpackage Resources --platform ios --deployment-target 16.0
for m in Sharp SamEnc SamDec; do xcrun coremlcompiler compile $m.mlpackage Resources --platform ios --deployment-target 15.0; done
