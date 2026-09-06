# RobocopyGUI

Una interfaz gráfica (GUI) para **Robocopy** en Windows 11, hecha en PowerShell puro (sin dependencias externas).

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue) ![Windows](https://img.shields.io/badge/Windows-10%2F11-0078D6) ![Licencia](https://img.shields.io/badge/Licencia-MIT-green)

## ¿Qué es Robocopy y por qué esto?

**Robocopy** ("Robust File Copy") viene incluido en Windows desde hace más de 15 años. Es infinitamente más confiable que un copiar-y-pegar normal del Explorador de Windows: reintenta automáticamente si un archivo está bloqueado o si la red se corta, puede dejar una carpeta destino como espejo exacto del origen, genera reportes detallados, y soporta decenas de filtros (por tamaño, por antigüedad, por atributos, etc.).

El problema: **es solo un comando de consola**. No tiene ninguna interfaz gráfica oficial, sus más de 80 parámetros (`/MIR`, `/COPY:DAT`, `/MAXAGE:n`, etc.) son crípticos, y la documentación oficial de Microsoft es una pared de texto sin ejemplos visuales. La mayoría de la gente ni sabe que existe, y quienes lo usan suelen memorizar 2 o 3 combinaciones de memoria sin animarse a tocar el resto.

**RobocopyGUI** le pone una ventana encima a ese comando: mismos resultados, mismo motor de copiado de Windows, pero con casilleros, pestañas organizadas, tooltips explicando cada opción, y una barra de progreso real — sin memorizar nada.

## Para quién es esto

Para cualquiera que copie o respalde carpetas seguido en Windows y quiera más control que el Explorador de archivos, sin tener que aprender la sintaxis de Robocopy de memoria: técnicos de soporte, administradores de sistemas, o cualquier usuario que necesite respaldar carpetas de forma confiable.

## Características

- **Barra de progreso real**, calculada en base a la cantidad real de archivos a copiar (no es una animación decorativa)
- **Prácticamente todas las opciones de Robocopy**, organizadas en 5 pestañas: General, Copiado, Filtros, Reintentos y Log, Avanzado
- **Tooltip explicativo** al pasar el mouse sobre cada opción — no hay que adivinar qué hace cada flag
- **Botón de cancelar** una copia en curso
- **Vista previa del comando** exacto que se va a ejecutar, antes de correrlo
- **Confirmación de seguridad** antes de ejecutar operaciones destructivas (Espejo, Purgar, Mover)
- **Log en archivo de texto** de cada copia realizada
- Ventana **redimensionable y maximizable**, con soporte de pantallas de alta resolución (DPI)

## Requisitos

- Windows 10 o 11 (Robocopy y PowerShell ya vienen incluidos, no hay que instalar nada adicional)
- PowerShell 5.1 (el que trae Windows por defecto) o superior

## Cómo usarlo

### Opción 1: Ejecutar el script directamente (más simple)

1. Descarga [`RobocopyGUI.ps1`](./RobocopyGUI.ps1)
2. Clic derecho sobre el archivo → **"Ejecutar con PowerShell"**
3. Si Windows bloquea la ejecución por política de seguridad, abre PowerShell y ejecuta una sola vez:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   ```

### Opción 2: Compilarlo a un .exe de doble clic

Ver la sección [¿Cómo se hizo el .exe?](#cómo-se-hizo-el-exe) más abajo. Incluye el script [`build.ps1`](./build.ps1) que automatiza la compilación.

## Cómo se hizo el .exe

Este proyecto **no distribuye un ejecutable precompilado** en el repositorio, a propósito: un binario `.exe` de origen desconocido suele ser marcado por los antivirus como sospechoso, y no hay forma de que quien lo descarga verifique qué contiene realmente. En cambio, cualquiera puede generar su propio `.exe` localmente, en segundos, a partir del código fuente (que sí es 100% legible).

La conversión se hace con **[PS2EXE](https://github.com/MScholtes/PS2EXE)**, una herramienta gratuita y de código abierto que empaqueta un script de PowerShell dentro de un ejecutable de Windows:

```powershell
# Una sola vez: instalar la herramienta de conversión
Install-Module ps2exe -Scope CurrentUser -Force

# Compilar (genera RobocopyGUI.exe en la misma carpeta)
Invoke-ps2exe .\RobocopyGUI.ps1 .\RobocopyGUI.exe -noConsole -title "Robocopy GUI"
```

El parámetro `-noConsole` hace que el resultado sea una aplicación de ventana (sin la consola negra de PowerShell detrás). El script [`build.ps1`](./build.ps1) de este repositorio hace ambos pasos por ti.

> **Nota de desarrollo:** durante la conversión con PS2EXE se detectó (y corrigió) un bug real: varias funciones internas del script devolvían un valor que nadie capturaba, lo cual PowerShell normalmente ignora en consola, pero que PS2EXE en modo `-noConsole` convierte en una ventana emergente con botón "Aceptar" por cada valor — resultando en decenas de ventanas en cadena sin ninguna interfaz visible. Quedó documentado y corregido en el código.

## Estructura del repositorio

```
RobocopyGUI/
├── RobocopyGUI.ps1   Script principal (la aplicación en sí)
├── build.ps1         Automatiza la compilación a .exe con PS2EXE
├── LICENSE           Licencia MIT
└── README.md         Este archivo
```

## Desarrollo

Programado por **Pablo Fierro** ([Ojo Digital Media Lab](https://ojodigital.cl)) con la asistencia de **[Claude](https://claude.com)** (modelo de IA de Anthropic), mediante una serie de iteraciones conversacionales: diseño de la interfaz gráfica, corrección de errores, ajustes de accesibilidad (tamaño de letra, alta resolución, ventana redimensionable) y organización de las opciones de línea de comandos de Robocopy.

## Licencia

[MIT](./LICENSE) — usalo, modificalo y compartilo libremente.
