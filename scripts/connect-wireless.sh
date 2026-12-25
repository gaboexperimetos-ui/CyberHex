#!/usr/bin/env bash
# Conecta el telefono por Wi-Fi (ADB inalambrico) e instala el APK.
#
# Sirve cuando el cable de datos falla o el puerto USB no enumera.
# Requiere en el telefono: Ajustes > Opciones de desarrollador >
#   Depuracion inalambrica (activada) y estar en la misma red Wi-Fi que esta PC.
#
# Uso:
#   scripts/connect-wireless.sh                 # busca el telefono por mDNS
#   scripts/connect-wireless.sh <ip> <puerto>    # conexion directa al puerto de depuracion
#   scripts/connect-wireless.sh <ip> <puerto> <pair_ip:puerto> <codigo>  # emparejar antes
#
# El puerto de depuracion y el de emparejamiento cambian cada vez; los muestra
# la pantalla de "Depuracion inalambrica" del telefono.
set -euo pipefail
cd "$(dirname "$0")/.."

pair_first() {
  local target="$1" code="$2"
  echo "Emparejando con $target ..."
  adb pair "$target" "$code"
}

discover() {
  echo "Buscando ADB inalambrico por mDNS..." >&2
  local svc
  svc=$(adb mdns services 2>/dev/null | awk '/_adb-tls-connect\._tcp/ {print $NF}' | head -1 || true)
  printf '%s' "$svc"
}

IP="${1:-}"
PORT="${2:-}"
PAIR_TARGET="${3:-}"
PAIR_CODE="${4:-}"

if [[ -n "$IP" && -n "$PORT" && -n "$PAIR_TARGET" && -n "$PAIR_CODE" ]]; then
  pair_first "$PAIR_TARGET" "$PAIR_CODE" || echo "El emparejamiento fallo; sigo por si ya estaba emparejado."
fi

if [[ -z "$IP" || -z "$PORT" ]]; then
  SVC=$(discover)
  if [[ -z "$SVC" ]]; then
    cat >&2 <<'EOF'
No encontre ningun telefono por mDNS.
1) En el telefono: Ajustes > Opciones de desarrollador > Depuracion inalambrica.
2) Toca "Emparejar dispositivo con codigo" y mira el IP:puerto y el codigo.
3) Ejecuta:
   scripts/connect-wireless.sh <ip> <puerto_depuracion> <ip:puerto_emparejamiento> <codigo>
   (o scripts/connect-wireless.sh <ip> <puerto_depuracion> si ya estaba emparejado)
EOF
    exit 1
  fi
  IP="${SVC%:*}"
  PORT="${SVC##*:}"
  echo "Encontrado: $IP:$PORT"
fi

echo "Conectando a $IP:$PORT ..."
adb connect "$IP:$PORT"

echo "Esperando al dispositivo..."
adb wait-for-device
sleep 1
adb devices -l

exec scripts/install-phone.sh
