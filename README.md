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

No requiere permisos de administrador para el diagnóstico normal. No cierra procesos ni modifica servicios, archivos del sistema o memoria. EcoGPU y perfiles de rendimiento siguen pendientes. EcoClose dispone de un lanzador Rust experimental y una interfaz Windows Forms independiente.

## Evidencia
El prototipo local se compiló y ejecutó en Windows 10 x64 el 10 de diciembre de 2026: RAM total 15.89 GiB, disponible 10.25 GiB, CPU 6.30%, cuatro procesadores lógicos, 170 PID enumerados y ejecutable de 164864 bytes. Son mediciones puntuales, no garantías de rendimiento. Esta publicación reconstruye el código probado a partir de la conversación, con ajustes menores de presentación y manejo de errores; falta verificar esta revisión concreta en Windows.

English: lightweight native Windows resource diagnostics, no external Rust crates, no persistent services, no automatic optimization or process termination. Build with stable Rust MSVC using the commands above.

Logo personal conservado; no se concede licencia de reutilización de la imagen. Licencia del código pendiente de confirmación del titular.

## EcoClose Suite 0.4
Proyecto de ingeniería de Olmer Geovanny Andrade Cárdenas, con apoyo de Fundación Ecopiensa Evolution.

Instalación: descargar ZIP, extraer y ejecutar `Install-EcoClose.cmd`. Para actualizar una copia Git, cerrar la interfaz y ejecutar `git pull --ff-only`. Si se instaló mediante el instalador, ejecutarlo nuevamente para actualizar la copia por usuario.

La interfaz tiene panel de métricas reales, inventario de procesos, resultados de limpieza, navegación y acceso al Administrador de tareas. La limpieza sigue restringida a agentes residuales específicos de Brave; otros procesos se conservan. El lanzador exclusivo Rust es independiente. No hay servicio residente. La revisión 0.4 está pendiente de validación en Windows; no es una réplica pixel a pixel del concepto visual. Ver [instalación](docs/INSTALL-WINDOWS.md).
