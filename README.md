<img src="docs/icono.png" width="112" alt="Icono de JustTools">

# JustTools

[![Versión](https://img.shields.io/github/v/release/xWesko/JustTools?label=versi%C3%B3n&color=orange)](https://github.com/xWesko/JustTools/releases/latest)
[![Descargas](https://img.shields.io/github/downloads/xWesko/JustTools/total?label=descargas&color=brightgreen)](https://github.com/xWesko/JustTools/releases)
[![Licencia](https://img.shields.io/badge/licencia-MIT-blue)](LICENSE)
![Plataforma](https://img.shields.io/badge/plataforma-macOS%2014%2B-lightgrey)
[![Guía](https://img.shields.io/badge/gu%C3%ADa-instalar-yellow)](#instalar)

App para la barra de menús de macOS (14 o posterior) con monitor del sistema, temperatura de la CPU,
liberación de memoria, limpieza del disco, historial del portapapeles, modo para evitar la suspensión, conversor
multimedia y herramientas para desarrolladores.

**[Descargar la última versión](https://github.com/xWesko/JustTools/releases/latest)**

| Inicio | Monitor del sistema | Temperatura |
|:---:|:---:|:---:|
| <img src="docs/inicio.png" width="260" alt="Inicio con las trece herramientas"> | <img src="docs/sistema.png" width="260" alt="CPU, memoria, disco, red y batería"> | <img src="docs/temperatura.png" width="260" alt="Temperatura de CPU y GPU, y ventiladores"> |

| Liberar RAM | Limpiar unidad | Desarrollo |
|:---:|:---:|:---:|
| <img src="docs/liberar-ram.png" width="260" alt="Lista para elegir qué apps cerrar y liberar RAM"> | <img src="docs/limpiar-unidad.png" width="260" alt="Categorías de archivos que se pueden limpiar y su tamaño"> | <img src="docs/desarrollo.png" width="260" alt="Versiones de PHP, Node y npm, e IP local y pública"> |

| Puertos en uso | Limpiar proyectos | Utilidades |
|---|---|---|
| <img src="docs/puertos.png" width="260" alt="Puertos en uso con el programa y la carpeta de cada uno"> | <img src="docs/proyectos.png" width="260" alt="Proyectos con carpetas que se pueden volver a crear y su tamaño"> | <img src="docs/utilidades.png" width="260" alt="JSON con formato"> |

**Multimedia**

<img src="docs/multimedia.png" width="620" alt="Ventana para convertir videos, audios e imágenes">

<sub>Capturas con datos de ejemplo.</sub>

## Instalar

### Con el .dmg

1. Abre `JustTools-1.6.0.dmg` y arrastra **JustTools** a **Applications**.
2. Expulsa el disco y abre JustTools desde Aplicaciones. No sale en el Dock: aparece en la barra de menús.
3. Si quieres, activa «Abrir al iniciar sesión» en los Ajustes del panel (el engrane).

La app no está notarizada por Apple. Si descargaste el .dmg o te lo enviaron, macOS la bloqueará la
primera vez. Si confías en quien te lo dio, ve a Ajustes del Sistema > Privacidad y seguridad y pulsa
**Abrir igualmente**.

### Desde el código

Requiere Xcode, python3 y pkg-config. La primera vez también compila ffmpeg, y tarda varios minutos.

    ./build.sh --instalar   # compila, copia a /Applications y abre la app
    ./build.sh --dmg        # crea dist/JustTools-1.6.0.dmg (Apple Silicon e Intel)
    ./build.sh              # solo compila dist/JustTools.app

### Actualizar o desinstalar

Hasta la versión 1.2 la app se llamaba **Toolbar**. Si la tienes, desactiva en ella «Abrir al iniciar sesión», ciérrala
y bórrala de Aplicaciones: JustTools conserva tus ajustes.

Para actualizar, sal de JustTools y reemplaza la app en Aplicaciones. Para desinstalarla, desactiva
«Abrir al iniciar sesión», pulsa «Salir de JustTools» ahí mismo y mueve la app a la Papelera. Si añadiste la regla opcional
de `purge`, quítala también (ver abajo).

## Monitor del sistema

Muestra CPU, memoria, disco, red y batería. Haz clic en CPU o Memoria para ver el uso por app.

En **Ajustes** (el engrane) eliges qué aparece en la barra de menús: CPU, memoria, temperatura, red, espacio libre
o batería. Si no eliges nada, queda solo el icono.

## Temperatura

Lee los sensores del Mac sin permisos de administrador, en °C o °F. Cada grupo es el promedio de sus sensores, así
que puede diferir unos grados de otras apps. Apple no documenta estos sensores: están comprobados en un
MacBook Pro con M2 Pro y en otros modelos podrían faltar algunos.

## Multimedia

Arrastra videos, audios o imágenes, elige el resultado y pulsa **Convertir**. Puedes mezclar varios archivos.

| Origen | Se convierte a |
|---|---|
| Video | MP4, MP4 ligero (HEVC), MOV, WebM, GIF o solo el audio (MP3, M4A, WAV) |
| Audio | MP3, M4A, WAV, FLAC |
| Imagen, incluido HEIC | JPG, PNG, HEIC, WebP |

- También cambia el tamaño (4K, 1080p, 720p, 480p, la mitad o un ancho exacto), recorta al centro (1:1, 9:16, 4:5,
  16:9), gira, corta un tramo y quita el audio.
- Los originales no se modifican y nunca se reemplaza un archivo: si el nombre ya existe, se crea otro.
- Las imágenes convertidas no conservan los metadatos, como la ubicación.
- No hace falta instalar nada más: ffmpeg viene dentro de la app.

## Desarrollo

Muestra las versiones de PHP, Node y npm y tus IP, con un botón para copiar cada dato.

- Las versiones son las que usaría tu terminal, así que respeta ServBay, Homebrew, nvm y similares. Elige la
  carpeta de un proyecto si cambias de versión según el proyecto.
- La IP pública se consulta en [api.ipify.org](https://www.ipify.org) solo al abrir esta pantalla o al actualizarla.

## Puertos en uso

Muestra qué programa ocupa cada puerto TCP, desde qué carpeta y si otros equipos de tu red pueden verlo. Pulsa ✕ para
cerrarlo; si no responde, puedes forzarlo. Con clic derecho lo abres en el navegador. Solo aparecen los programas de tu
usuario, y los de macOS no se pueden cerrar desde aquí.

## Limpiar proyectos

Elige la carpeta donde guardas tus proyectos y marca los que quieras limpiar. Busca `node_modules`, `.next`, `.nuxt`,
`vendor` (Composer), `Pods`, `target` (Rust), `.build` (Swift), `.venv` y `venv`.

- Todo va a la **Papelera**: el espacio se recupera al vaciarla.
- Solo aparece una carpeta si el proyecto tiene el archivo para volver a crearla, como `package.json` o `composer.json`.
- Omite las carpetas que guardas en git y no deja marcar los proyectos en uso.

## Utilidades

Da formato a JSON sin cambiar el orden ni los números, lee tokens JWT (sin comprobar la firma), codifica y decodifica
Base64, genera UUID y convierte fechas Unix. Todo se procesa en tu Mac.

## Selector de color

Toma un color de cualquier parte de la pantalla y lo copia en HEX. También muestra RGB, HSL y los últimos 14 colores.

## Actualizaciones

Una vez al día consulta en GitHub si hay una versión nueva y te avisa en Inicio; no descarga ni instala nada. Puedes
desactivarlo en Ajustes. Esa consulta y la de la IP pública son las únicas conexiones a internet que hace JustTools.

## Liberar memoria

Pulsa **Liberar RAM**, marca las apps que quieras cerrar y elige si vaciar también la caché. Verás
cada paso mientras ocurre y, al final, cuánto se liberó, con la comparación de antes y después. El resultado
sale también unos segundos en la barra de menús, por si el panel se cierra al pedir la contraseña.

- **Cerrar apps** (ahí o con el botón ✕ de la lista): es lo que de verdad reduce la RAM usada. La app puede pedirte guardar
  antes de cerrarse. Con clic derecho aparece «Forzar salida…», que descarta lo no guardado.
- **Vaciar caché**: ejecuta `/usr/sbin/purge`. Sube la memoria «libre», pero no la presión real:
  macOS ya recupera esa caché cuando la necesita, y lo que uses después puede tardar más en abrir.

### Vaciar caché sin contraseña (opcional)

Permite a tu usuario ejecutar solo `purge`, sin argumentos, como administrador:

    echo "$USER ALL=(root) NOPASSWD: /usr/sbin/purge \"\"" | sudo tee /etc/sudoers.d/justtools-purge
    sudo chmod 440 /etc/sudoers.d/justtools-purge
    sudo visudo -c

Para quitarlo: `sudo rm /etc/sudoers.d/justtools-purge`.

## Limpiar unidad

Escanea sin borrar nada; tú eliges qué limpiar y al final ves cuánto se liberó.

| Categoría | Marcada de inicio | Qué borra |
|---|:---:|---|
| Registros | Sí | Registros de tus apps con más de un día |
| Caché de apps | Sí | Archivos que las apps vuelven a crear |
| Caché de navegadores | Sí | Chrome, Firefox, Edge, Brave y Safari; no toca contraseñas, historial ni sesiones |
| Caché de Mail | Sí | No toca correos ni adjuntos |
| Compilaciones de Xcode | Sí | DerivedData |
| Papelera | No | **Para siempre**; pide confirmación |
| Soporte de iOS en Xcode | No | Xcode lo copia otra vez al conectar un dispositivo |
| Actualizaciones de iOS | No | Archivos .ipsw descargados |
| Copias de seguridad de iOS | No | **Para siempre**; pide confirmación |

- Lo que borra no pasa por la Papelera.
- Omite la caché de las apps abiertas, la de macOS y la de herramientas que guardan ahí modelos o programas.
- La papelera, Mail, Safari y las copias de iOS necesitan **Acceso total al disco**, en Ajustes del Sistema >
  Privacidad y seguridad. Sin él aparecen como «Sin acceso» y lo demás funciona igual.

## Portapapeles

Guarda los últimos 30 textos, archivos o imágenes (50 MB en total). Haz clic en uno para copiarlo de nuevo.

- Vive solo en memoria: no se escribe en disco y se borra al salir.
- Ignora lo que los gestores de contraseñas marcan como confidencial. Una contraseña copiada desde
  una app que no la marque sí aparecerá; quítala con ✕.
- macOS puede pedir permiso al copiar. Para que no insista, permite siempre el acceso de JustTools en
  Ajustes del Sistema > Privacidad y seguridad. Al recompilar la app puede volver a pedirlo.

## Evitar suspensión

Mantiene encendidos el Mac y la pantalla, sin límite o por un tiempo; aparece ☕ en la barra.
No impide la suspensión al cerrar la tapa ni al elegir Reposo.

## Red

<img src="docs/red.png" width="260" alt="Velocidad, direcciones y datos del Wi-Fi, con botones para copiar">

Haz clic en cualquier dato para copiarlo, o en **Copiar todo**: IP, IPv6, router, dirección MAC, seguridad, canal, señal,
ruido, velocidad, modo, MCS y NSS. macOS solo muestra la MAC en uso, el nombre de la red, el BSSID y el país si das permiso
de Localización; JustTools no consulta tu ubicación.

Muestra la velocidad actual y el total del día por Wi-Fi y Ethernet. El total solo cuenta mientras
JustTools está abierta. Puedes añadir la velocidad a la barra de menús en Ajustes.

## Notas

- El % de CPU de cada app usa la escala del Monitor de Actividad: 100 % = un núcleo completo.
- La lista incluye solo los procesos de tu usuario; macOS no deja ver los del sistema sin ser root.

## Diagnóstico

    dist/JustTools.app/Contents/MacOS/JustTools --diagnostico
    dist/JustTools.app/Contents/MacOS/JustTools --captura panel.png
    dist/JustTools.app/Contents/MacOS/JustTools --captura panel.png --vista drive --ejemplo
    dist/JustTools.app/Contents/MacOS/JustTools --escanear
    dist/JustTools.app/Contents/MacOS/JustTools --proyectos ~/Sitios
    swift test

`--escanear` y `--proyectos` listan lo que se limpiaría, sin tocar nada. `--vista` acepta `inicio`, `biblioteca`,
`ajustes`, `procesos`, `barra`, `monitor`, `temperature`, `memory`, `drive`, `clipboard`, `awake`, `network`,
`media`, `developer`, `ports`, `projects`, `utilities` y `color`; `--ejemplo` usa datos inventados, y con
`--proceso` o `--resultado` muestra esas etapas.

## Licencia

El código de JustTools usa la licencia [MIT](LICENSE).

La app incluye, como programa aparte, [FFmpeg](https://ffmpeg.org) 9.1 bajo la
[LGPL 2.1](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html), compilado sin partes GPL y sin modificar, con LAME
(LGPL), libvpx, Opus, libwebp y dav1d (BSD). [`scripts/build-ffmpeg.sh`](scripts/build-ffmpeg.sh) contiene las versiones
y opciones exactas para compilarlo o reemplazarlo, y el código fuente se adjunta en cada release. Las licencias completas
están en Ajustes > Licencias. FFmpeg es una marca de Fabrice Bellard; este proyecto no está afiliado a FFmpeg.
