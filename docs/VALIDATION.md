# Validación

Prototipo local probado el 10-12-2026 en Windows 10 x64 con Rust MSVC.
- Compilación exitosa.
- RAM, CPU, PID, C: y D: y tiempo activo reportados.
- Ejecutable del prototipo: 164864 bytes.

La revisión publicada es reconstruida del código de conversación y no se ha compilado aún en Windows. Para reproducir: cargo build --release; cargo test; ejecutar binario. Comparar con Administrador de tareas y Get-PSDrive C,D. No publicar informes con rutas privadas. Comprobar ausencia de procesos residuales tras finalizar.
