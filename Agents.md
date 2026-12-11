# Agents.md — Reglas de Operación para Agentes de IA

Este documento define las reglas, convenciones y restricciones obligatorias para cualquier agente de IA que trabaje en **AudioSourceControl**.

## 1. Entorno y Toolchain
- **Plataforma objetivo:** macOS 14.4+ (Apple Silicon & Intel).
- **Lenguajes:** Swift (SwiftPM `swift-tools-version: 5.10`) y C11 (`CAudioAtomics` con `<stdatomic.h>`).
- **Compilación sin Xcode completo:** Este entorno puede compilar con Command Line Tools (`swift build` / `make build` / `make install`). **No** introducir macros de SwiftUI que dependan de `SwiftUIMacros` (`@State`, `@Observable`, etc.) salvo que se verifique su disponibilidad en Command Line Tools; usar `ObservableObject`, `@Published`, `@ObservedObject` y bindings explícitos.
- **No instalar dependencias externas:** Mantener cero dependencias de terceros y cero drivers virtuales de audio.

## 2. Reglas Críticas de Core Audio y Tiempo Real
- **Callback `processTapIOProc` 100% real-time safe:**
  - Prohibido asignar memoria (`malloc`, `Array`, closures que capturen objetos, Swift ARC), usar locks bloqueantes (`NSLock`, `DispatchSemaphore`, `os_unfair_lock`), o llamar a Objective-C/Swift runtime dentro del `AudioDeviceIOProc`.
  - Toda comunicación de ganancia y mute entre la UI y el hilo de audio debe hacerse mediante `CAudioAtomics` (`AudioGainState` con `_Atomic float` / `_Atomic bool`).
- **Compatibilidad de formatos/canales (Bluetooth, USB, Built-in):**
  - El `IOProc` debe soportar entrada interleaved/non-interleaved y salidas estéreo interleaved, non-interleaved o mono.
  - En Aggregate Devices, configurar `kAudioAggregateDeviceMainSubDeviceKey` y `kAudioAggregateDeviceClockDeviceKey` con el `outputDeviceUID` destino, y `kAudioSubTapDriftCompensationKey: true` en el tap.
- **Limpieza garantizada:**
  - Todo tap creado debe destruirse en orden estricto: `AudioDeviceStop` → `AudioDeviceDestroyIOProcID` → `AudioHardwareDestroyAggregateDevice` → `AudioHardwareDestroyProcessTap` → `gainStatePtr.deallocate()`.
  - `applicationWillTerminate` y el cierre de procesos (`NSWorkspace.didTerminateApplicationNotification` / salida de audio detenida) deben liberar los taps inmediatamente para no dejar ninguna app muda.

## 3. UI y Persistencia
- Mantener la app exclusivamente en la barra de menú (`LSUIElement = true`, `NSStatusItem` + `NSPopover` con `NSHostingController.sizingOptions = [.preferredContentSize]`).
- Filtrar la lista de procesos para mostrar únicamente apps que están emitiendo audio activamente (`kAudioProcessPropertyIsRunningOutput != 0`), manteniendo listeners sobre todos los procesos de audio para reaccionar al instante.
- Persistir volumen, mute y `outputDeviceUID` por `bundleIdentifier` en `UserDefaults` (`VolumeStore`).

## 4. Documentación y Flujo de Trabajo
- Registrar todo cambio relevante en `Logs.md`.
- Mantener actualizados `README.md`, `Skills/` y `Artefactos/` cuando cambie la arquitectura o el proceso de build.
- Antes de dar por terminada una tarea, compilar con `make install` (o `make build`) y verificar código de salida `0`.
