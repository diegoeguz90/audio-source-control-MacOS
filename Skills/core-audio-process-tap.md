# Skill: Core Audio Process Taps (macOS 14.4+)

Guía reutilizable para interceptar, procesar y re-enrutar el audio de aplicaciones individuales en macOS sin kexts ni drivers virtuales.

## Flujo de Implementación

1. **Descubrimiento de procesos:**
   - Consultar `kAudioHardwarePropertyProcessObjectList` en `kAudioObjectSystemObject`.
   - Leer `kAudioProcessPropertyPID` y `kAudioProcessPropertyIsRunningOutput` por cada `AudioObjectID`.
   - Excluir el PID propio (`ProcessInfo.processInfo.processIdentifier`).
   - Mantener listeners (`kAudioProcessPropertyIsRunningOutput`) en todos los objetos de audio, aunque en UI solo se muestren los que emiten audio.

2. **Creación del Tap (`CATapDescription` + `AudioHardwareCreateProcessTap`):**
   - `CATapDescription(stereoMixdownOfProcesses: [processObjectID])`
   - `muteBehavior = .mutedWhenTapped`
   - `isPrivate = true`
   - Obtener el UID del tap con `kAudioTapPropertyUID`.

3. **Aggregate Device privado (`AudioHardwareCreateAggregateDevice`):**
   - `kAudioAggregateDeviceIsPrivateKey: true`
   - `kAudioAggregateDeviceMainSubDeviceKey: targetOutputUID`
   - `kAudioAggregateDeviceClockDeviceKey: targetOutputUID`
   - `kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: targetOutputUID]]`
   - `kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID]]`
   - Evitar `kAudioAggregateDeviceTapAutoStartKey: true` si se requiere arranque inmediato en dispositivos Bluetooth.

4. **IOProc Lock-Free y Formatos de Buffer:**
   - Usar átomos C11 (`<stdatomic.h>`) para leer ganancia y mute dentro de `AudioDeviceCreateIOProcID`.
   - Manejar entrada interleaved (`1` buffer, `2` canales) hacia salida non-interleaved (`2` buffers, `1` canal) — muy común en Bluetooth/USB — además de non-interleaved→interleaved y downmix a mono.

5. **Teardown obligatorio:**
   - Orden: `AudioDeviceStop` → `AudioDeviceDestroyIOProcID` → `AudioHardwareDestroyAggregateDevice` → `AudioHardwareDestroyProcessTap`.
