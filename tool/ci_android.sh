#!/usr/bin/env bash
# Android prerequisites for GitHub's ubuntu-24.04 image and the pinned Flutter SDK.
set -euo pipefail

sdk=${ANDROID_HOME:?Missing ANDROID_HOME}
export JAVA_HOME=${JAVA_HOME_21_X64:?Missing Java 21}
export PATH="$JAVA_HOME/bin:$PATH"
ndk="$sdk/ndk/28.2.13676358"
ready() {
  test -s "$sdk/platforms/android-36/android.jar" &&
    test -x "$sdk/build-tools/36.0.0/aapt2" &&
    test -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" &&
    grep -Eq '^Pkg\.Revision[[:space:]]*=[[:space:]]*28\.2\.13676358[[:space:]]*$' "$ndk/source.properties"
}

if ! ready; then
  # The command-line tools may be installed under the SDK but absent from PATH.
  manager="$sdk/cmdline-tools/latest/bin/sdkmanager"
  if [[ ! -x "$manager" && -d "$sdk/cmdline-tools" ]]; then
    manager=$(find "$sdk/cmdline-tools" -mindepth 3 -maxdepth 3 -path '*/bin/sdkmanager' \
      -type f -executable -print | sort -V | tail -n 1)
  fi
  if [[ ! -x "$manager" ]]; then
    echo '::error::Missing sdkmanager under ANDROID_HOME/cmdline-tools and incomplete Android SDK' >&2
    exit 1
  fi
  "$manager" --sdk_root="$sdk" 'platforms;android-36' 'build-tools;36.0.0' 'ndk;28.2.13676358'
  if ! ready; then
    echo '::error::Incomplete Android SDK after installation' >&2
    exit 1
  fi
fi

printf 'JAVA_HOME=%s\nANDROID_NDK_HOME=%s\n' "$JAVA_HOME" "$ndk" >> "${GITHUB_ENV:?}"
printf '%s/bin\n' "$JAVA_HOME" >> "${GITHUB_PATH:?}"
