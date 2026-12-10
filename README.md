# EcoWindows Resource Manager

![Marca personal](logo%20personal.png)

Gestor de recursos nativo para Windows x64 desarrollado por Geovanny Andrade. Versión inicial 0.1.0, sin dependencias externas de Rust ni servicios permanentes.

## Módulos
- EcoRAM: memoria física y carga.
- EcoCPU: utilización global mediante dos muestras de GetSystemTimes.
- EcoProcess: conteo de identificadores de procesos.
- EcoDisk: capacidad y espacio libre de C: y D:.
- EcoSystem: tiempo activo.

## Compilar y ejecutar
Requisitos: Rust estable x86_64-pc-windows-msvc y herramientas de compilación C++ de Microsoft.

```powershell
cargo build --release
cargo test
.\target\release\ResourceManager.exe
```

No requiere permisos de administrador para el diagnóstico normal. No cierra procesos ni modifica servicios, archivos del sistema o memoria. EcoGPU, EcoClose, interfaz gráfica y perfiles de rendimiento siguen pendientes.

## Evidencia
El prototipo local se compiló y ejecutó en Windows 10 x64 el 10 de diciembre de 2026: RAM total 15.89 GiB, disponible 10.25 GiB, CPU 6.30%, cuatro procesadores lógicos, 170 PID enumerados y ejecutable de 164864 bytes. Son mediciones puntuales, no garantías de rendimiento. Esta publicación reconstruye el código probado a partir de la conversación, con ajustes menores de presentación y manejo de errores; falta verificar esta revisión concreta en Windows.

English: lightweight native Windows resource diagnostics, no external Rust crates, no persistent services, no automatic optimization or process termination. Build with stable Rust MSVC using the commands above.

Logo personal conservado; no se concede licencia de reutilización de la imagen. Licencia del código pendiente de confirmación del titular.
