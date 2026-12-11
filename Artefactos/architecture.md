# Arquitectura de AudioSourceControl

## Diagrama de Componentes

```mermaid
flowchart LR
    UI["MenuBarView (SwiftUI)"] -->|Volumen / Mute / Salida| Store["VolumeStore (UserDefaults)"]
    UI -->|Comandos| Tap["ProcessTapController"]
    Monitor["AudioMonitor (Core Audio Listeners)"] -->|Apps activas y Salidas| UI
    Monitor -->|Cambios de salida / Cierre de app| Tap
    Tap -->|Atomic Gain & Mute| Atomics["CAudioAtomics (C11 stdatomic)"]
    Atomics -->|Lectura lock-free| IOProc["processTapIOProc (AudioDeviceIOProc)"]
    Tap -->|Crea/Destruye| CoreAudio["CATapDescription + AggregateDevice"]
    CoreAudio --> IOProc
```

## Responsabilidades
- **`AudioMonitor`**: Descubrimiento de procesos de audio (`kAudioProcessPropertyIsRunningOutput != 0`) y dispositivos de salida (`kAudioDevicePropertyStreamConfiguration`).
- **`ProcessTapController`**: Ciclo de vida de taps, Aggregate Devices privados, conversión de formato de buffers (interleaved / non-interleaved / mono) y limpieza en `applicationWillTerminate`.
- **`CAudioAtomics`**: Puente C11 lock-free (`AudioGainState`) para comunicación en tiempo real sin locks ni allocations.
- **`VolumeStore`**: Persistencia por `bundleIdentifier` (`volume`, `isMuted`, `outputDeviceUID`).
- **`MenuBarView`**: Ventana adaptativa alojada en `NSPopover` (`NSStatusItem` + `NSHostingController` con `sizingOptions = [.preferredContentSize]`) con controles ergonómicos y selector de salida por aplicación.
