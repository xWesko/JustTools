# Toolbar

[![Versión](https://img.shields.io/github/v/release/xWesko/JustTools?label=versi%C3%B3n&color=orange)](https://github.com/xWesko/JustTools/releases/latest)
[![Descargas](https://img.shields.io/github/downloads/xWesko/JustTools/total?label=descargas&color=brightgreen)](https://github.com/xWesko/JustTools/releases)
[![Licencia](https://img.shields.io/badge/licencia-MIT-blue)](LICENSE)
![Plataforma](https://img.shields.io/badge/plataforma-macOS%2014%2B-lightgrey)
[![Guía](https://img.shields.io/badge/gu%C3%ADa-instalar-yellow)](#instalar)

App para la barra de menús de macOS (14 o posterior) con uso de CPU, RAM y red, liberación de memoria,
historial del portapapeles y modo para evitar la suspensión.

**[Descargar la última versión](https://github.com/xWesko/JustTools/releases/latest)**

| Sistema | Liberar RAM | Portapapeles |
|:---:|:---:|:---:|
| <img src="docs/sistema.png" width="260" alt="Panel con el uso de CPU, memoria, red y las apps que más consumen"> | <img src="docs/liberar-ram.png" width="260" alt="Lista para elegir qué apps cerrar y liberar RAM"> | <img src="docs/portapapeles.png" width="260" alt="Historial del portapapeles"> |

<sub>Capturas con datos de ejemplo.</sub>

## Instalar

### Con el .dmg

1. Abre `Toolbar-1.2.0.dmg` y arrastra **Toolbar** a **Applications**.
2. Expulsa el disco y abre Toolbar desde Aplicaciones. No sale en el Dock: aparece en la barra de menús.
3. Si quieres, activa «Abrir al iniciar sesión» en el panel.

La app no está notarizada por Apple. Si descargaste el .dmg o te lo enviaron, macOS la bloqueará la
primera vez. Si confías en quien te lo dio, ve a Ajustes del Sistema > Privacidad y seguridad y pulsa
**Abrir igualmente**.

### Desde el código

Requiere Xcode.

    ./build.sh --instalar   # compila, copia a /Applications y abre la app
    ./build.sh --dmg        # crea dist/Toolbar-1.2.0.dmg (Apple Silicon e Intel)
    ./build.sh              # solo compila dist/Toolbar.app

### Actualizar o desinstalar

Para actualizar, sal de Toolbar y reemplaza la app en Aplicaciones. Para desinstalarla, desactiva
«Abrir al iniciar sesión», pulsa «Salir» y mueve la app a la Papelera. Si añadiste la regla opcional
de `purge`, quítala también (ver abajo).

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

    echo "$USER ALL=(root) NOPASSWD: /usr/sbin/purge \"\"" | sudo tee /etc/sudoers.d/toolbar-purge
    sudo chmod 440 /etc/sudoers.d/toolbar-purge
    sudo visudo -c

Para quitarlo: `sudo rm /etc/sudoers.d/toolbar-purge`.

## Portapapeles

Guarda los últimos 30 textos, archivos o imágenes (50 MB en total). Haz clic en uno para copiarlo de nuevo.

- Vive solo en memoria: no se escribe en disco y se borra al salir.
- Ignora lo que los gestores de contraseñas marcan como confidencial. Una contraseña copiada desde
  una app que no la marque sí aparecerá; quítala con ✕.
- macOS puede pedir permiso al copiar. Para que no insista, permite siempre el acceso de Toolbar en
  Ajustes del Sistema > Privacidad y seguridad. Al recompilar la app puede volver a pedirlo.

## Evitar suspensión

Mantiene encendidos el Mac y la pantalla, sin límite o por un tiempo; aparece ☕ en la barra.
No impide la suspensión al cerrar la tapa ni al elegir Reposo.

## Red

Muestra la velocidad actual y el total del día por Wi-Fi y Ethernet. El total solo cuenta mientras
Toolbar está abierta. «Ver en la barra» añade la velocidad a la barra de menús.

## Notas

- El % de CPU de cada app usa la escala del Monitor de Actividad: 100 % = un núcleo completo.
- La lista incluye solo los procesos de tu usuario; macOS no deja ver los del sistema sin ser root.

## Diagnóstico

    dist/Toolbar.app/Contents/MacOS/Toolbar --diagnostico
    dist/Toolbar.app/Contents/MacOS/Toolbar --captura panel.png
    dist/Toolbar.app/Contents/MacOS/Toolbar --captura panel.png --portapapeles
    swift test

Con `--ejemplo` la captura usa datos inventados; con `--liberar` muestra la lista de Liberar RAM.

## Licencia

[MIT](LICENSE)
