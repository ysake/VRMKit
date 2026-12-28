#!/bin/bash
# Run the fork's focused checks locally on a Mac with Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
swift --version
swift build -c release --target VRMRealityKit
swift test --filter 'GLTFAssetTests|TextureReuseTests|TextureDimensionLimitTests'
