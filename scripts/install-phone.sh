#!/usr/bin/env bash
# Instala el APK release en el telefono y comprueba la version instalada.
# Uso: scripts/install-phone.sh [ruta-al-apk]
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-release.apk}"
PKG="com.gaboexperimetos.cyberhex"
AAPT="${AAPT:-/home/gabo/android-sdk/build-tools/36.0.0/aapt2}"

if [[ ! -f "$APK" ]]; then
  echo "No existe el APK: $APK" >&2
  echo "Compila con: JAVA_HOME=/usr/lib/jvm/java-21-openjdk flutter build apk --release --target-platform android-arm64 --android-project-arg=skipCoreBuild=true" >&2
  exit 1
fi

echo "Esperando a que aparezca un dispositivo (Ctrl-C para cancelar)..."
adb wait-for-device
sleep 1

DEVICES=$(adb devices | awk 'NR>1 && $2=="device"{print $1}')
if [[ -z "$DEVICES" ]]; then
  echo "El telefono aparece pero no esta 'device' (mira 'adb devices'):" >&2
  adb devices -l >&2
  exit 1
fi

echo "Instalando $APK ..."
adb install -r "$APK"

echo "Version instalada en el telefono:"
adb shell dumpsys package "$PKG" 2>/dev/null | grep -E "versionName|versionCode" | head -2

EXPECTED=$("$AAPT" dump badging "$APK" 2>/dev/null | sed -n "s/.*versionCode='\([0-9]*\)' versionName='\([^']*\)'.*/versionCode=\1 versionName=\2/p" | head -1)
echo "Version del APK: $EXPECTED"

echo "Lanzando CyberHex..."
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
echo "Listo."
