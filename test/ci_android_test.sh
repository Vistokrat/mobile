#!/usr/bin/env bash
# Exercises the same bootstrap as the Linux runner, without a network or real SDK.
set -euo pipefail

bootstrap=$(cd "$(dirname "$0")"/../tool && pwd)/ci_android.sh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export ANDROID_HOME="$work/Android SDK"
export GITHUB_ENV="$work/env"
export GITHUB_PATH="$work/paths"
export JAVA_HOME_21_X64="$work/Java 21"
mkdir -p "$JAVA_HOME_21_X64/bin" "$ANDROID_HOME/cmdline-tools/latest/bin"
touch "$GITHUB_ENV" "$GITHUB_PATH"
manager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"

# A missing tool must print the actual problem and must not register an NDK.
if bash "$bootstrap" >"$work/missing" 2>&1; then
  echo 'Missing SDK was accepted' >&2
  exit 1
fi
grep -Fq 'sdkmanager' "$work/missing"
test ! -s "$GITHUB_ENV"
test ! -s "$GITHUB_PATH"

# A successful installer exit is insufficient when the NDK is still absent.
printf '#!/usr/bin/env bash\nexit 0\n' >"$manager"
chmod +x "$manager"
if bash "$bootstrap" >"$work/partial" 2>&1; then
  echo 'Incomplete SDK was accepted' >&2
  exit 1
fi
grep -Fq 'Incomplete Android SDK' "$work/partial"
test ! -s "$GITHUB_ENV"
test ! -s "$GITHUB_PATH"

cat >"$manager" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
test "$JAVA_HOME" = "$JAVA_HOME_21_X64"
test "$1" = "--sdk_root=$ANDROID_HOME"
test "$2" = 'platforms;android-36'
test "$3" = 'build-tools;36.0.0'
test "$4" = 'ndk;28.2.13676358'
mkdir -p "$ANDROID_HOME/platforms/android-36" "$ANDROID_HOME/build-tools/36.0.0" \
  "$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin"
echo jar >"$ANDROID_HOME/platforms/android-36/android.jar"
echo 'Pkg.Revision = 28.2.13676358' >"$ANDROID_HOME/ndk/28.2.13676358/source.properties"
touch "$ANDROID_HOME/build-tools/36.0.0/aapt2" \
  "$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin/clang"
chmod +x "$ANDROID_HOME/build-tools/36.0.0/aapt2" \
  "$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin/clang"
STUB
bash "$bootstrap"
grep -Fxq "ANDROID_NDK_HOME=$ANDROID_HOME/ndk/28.2.13676358" "$GITHUB_ENV"
grep -Fxq "JAVA_HOME=$JAVA_HOME_21_X64" "$GITHUB_ENV"
grep -Fxq "$JAVA_HOME_21_X64/bin" "$GITHUB_PATH"
# The preinstalled runner image should work even without the installer.
mv "$manager" "$work/sdkmanager.disabled"
bash "$bootstrap"

# A stale side-by-side installation must be repaired even if clang exists.
# With no latest/ link, 12.0 must win over 9.0 by version, not by spelling.
echo 'Pkg.Revision = 28.1.0' >"$ANDROID_HOME/ndk/28.2.13676358/source.properties"
if bash "$bootstrap" >"$work/stale" 2>&1; then
  echo 'Wrong NDK version was accepted' >&2
  exit 1
fi
grep -Fq 'sdkmanager' "$work/stale"
mkdir -p "$ANDROID_HOME/cmdline-tools/9.0/bin" "$ANDROID_HOME/cmdline-tools/12.0/bin"
printf '#!/usr/bin/env bash\nexit 9\n' >"$ANDROID_HOME/cmdline-tools/9.0/bin/sdkmanager"
chmod +x "$ANDROID_HOME/cmdline-tools/9.0/bin/sdkmanager"
mv "$work/sdkmanager.disabled" "$ANDROID_HOME/cmdline-tools/12.0/bin/sdkmanager"
bash "$bootstrap"
grep -Fxq 'Pkg.Revision = 28.2.13676358' "$ANDROID_HOME/ndk/28.2.13676358/source.properties"
echo 'CI Android tools: complete, missing, stale and versioned installations verified'
