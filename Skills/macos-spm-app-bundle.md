# Skill: Empaquetado y Firma de App macOS con SwiftPM (sin Xcode completo)

Guía reutilizable para compilar y distribuir una app SwiftUI nativa como `.app` usando únicamente Command Line Tools.

## Pasos clave

1. **Compilar el binario con SwiftPM:**
   ```bash
   swift build -c release
   BIN_PATH="$(swift build -c release --show-bin-path)/MiApp"
   ```
2. **Evitar macros dependientes de Xcode en Command Line Tools:**
   - En algunos SDKs de macOS bajo Command Line Tools sin `Xcode.app`, `@State` puede fallar por falta del plugin `SwiftUIMacros`. Usar `ObservableObject`, `@Published`, `@ObservedObject` y `Binding` explícitos garantiza compilación limpia con `swift build`.
3. **Generar `.icns` desde imagen fuente:**
   - Usar `sips -s format png -z <size> <size>` para crear los tamaños `16x16` hasta `512x512@2x` dentro de `AppIcon.iconset/`.
   - Ejecutar `iconutil -c icns AppIcon.iconset -o Resources/AppIcon.icns`.
4. **Construir estructura `.app`:**
   - `MiApp.app/Contents/MacOS/MiApp`
   - `MiApp.app/Contents/Info.plist` (con `LSUIElement = true` para apps de barra de menú y `CFBundleIconFile = AppIcon`)
   - `MiApp.app/Contents/Resources/AppIcon.icns`
5. **Firma local:**
   - Ad-hoc: `codesign --force --deep --sign - --entitlements ... MiApp.app`
   - Certificado local autofirmado (para conservar permisos TCC entre recompilaciones): crear certificado `Code Signing` en Acceso a Llaveros y pasar su nombre en `CODESIGN_IDENTITY`.
