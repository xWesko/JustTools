# Toolbar

App para la barra de menús de macOS (14 o posterior) con uso de CPU, RAM y red, liberación de memoria,
historial del portapapeles y modo para evitar la suspensión.

## Instalar

    ./build.sh --instalar

Sin `--instalar` solo deja la app en `dist/Toolbar.app`.

## Liberar memoria

- **Cerrar apps** (botón ✕): es lo que de verdad reduce la RAM usada. La app puede pedirte guardar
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
