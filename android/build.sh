#!/usr/bin/env bash
# Builds swing-counter.apk from ../index.html without Gradle.
# Needs: JDK, Android SDK (platforms;android-34, build-tools;35.0.0), npm, curl, and a keystore.
#   ANDROID_SDK=/path/to/sdk KEYSTORE=/path/to/release.jks KS_PASS=... ./build.sh
set -euo pipefail
cd "$(dirname "$0")"
SDK="${ANDROID_SDK:?set ANDROID_SDK}"; BT="$SDK/build-tools/35.0.0"; JAR="$SDK/platforms/android-34/android.jar"
KEYSTORE="${KEYSTORE:?set KEYSTORE}"; KS_PASS="${KS_PASS:?set KS_PASS}"
VERSION_CODE="${VERSION_CODE:-1}"; VERSION_NAME="${VERSION_NAME:-1.0}"
MP_VERSION=$(sed -n "s/^const MP_VERSION = '\(.*\)';/\1/p" ../index.html)
MODEL_URL=$(sed -n "s/^const MODEL_URL = '\(.*\)';/\1/p" ../index.html)

rm -rf build && mkdir -p build/assets/www/mp/wasm build/gen build/classes build/dex
mkdir -p cache
# MediaPipe library + pose model are bundled so the app works offline.
[ -d "cache/tasks-vision-$MP_VERSION" ] || { (cd cache && npm pack --silent "@mediapipe/tasks-vision@$MP_VERSION" >/dev/null && mkdir "tasks-vision-$MP_VERSION" && tar xzf mediapipe-tasks-vision-*.tgz -C "tasks-vision-$MP_VERSION" --strip-components=1 && rm mediapipe-tasks-vision-*.tgz); }
[ -f cache/pose.task ] || curl -fsSL -o cache/pose.task "$MODEL_URL"
cp "cache/tasks-vision-$MP_VERSION/vision_bundle.mjs" build/assets/www/mp/
cp "cache/tasks-vision-$MP_VERSION"/wasm/* build/assets/www/mp/wasm/
cp cache/pose.task build/assets/www/mp/pose.task
# Point the page at the bundled copies instead of the CDN.
sed -e "s|^const MODEL_URL = .*|const MODEL_URL = './mp/pose.task';|" \
    -e 's|const base = `https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@${MP_VERSION}`;|const base = new URL("./mp", location.href).href;|' \
    ../index.html > build/assets/www/index.html
! grep -q "jsdelivr\|googleapis" build/assets/www/index.html

"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link -o build/unsigned.apk -I "$JAR" --manifest AndroidManifest.xml -A build/assets --java build/gen \
  --min-sdk-version 26 --target-sdk-version 34 --version-code "$VERSION_CODE" --version-name "$VERSION_NAME" build/res.zip
javac -nowarn -source 8 -target 8 -bootclasspath "$JAR" -d build/classes $(find src build/gen -name '*.java') 2>&1 | grep -v "bootstrap class path\|source value 8\|target value 8\|To suppress\|warnings$" || true
"$BT/d8" --lib "$JAR" --min-api 26 --output build/dex $(find build/classes -name '*.class')
(cd build/dex && zip -q -j ../unsigned.apk classes.dex)
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
"$BT/apksigner" sign --ks "$KEYSTORE" --ks-pass "pass:$KS_PASS" --out build/swing-counter.apk build/aligned.apk
"$BT/apksigner" verify build/swing-counter.apk && ls -la build/swing-counter.apk
