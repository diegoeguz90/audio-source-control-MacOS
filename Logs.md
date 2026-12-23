# Logs.md — Registro de Cambios del Proyecto

## [2026-12-22]
### Mejorado
- **Ícono fijo de barra de menú (`AudioSourceControlApp.swift`)**: se eliminó el cambio dinámico a `slider.horizontal.3` cuando hay taps activos, manteniendo `speaker.wave.2.fill` de forma fija.
- **Cierre confiable del popover al hacer clic fuera (`AudioSourceControlApp.swift`)**: se añadió conformidad a `NSPopoverDelegate` y un monitor global de eventos (`NSEvent.addGlobalMonitorForEvents` para `.leftMouseDown` y `.rightMouseDown`) que se registra al abrir el popover y se limpia en `popoverDidClose` / `applicationWillTerminate`.

## [2026-12-12]
### Corregido
- **Orden de actualización de dispositivos en `AudioMonitor.swift` y respaldo en `ProcessTapController.swift`**: al desconectarse un dispositivo de salida (ej. Bluetooth `Echo Pop-6KX`), `refreshDefaultOutputDevice()` ahora se ejecuta antes que `refreshOutputDevices()` y `handleOutputDevicesChanged` valida que el UID destino exista en `availableUIDs` para evitar recrear taps sobre dispositivos desconectados.
- **Liberación automática de taps al volver al estado por defecto (`ProcessTapController.swift`)**: `applyAudioSettings` destruye el tap activo cuando la app regresa a 100% de volumen, sin silencio y con salida predeterminada.

## [2026-12-11]
### Añadido
- **Estructura inicial del proyecto** (`Package.swift`, `CAudioAtomics`, `AudioMonitor`, `ProcessTapController`, `VolumeStore`, `MenuBarView`, `AudioSourceControlApp`).
- **Control de audio nativo sin drivers** mediante Core Audio Process Taps (`CATapDescription`, `AudioHardwareCreateProcessTap`), Aggregate Devices privados y `AudioDeviceCreateIOProcID` lock-free con C11 `<stdatomic.h>`.
- **Ícono nativo de la aplicación** (`Resources/AppIcon.icns`) generado e integrado en `Resources/Info.plist` y `scripts/build_app.sh`.
- **Target `install` en `Makefile`** para empaquetar, firmar ad-hoc e instalar en `/Applications/AudioSourceControl.app`.
- **Enrutamiento de salida por aplicación**: descubrimiento de dispositivos con canales de salida (`kAudioHardwarePropertyDevices` + `kAudioDevicePropertyStreamConfiguration`), selector `Salida:` por app en `MenuBarView` y persistencia de `outputDeviceUID` en `VolumeStore`.
- **Documentación del repositorio**: `Agents.md`, `Logs.md`, `Skills/`, `Artefactos/`, `README.md` y `.gitignore`.
- **Licencia abierta**: `LICENSE` (MIT License).

### Mejorado
- **Interfaz adaptativa (`MenuBarView.swift`)**: ancho ampliado a `400 pt`, altura adaptativa con `.fixedSize(horizontal: false, vertical: true)` para `<= 6` apps y `ScrollView` de `440 pt` para `> 6`, controles `.controlSize(.regular)` y botones de `28×28 pt`.
- **Filtro de apps activas (`AudioMonitor.swift`)**: la lista muestra únicamente aplicaciones con `kAudioProcessPropertyIsRunningOutput != 0`, manteniendo listeners en todos los procesos de audio para detectar inicios y paradas al instante.

### Corregido
- **Compatibilidad con `CommandLineTools` sin Xcode completo**: eliminación de `@State` en `AppAudioRow` para evitar el error de `SwiftUIMacros.StateMacro` no encontrado.
- **Estabilidad visual del popover (`main.swift`, `AudioSourceControlApp.swift`, `MenuBarView.swift`)**: migración de `MenuBarExtra` a punto de entrada AppKit puro (`main.swift` + `AppDelegate` + `NSStatusItem` + `NSPopover` con `NSHostingController.sizingOptions = [.preferredContentSize]`) para evitar desplazamientos verticales, huecos superiores o ventanas vacías al cambiar dinámicamente el número de apps o mostrar/ocultar el banner de error; ajuste del umbral de `ScrollView` a `> 4` apps y limpieza de layout en `MenuBarView`.
- **Audio en dispositivos Bluetooth (ej. Alexa)**: soporte en `processTapIOProc` para conversión entre buffers interleaved y non-interleaved y downmix a mono, eliminación de `kAudioAggregateDeviceTapAutoStartKey: true` y asignación explícita de `kAudioAggregateDeviceClockDeviceKey` al dispositivo destino.
