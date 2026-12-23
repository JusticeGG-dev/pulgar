#!/bin/zsh
# Genera dist/<versión>/Pulgar-<versión>.zip (app universal) y añade esa versión a appcast.xml,
# el feed que leen las apps instaladas. La firma EdDSA usa la clave guardada en tu llavero.
#
# Antes: subir CFBundleShortVersionString y CFBundleVersion en Recursos/Info.plist y escribir
# Notas/<versión>.md. Después: publicar el zip en la release v<versión> y subir appcast.xml.
#
# Para pruebas: PULGAR_VERSION, PULGAR_BUILD, PULGAR_FEED, PULGAR_PREFIX (dónde se descarga),
# PULGAR_DIST y PULGAR_APPCAST (dónde se escribe).
set -e
cd "$(dirname "$0")"

version=${PULGAR_VERSION:-$(plutil -extract CFBundleShortVersionString raw Recursos/Info.plist)}
prefix=${PULGAR_PREFIX:-https://github.com/JusticeGG-dev/pulgar/releases/download/v$version/}
dist=${PULGAR_DIST:-dist/$version}
appcast=${PULGAR_APPCAST:-appcast.xml}

PULGAR_APP=$dist/app/Pulgar.app ./crear-app.sh --universal

rm -f $dist/Pulgar-*.zip(N) $dist/Pulgar-*.md(N)
ditto -c -k --norsrc --noextattr --keepParent $dist/app/Pulgar.app $dist/Pulgar-$version.zip
rm -rf $dist/app
[[ -f Notas/$version.md ]] && cp Notas/$version.md $dist/Pulgar-$version.md

.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account pulgar --maximum-deltas 0 \
  --download-url-prefix "$prefix" --embed-release-notes \
  --link https://github.com/JusticeGG-dev/pulgar -o ${appcast:A} $dist
echo "Listo: ${dist:A}/Pulgar-$version.zip y ${appcast:A}"
