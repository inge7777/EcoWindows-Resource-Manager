# Arquitectura

Motor Rust estable, API Win32 mediante FFI (kernel32). MemoryStatus y FileTime usan repr(C). Las llamadas unsafe se limitan a funciones nativas y punteros a buffers inicializados.

- main.rs: memoria, discos, tiempo activo y salida.
- monitor.rs: muestreo CPU y enumeración PID.
- GetSystemTimes incluye tiempo ocioso dentro del tiempo kernel. La medición es una muestra de 500 ms; en sistemas con más de 64 procesadores puede limitarse a un grupo.
- GetDiskFreeSpaceExW devuelve espacio disponible al usuario, capacidad accesible y espacio libre total; las cuotas pueden afectar las cifras.
- available_parallelism es una estimación de paralelismo disponible, no inventario físico.
- El conteo PID es instantáneo y no indica que los procesos sean innecesarios.

Próximas fases: GPU mediante DXGI/contadores, inventario por proceso, gestión de aplicaciones propias con Job Objects, cierre cooperativo antes de terminación, perfiles manuales, GUI e icono. No implementar recortes indiscriminados de working set ni desactivar seguridad.
