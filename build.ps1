<#
    build.ps1
    Compila RobocopyGUI.ps1 a RobocopyGUI.exe usando PS2EXE.

    Uso: parado en esta misma carpeta, ejecutar en PowerShell:
        .\build.ps1

    Genera RobocopyGUI.exe en la misma carpeta, listo para doble clic.
#>

if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    Write-Host "Instalando la herramienta de conversion (ps2exe)..."
    Install-Module -Name ps2exe -Scope CurrentUser -Force
}

Import-Module ps2exe

$scriptPath = Join-Path $PSScriptRoot "RobocopyGUI.ps1"
$exePath = Join-Path $PSScriptRoot "RobocopyGUI.exe"

Write-Host "Compilando $scriptPath ..."
Invoke-ps2exe -inputFile $scriptPath -outputFile $exePath -noConsole -title "Robocopy GUI" -company "Ojo Digital Media Lab" -product "RobocopyGUI"

if (Test-Path $exePath) {
    Write-Host "Listo: $exePath"
} else {
    Write-Host "Algo fallo. Revisa los mensajes de arriba."
}
