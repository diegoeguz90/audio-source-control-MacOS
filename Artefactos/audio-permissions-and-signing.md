# Permisos de Audio y Firma Local en macOS

## Permiso de Grabación de Audio del Sistema
- `Resources/Info.plist` incluye `NSAudioCaptureUsageDescription`, que activa el diálogo nativo de macOS para **Grabación de audio del sistema**.
- `Resources/AudioSourceControl.entitlements` desactiva App Sandbox (`com.apple.security.app-sandbox = false`), requisito necesario para crear Process Taps privados en Core Audio.
- Si el permiso fue denegado o necesita revisión manual:
  **Ajustes del Sistema > Privacidad y seguridad > Grabación de pantalla y audio del sistema > Solo grabación de audio del sistema**.

## Firma Ad-Hoc vs Certificado Local
- **Firma Ad-Hoc (`-`)**: Funciona de inmediato sin preparación previa. Si recompilas el binario, el CDHash cambia y macOS puede volver a solicitar el permiso de audio.
- **Certificado Autofirmado en Acceso a Llaveros**: Permite recompilar conservando la identidad de firma:
  ```bash
  CODESIGN_IDENTITY="NombreDelCertificado" ./scripts/build_app.sh release
  ```
