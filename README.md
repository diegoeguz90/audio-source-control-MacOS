# AudioSourceControl

Aplicación nativa, minimalista y gratuita para macOS (**14.4+**, Apple Silicon & Intel) escrita en Swift, AppKit (`NSStatusItem` + `NSPopover`) y SwiftUI que vive exclusivamente en la barra de menú y permite controlar el **volumen**, **silenciar** y **enrutar la salida de audio** de cada aplicación de forma independiente mediante **Core Audio Process Taps**, sin drivers virtuales ni dependencias de terceros.

## Características
- **Control por aplicación**: Slider de volumen (0%–100% con curva perceptual y boost opcional hasta 150%) y botón de Mute independiente.
- **Enrutamiento de salida por app**: Envía cada aplicación a un dispositivo distinto (bocinas integradas, auriculares, Bluetooth, USB DAC, etc.) o al dispositivo predeterminado del sistema.
- **Solo apps activas**: Filtra automáticamente para mostrar únicamente las aplicaciones que están emitiendo audio en el momento.
- **Real-time safe y lock-free**: Procesamiento PCM `Float32` en `AudioDeviceCreateIOProcID` usando átomos C11 (`CAudioAtomics`), compatible con buffers interleaved, non-interleaved y mono.
- **Limpieza garantizada**: Destruye todos los IOProcs, Aggregate Devices y Taps al cerrar una app o salir, evitando que alguna app quede muda.

## Estructura del Repositorio

```text
audio-source-control/
├── Package.swift                          # Definición del Swift Package (macOS 14.4+)
├── Makefile                               # Comandos rápidos: build, install, run, clean
├── Agents.md                              # Reglas de operación para agentes de IA
├── Logs.md                                # Registro cronológico de cambios
├── README.md                              # Documentación principal del repositorio
├── .gitignore                             # Exclusiones para Git
├── Resources/
│   ├── Info.plist                         # LSUIElement, NSAudioCaptureUsageDescription, AppIcon
│   ├── AudioSourceControl.entitlements    # App Sandbox desactivado para Core Audio Taps
│   └── AppIcon.icns                       # Ícono nativo de la aplicación
├── scripts/
│   └── build_app.sh                       # Compilación, empaquetado .app y firma codesign
├── Sources/
│   ├── CAudioAtomics/                     # Módulo C11 lock-free (<stdatomic.h>)
│   └── AudioSourceControl/
│       ├── App/AudioSourceControlApp.swift
│       ├── Audio/
│       │   ├── AudioMonitor.swift         # Descubrimiento de procesos y dispositivos
│       │   ├── ProcessTapController.swift # Taps, Aggregate Devices e IOProc
│       │   └── VolumeStore.swift          # Persistencia por bundleIdentifier
│       └── UI/MenuBarView.swift           # Interfaz adaptativa en barra de menú
├── Skills/                                # Guías técnicas reutilizables
│   ├── core-audio-process-tap.md
│   └── macos-spm-app-bundle.md
└── Artefactos/                            # Documentos de arquitectura y permisos
    ├── architecture.md
    └── audio-permissions-and-signing.md
```

## Compilar, Instalar y Ejecutar

```bash
# Compilar en release, empaquetar, firmar ad-hoc e instalar en /Applications
make install

# Ejecutar la aplicación instalada
open /Applications/AudioSourceControl.app
```

Para firmar con un certificado local propio (y conservar el permiso de audio entre recompilaciones):
```bash
CODESIGN_IDENTITY="NombreDelCertificado" ./scripts/build_app.sh release
```

## Permiso de Grabación de Audio del Sistema
Al controlar o re-enrutar una app por primera vez, macOS solicitará permiso de **Grabación de audio del sistema**. Si necesitas activarlo manualmente:
**Ajustes del Sistema > Privacidad y seguridad > Grabación de pantalla y audio del sistema > Solo grabación de audio del sistema**.

## Licencia
Distribuido bajo la licencia [MIT](LICENSE).
