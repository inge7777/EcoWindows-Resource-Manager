# EcoClose preview / política de inicio bajo demanda

EcoClose es un lanzador nativo Rust opcional, sin servicios residentes, sin privilegios elevados y sin dependencias externas. Crea un Job Object exclusivo, inicia el ejecutable suspendido, lo incorpora al job y reanuda. Cuando sale el proceso raíz, concede cinco segundos de gracia y cierra el job, terminando sus miembros restantes. Si se cierra el propio lanzador inesperadamente, también pueden terminar los miembros. Guardar el trabajo antes de cerrar. No usar para instaladores, actualizadores, navegadores de instancia única, aplicaciones que delegan a procesos externos, servicios, juegos con anticheat o aplicaciones con guardado asincrónico sin validación individual. No afecta procesos preexistentes ni servicios iniciados por SCM. No detecta el cierre de una ventana si el proceso raíz sigue vivo en bandeja; configurar la aplicación para salir completamente. No garantiza cierre de componentes externos al job. No usar como administrador.

## Instalación y validación
Compilar: cargo build --release --bin ecoclose --offline.
Crear un acceso directo nuevo: powershell -NoProfile -File scripts/Install-EcoCloseShortcut.ps1 -Executable "C:\ruta\programa.exe" -Name "Programa".
Probar primero con una aplicación sin datos importantes y un ejecutable directo que no delegue. Verificar cero procesos exclusivos al salir y que otra instancia ajena permanezca intacta. Eliminar el acceso directo para revertir. No sustituir accesos originales hasta validar.
Estado: código inicial publicado, compilación y pruebas Windows pendientes.

## EcoStartup
Política funcional: aplicaciones de usuario y servidores propios solo bajo demanda; ningún ayudante exclusivo después del cierre. Mantener seguridad, controladores, servicios esenciales y actualizaciones de seguridad. Revisar mecanismos por aplicación (inicio de sesión, tareas, servicios, bandeja, restauración). No existe una política universal de Windows. No se instala un terminador global ni se modifican servicios desde EcoClose. EcoStartup automático aún no implementado.
