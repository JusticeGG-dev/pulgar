# Pulgar

**Para Magic Mouse; proyecto independiente, sin relación con Apple.**

App de barra de menús para macOS que convierte el Magic Mouse en un mando: lo levantas y lo manejas con el pulgar.

> **Beta.** Solo se ha probado en macOS 27 con Apple Silicon. Usa API privadas de Apple (MultitouchSupport y otras): va fuera de la App Store y una actualización de macOS puede romperla.

## Requisitos

- macOS 14 (Sonoma) o posterior. En versiones anteriores a la 27 y en Mac con Intel no se ha probado todavía.
- Un Magic Mouse emparejado.

## Instalar

1. Descarga el zip de la [última versión](https://github.com/JusticeGG-dev/pulgar/releases) y descomprímelo.
2. Arrastra **Pulgar** a **Aplicaciones** (si la abres desde Descargas no podrá actualizarse).
3. Ábrela. macOS dirá que no puede verificarla: pulsa «Aceptar» (no la muevas a la Papelera).
4. Ve a **Ajustes del Sistema → Privacidad y seguridad**, baja hasta «Seguridad», pulsa **«Abrir igualmente»** y confirma. Solo hace falta la primera vez: la app no está firmada con una cuenta de Apple de pago.
5. Da los dos permisos.

Para que arranque sola, añádela en Ajustes del Sistema → General → Ítems de inicio.

## Permisos

En Ajustes del Sistema → Privacidad y seguridad, activa **Pulgar** en:

| Permiso | Para qué |
|---|---|
| **Accesibilidad** | mover el cursor, hacer clic y bloquear el movimiento del Magic Mouse |
| **Monitorización de entrada** | leer los eventos del ratón |

La app los pide al abrirse y su ventana indica cuál falta. Después pulsa «Reiniciar la app». Mientras falte Accesibilidad solo está disponible el modo Ratón y el icono sale atenuado.

## Actualizaciones

Pulgar comprueba al abrirse, una vez al día y desde el icono (**Buscar actualizaciones…**). Si hay una versión nueva avisa y la instala con un clic, conservando permisos y ajustes. Usa [Sparkle](https://sparkle-project.org) y solo instala paquetes firmados con la clave de este proyecto. La comprobación descarga [`appcast.xml`](appcast.xml) desde GitHub; la app no envía datos.

## Fallos conocidos

- En Mando, Presentación y Multimedia, **la flecha puede moverse cuando el sensor de abajo ve movimiento** (al mover el ratón sobre la mesa o al pasar un dedo junto al sensor). Al tocar el trackpad vuelve a donde estaba. En esta beta es normal.

## Uso

Cambia de modo desde el icono de la barra de menús, o mantén el clic físico quieto en el centro de la superficie hasta que se complete el anillo. Desliza corto para elegir y suelta para aplicar.

| Modo | Toques | Clic físico |
|---|---|---|
| Ratón | nada | normal, con izquierdo o derecho según **Ajustes → Zonas** (mantener en el centro: menú) |
| Mando | deslizar mueve; por la zona para deslizar: desplazar; tocar es clic; dos toques, y el segundo desliza: arrastrar; dos dedos, clic derecho | corto: clic (secundario en el lado elegido); quieto: menú; y deslizar: arriba Mission Control y abajo escritorio (se pueden cambiar), lados cambiar de escritorio; doble clic y deslizar: seleccionar palabras |
| Presentación | derecha: siguiente; izquierda: anterior | solo el menú |
| Multimedia | tocar: play/pausa; lados: anterior/siguiente; arriba/abajo: volumen | corto: play/pausa; apretar y deslizar a los lados: retroceder o avanzar 5 s |

**Menú:** mantén el clic físico quieto (en Ratón, en el centro) o dos dedos quietos hasta que se complete el anillo, desliza para elegir y levanta. Arriba está Multimedia; en el centro, Ratón, Mando y Guía; abajo, Presentación y Teclado. En Ratón solo se abre con el clic.

- **Arrastrar:** toca dos veces seguidas en el mismo sitio y, a la segunda, desliza sin levantar. Levantar suelta. Dos toques sin deslizar son un doble clic.
- **Clic derecho:** con el clic físico, en la zona elegida; si hay otro dedo apoyado fuera de ella, sale izquierdo, como en macOS. Con toques, dos dedos a la vez (solo en Mando; se apaga aparte). «Desactivado» apaga los dos.
- **±5 s (Multimedia):** exacto en Spotify, Música, TV y QuickTime; la primera vez macOS pide permiso para controlar cada una. En Safari, Chrome, Brave, Firefox, Arc, Edge e IINA se manda la flecha ← o →: el vídeo tiene que estar delante, y el salto lo decide la web (YouTube, 5 s). En otras apps suena un aviso.
- **Desplazar:** empieza el deslizamiento en la zona para deslizar (derecha por defecto; también izquierda, ambos lados o desactivada) y ve arriba o abajo. Hacia dentro mueve el cursor.
- **Zurdos:** el lado para deslizar y el del clic derecho son ajustes independientes. Si comparten lado no se estorban: deslizar desplaza, tocar es clic y apretar es clic derecho.
- **Guía:** desde el icono o desde el menú (elegirla otra vez la cierra).
- **Ajustes:** Zonas (ratón virtual con los dedos en vivo, lado y ancho de la zona para deslizar y del clic derecho), Puntero, Toques, Desplazar (velocidad y dirección, solo en Mando), Gestos (qué hacen arriba y abajo) y General.
- **Emergencia:** ⌃⌥⌘M vuelve a Ratón. Al salir de la app, o si falla, el ratón queda normal.
- El trackpad y otros ratones funcionan igual en todos los modos.

Mientras el sensor detecta movimiento, los dedos no mueven el cursor ni desplazan, arrastran o hacen gestos; vuelven a contar al pararlo.

Para no disparar nada al coger el ratón se ignoran: tres o más dedos que caen a la vez, los dedos con forma de agarre y los toques mientras el ratón se está moviendo.

### Teclado en pantalla

Ábrelo o ciérralo desde el menú (abajo y a la derecha) o desde el icono de la barra. No quita el foco: escribe en la app donde estabas, también a pantalla completa. Si estabas en Presentación o Multimedia, pasa a Mando.

- **Escribir:** lleva el cursor a la tecla (se pone azul) y toca. Vale también el clic físico, el trackpad u otro ratón.
- **Fijas (naranja):** Mayús, Control, Opción y Cmd valen para la tecla siguiente; otro toque las quita. Bloq Mayús se queda hasta que la vuelves a tocar. «Tilde» y después la vocal: á; Mayús, tilde y u: ü.
- **123:** números y el resto de símbolos.
- **Borrar y flechas:** deja el dedo quieto encima, o mantén el clic, y repiten.
- **Mover y cambiar de tamaño:** deja el dedo quieto en la barra de arriba (o aprieta el clic) y desliza; la esquina de arriba a la derecha cambia el tamaño. Recuerda sitio y tamaño.
- **Desplazar** con el cursor encima del teclado mueve la ventana que hay debajo.
- Los atajos usan la distribución activa del Mac: ⌘ñ no hace nada si esa distribución no tiene ñ. El texto sale bien con cualquiera.

### Probar los escritorios y Mission Control

En modo Mando, mantén el clic físico y desliza **enseguida** (si te quedas quieto 0,7 s se abre el menú):

- Arriba: Mission Control. Repítelo para cerrarlo.
- Abajo: mostrar el escritorio. Repítelo para recuperar las ventanas.
- Izquierda: escritorio siguiente (el de la derecha). Derecha: el anterior, como en el trackpad.

Necesitas al menos dos escritorios (se añaden en Mission Control) y cambia el de la pantalla donde está el puntero.

### Atajos que envía

- Cambiar de escritorio: ⌃← y ⌃→, que deben estar activos en Ajustes del Sistema → Teclado → Funciones rápidas → Mission Control.

## Compilar

Con Xcode instalado:

```sh
swift test
./crear-app.sh
open build/Pulgar.app
```

`crear-app.sh` firma la app con un certificado propio, «Pulgar (firma local)», que crea la primera vez en tu llavero de inicio. Sirve solo para firmar código y no se marca como de confianza; gracias a él los permisos se conservan entre compilaciones.

- `Sources/GestureCore`: la lógica de gestos, sin hardware, cubierta por las pruebas.
- `Sources/Pulgar`: lectura táctil, bloqueo de eventos, actualizaciones e interfaz.
- `./empaquetar.sh`: zip universal firmado y `appcast.xml` (solo para quien publica: necesita la clave de actualizaciones).

## Registro

`~/Library/Logs/Pulgar.log` es del arranque actual; el anterior queda en `Pulgar.anterior.log`. Se queda en tu Mac. Guarda las acciones con su origen y las posiciones de los dedos sobre el ratón (no lo que escribes ni lo que hay en pantalla; con el cursor sobre el teclado en pantalla no se anota el recorrido de los dedos). Las posiciones se pueden desactivar en Ajustes.

## Licencia

[MIT](LICENSE). Incluye [Sparkle](https://github.com/sparkle-project/Sparkle), con su propia licencia.
