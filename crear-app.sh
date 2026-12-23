#!/bin/zsh
# Compila y monta build/Pulgar.app, firmada siempre con el mismo certificado local.
#
# macOS asocia los permisos (Accesibilidad, Monitorización de entrada) a la firma. Con una
# firma ad hoc cambian en cada compilación; con un certificado propio se conservan.
# La primera vez se crea uno en el llavero de inicio, válido solo para firmar código.
# No se marca como de confianza para nada. Si lo borras, se crea otro y habrá que volver
# a dar los permisos.
set -e
cd "$(dirname "$0")"

cert="Pulgar (firma local)"
keychain="$HOME/Library/Keychains/login.keychain-db"

huella() {
  security find-identity -p codesigning "$keychain" | awk -v n="\"$cert\"" 'index($0, n) { print $2; exit }'
}

crear_certificado() {
  echo "Creando el certificado «$cert» en tu llavero de inicio…"
  local tmp pass
  tmp=$(mktemp -d)                      # solo legible por ti; se borra al terminar
  {
    cat > "$tmp/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $cert
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    pass=$(/usr/bin/openssl rand -hex 16)
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$cert" \
      -out "$tmp/id.p12" -passout "pass:$pass"
    # -T: solo codesign puede usar la clave sin preguntar.
    security import "$tmp/id.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign
  } always {
    rm -rf "$tmp"
  }
}

id=$(huella)
if [[ -z "$id" ]]; then
  crear_certificado
  id=$(huella)
fi
[[ -n "$id" ]] || { echo "No se pudo crear o encontrar el certificado de firma." >&2; exit 1; }

# --universal: Apple Silicon e Intel en el mismo ejecutable (para repartir).
# Para probar el actualizador: PULGAR_VERSION, PULGAR_BUILD, PULGAR_FEED (feed local) y PULGAR_APP (otra ruta).
arqs=()
[[ "$1" == "--universal" ]] && arqs=(--arch arm64 --arch x86_64)

swift build -c release $arqs
productos=$(swift build -c release $arqs --show-bin-path)
app=${PULGAR_APP:-build/Pulgar.app}
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
rm -f "$app/Contents/MacOS/Pulgar"   # fichero nuevo: la copia en marcha no se rompe
cp "$productos/Pulgar" "$app/Contents/MacOS/"
cp Recursos/Info.plist "$app/Contents/"
# Sin tabla de depuración: guarda las rutas de quien compila.
strip -S -x "$app/Contents/MacOS/Pulgar"
mkdir -p "$app/Contents/Resources"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp .build/checkouts/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"

plist="$app/Contents/Info.plist"
[[ -n "$PULGAR_VERSION" ]] && plutil -replace CFBundleShortVersionString -string "$PULGAR_VERSION" "$plist"
[[ -n "$PULGAR_BUILD" ]] && plutil -replace CFBundleVersion -string "$PULGAR_BUILD" "$plist"
if [[ -n "$PULGAR_FEED" ]]; then
  plutil -replace SUFeedURL -string "$PULGAR_FEED" "$plist"
  plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$plist"
fi

# Sparkle, sin sus servicios XPC: solo hacen falta en apps con sandbox.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
rm -rf "$sparkle"
ditto "$productos/Sparkle.framework" "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
# De dentro afuera, todo con el mismo certificado.
for parte in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
  codesign --force --sign "$id" "$parte"
done
codesign --force --sign "$id" \
  --requirements "=designated => identifier \"io.github.justicegg-dev.pulgar\" and certificate leaf = H\"$id\"" "$app"
codesign --verify --deep --strict "$app"
echo "Lista: ${app:A}"
