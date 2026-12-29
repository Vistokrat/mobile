#!/usr/bin/env bash
set -euo pipefail

# Match the stable release used for the checked-in Flutter project.
sdk="$RUNNER_TEMP/flutter"
git clone --branch 3.50.4 --depth=1 https://github.com/flutter/flutter.git "$sdk"
test "$(git -C "$sdk" rev-parse HEAD)" = "fd84ba6db81a704a5cc59ea539c3ecc244c930b3"
echo "$sdk/bin" >> "$GITHUB_PATH"
"$sdk/bin/flutter" --no-version-check --version
