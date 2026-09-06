<#
    RobocopyGUI.ps1
    Interfaz grafica (GUI) para Robocopy en Windows 11

    Que es esto:
    Robocopy viene incluido en Windows desde hace años (una herramienta de
    copiado de archivos robusta: reintentos automaticos, modo espejo,
    copia reanudable, etc.) pero solo existe como comando de consola, con
    decenas de parametros crípticos y sin ninguna guia visual. Este programa
    le pone una interfaz grafica encima, sin modificar ni reemplazar Robocopy.

    Caracteristicas:
    - Barra de progreso real (basada en cantidad de archivos a copiar)
    - Practicamente todas las opciones de linea de comandos de Robocopy,
      organizadas en pestañas, cada una con su tooltip explicativo
    - Boton para cancelar una copia en curso
    - Ventana redimensionable y maximizable
    - Genera un log de la copia en un archivo de texto

    Desarrollo:
    Autor / mantenedor: Pablo Fierro (Ojo Digital Media Lab, ojodigital.cl)
    Programado con la asistencia de Claude (modelo de IA de Anthropic),
    a traves de una serie de iteraciones conversacionales: diseño de la
    interfaz, correccion de bugs (incluyendo un problema de PS2EXE con
    salidas no capturadas), ajustes de accesibilidad (tamaño de letra,
    DPI, redimensionado) y organizacion de las opciones de Robocopy.
    Repositorio: https://github.com/pafifo/robocopy-gui-windows

    Licencia: MIT (ver archivo LICENSE)

    Como usar:
    1) Clic derecho sobre el archivo -> "Ejecutar con PowerShell"
       (si Windows bloquea la ejecucion, ver nota al final de este archivo)
    2) Elegir carpeta origen y carpeta destino
    3) Revisar las pestañas de opciones (los valores por defecto son seguros)
    4) Presionar "Ejecutar Robocopy"

    Como convertirlo en un .exe de doble clic (opcional):
    Este script se compila con la herramienta gratuita PS2EXE. Ver el
    archivo build.ps1 incluido en el repositorio, o ejecutar manualmente:
        Install-Module ps2exe -Scope CurrentUser -Force
        Invoke-ps2exe .\RobocopyGUI.ps1 .\RobocopyGUI.exe -noConsole -title "Robocopy GUI"
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ------------------------------------------------------------------
# Mejorar nitidez y tamaño en pantallas con escala de Windows (125%, 150%, etc.)
# Sin esto, Windows puede "estirar" la ventana en vez de dejar que se dibuje
# nitida y a tamaño de letra normal.
# ------------------------------------------------------------------
try {
    Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System.Runtime.InteropServices;
public class DpiHelper {
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
}
"@
    [void][DpiHelper]::SetProcessDPIAware()
} catch {}

# ------------------------------------------------------------------
# Variables globales de estado
# ------------------------------------------------------------------
$script:ctrl = @{}
$script:isRunning = $false
$script:cancelRequested = $false
$script:proc = $null

# ------------------------------------------------------------------
# Ventana principal
# ------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = "Robocopy GUI - Ojo Digital"
$form.Size = New-Object System.Drawing.Size(1000, 930)
$form.MinimumSize = New-Object System.Drawing.Size(1020, 700)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "Sizable"
$form.MaximizeBox = $true
$form.Font = New-Object System.Drawing.Font("Segoe UI", 12)

$script:tooltip = New-Object System.Windows.Forms.ToolTip
$script:tooltip.AutoPopDelay = 20000
$script:tooltip.InitialDelay = 350
$script:tooltip.ReshowDelay = 200

# ------------------------------------------------------------------
# Funciones auxiliares para construir la interfaz
# ------------------------------------------------------------------
function New-PathPicker {
    param([string]$LabelText, [int]$Y)

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $LabelText
    $label.AutoSize = $false
    $label.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
    $label.Location = New-Object System.Drawing.Point(15, $Y)
    $label.Size = New-Object System.Drawing.Size(150, 24)
    $form.Controls.Add($label)

    $textBox = New-Object System.Windows.Forms.TextBox
    $textBox.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $textBox.Location = New-Object System.Drawing.Point(170, ($Y - 3))
    $textBox.Size = New-Object System.Drawing.Size(630, 24)
    $form.Controls.Add($textBox)

    $button = New-Object System.Windows.Forms.Button
    $button.Text = "Examinar..."
    $button.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    $button.Location = New-Object System.Drawing.Point(810, ($Y - 4))
    $button.Size = New-Object System.Drawing.Size(120, 27)
    $button.Add_Click({
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        if ($dialog.ShowDialog() -eq "OK") { $textBox.Text = $dialog.SelectedPath }
    })
    $form.Controls.Add($button)

    return $textBox
}

function Add-Check {
    param($Parent, [ref]$Y, [string]$Name, [string]$Text, [string]$Tooltip = '', [bool]$Checked = $false, [int]$Width = 900)
    $c = New-Object System.Windows.Forms.CheckBox
    $c.AutoSize = $false
    $c.Text = $Text
    $c.Location = New-Object System.Drawing.Point(15, $Y.Value)
    $c.Size = New-Object System.Drawing.Size($Width, 28)
    $c.Checked = $Checked
    $Parent.Controls.Add($c)
    if ($Tooltip) { $script:tooltip.SetToolTip($c, $Tooltip) }
    $script:ctrl[$Name] = $c
    $Y.Value += 32
}

function Add-NumRow {
    param($Parent, [ref]$Y, [string]$Name, [string]$LabelText, [int]$Min, [int]$Max, [int]$Default, [string]$Tooltip = '')
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $false
    $l.Text = $LabelText
    $l.Location = New-Object System.Drawing.Point(15, $Y.Value)
    $l.Size = New-Object System.Drawing.Size(530, 48)
    $Parent.Controls.Add($l)
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.Location = New-Object System.Drawing.Point(555, ($Y.Value + 2))
    $n.Size = New-Object System.Drawing.Size(100, 28)
    $n.Minimum = $Min
    $n.Maximum = $Max
    $n.Value = $Default
    $Parent.Controls.Add($n)
    if ($Tooltip) { $script:tooltip.SetToolTip($n, $Tooltip); $script:tooltip.SetToolTip($l, $Tooltip) }
    $script:ctrl[$Name] = $n
    $Y.Value += 52
}

function Add-TextRow {
    param($Parent, [ref]$Y, [string]$Name, [string]$LabelText, [string]$Default = '', [string]$Tooltip = '', [int]$TextWidth = 220)
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $false
    $l.Text = $LabelText
    $l.Location = New-Object System.Drawing.Point(15, $Y.Value)
    $l.Size = New-Object System.Drawing.Size(530, 48)
    $Parent.Controls.Add($l)
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Object System.Drawing.Point(555, ($Y.Value + 2))
    $t.Size = New-Object System.Drawing.Size($TextWidth, 28)
    $t.Text = $Default
    $Parent.Controls.Add($t)
    if ($Tooltip) { $script:tooltip.SetToolTip($t, $Tooltip); $script:tooltip.SetToolTip($l, $Tooltip) }
    $script:ctrl[$Name] = $t
    $Y.Value += 52
}

function Add-AttrRow {
    param($Parent, [ref]$Y, [string]$Name, [string]$LabelText, [string[]]$Letters, [string[]]$DefaultChecked = @(), [hashtable]$LetterMeaning = @{})
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $false
    $l.Text = $LabelText
    $l.Location = New-Object System.Drawing.Point(15, $Y.Value)
    $l.Size = New-Object System.Drawing.Size(500, 36)
    $Parent.Controls.Add($l)
    if ($LetterMeaning.Count -gt 0) {
        $legend = ($Letters | ForEach-Object { "$_ = $($LetterMeaning[$_])" }) -join "`n"
        $script:tooltip.SetToolTip($l, $legend)
    }
    $x = 520
    $boxes = @{}
    foreach ($letter in $Letters) {
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.AutoSize = $false
        $cb.Text = $letter
        $cb.Location = New-Object System.Drawing.Point($x, ($Y.Value + 2))
        $cb.Size = New-Object System.Drawing.Size(44, 28)
        $cb.Checked = ($DefaultChecked -contains $letter)
        if ($LetterMeaning.ContainsKey($letter)) {
            $script:tooltip.SetToolTip($cb, "$letter = $($LetterMeaning[$letter])")
        }
        $Parent.Controls.Add($cb)
        $boxes[$letter] = $cb
        $x += 44
    }
    $script:ctrl[$Name] = $boxes
    $Y.Value += 44
}

# Significado de cada letra, usado como tooltip individual en las filas de atributos
$script:copyLetterMeaning = @{
    D = 'Datos: el contenido del archivo'
    A = 'Atributos: solo lectura, oculto, etc.'
    T = 'Fechas: creacion y modificacion'
    S = 'Seguridad: permisos NTFS'
    O = 'Dueño del archivo'
    U = 'Informacion de auditoria (SACL)'
}
$script:attrLetterMeaning = @{
    R = 'Solo lectura'
    A = 'Archivo (marca de pendiente de respaldo)'
    S = 'Sistema'
    H = 'Oculto'
    C = 'Comprimido'
    N = 'No indexado para busqueda'
    E = 'Cifrado (EFS)'
    T = 'Temporal'
    O = 'Sin conexion (Offline)'
}




# ------------------------------------------------------------------
# Origen y destino (siempre visibles, arriba)
# ------------------------------------------------------------------
$sourceBox = New-PathPicker -LabelText "Carpeta origen:" -Y 20
$destBox   = New-PathPicker -LabelText "Carpeta destino:" -Y 55
$script:tooltip.SetToolTip($sourceBox, "La carpeta desde donde se copian los archivos. No se modifica salvo que actives Mover o Purgar.")
$script:tooltip.SetToolTip($destBox, "La carpeta donde terminan los archivos copiados. Se crea automaticamente si no existe.")

# ------------------------------------------------------------------
# Pestañas de opciones
# ------------------------------------------------------------------
$tabControl = New-Object System.Windows.Forms.TabControl
$tabControl.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$tabControl.Location = New-Object System.Drawing.Point(15, 95)
$tabControl.Size = New-Object System.Drawing.Size(945, 380)
$form.Controls.Add($tabControl)

$tabGeneral = New-Object System.Windows.Forms.TabPage; $tabGeneral.Text = "General";           $tabGeneral.AutoScroll = $true
$tabCopy    = New-Object System.Windows.Forms.TabPage; $tabCopy.Text    = "Copiado";            $tabCopy.AutoScroll = $true
$tabFilter  = New-Object System.Windows.Forms.TabPage; $tabFilter.Text  = "Filtros";             $tabFilter.AutoScroll = $true
$tabLog     = New-Object System.Windows.Forms.TabPage; $tabLog.Text     = "Reintentos y Log";    $tabLog.AutoScroll = $true
$tabAdv     = New-Object System.Windows.Forms.TabPage; $tabAdv.Text     = "Avanzado";            $tabAdv.AutoScroll = $true
$tabControl.TabPages.AddRange(@($tabGeneral, $tabCopy, $tabFilter, $tabLog, $tabAdv))

# --- Pestaña General ---
$yGen = 15
Add-Check   $tabGeneral ([ref]$yGen) 'MIR'   'Espejo (/MIR): deja el destino identico al origen. BORRA en destino lo que no exista en origen.' 'La forma mas comun de sincronizar un respaldo: si borras algo en el origen, tambien se borra en el destino.'
Add-Check   $tabGeneral ([ref]$yGen) 'PURGE' 'Purgar (/PURGE): borra en destino lo que ya no existe en origen, sin necesidad de espejo completo.' 'A diferencia de Espejo, no copia archivos nuevos si no marcas tambien alguna opcion de subcarpetas.'
Add-Check   $tabGeneral ([ref]$yGen) 'MOV'   'Mover archivos (/MOV): borra cada archivo del origen despues de copiarlo.' 'Util para "mover" una carpeta grande sin terminar con dos copias mientras se hace la copia.'
Add-Check   $tabGeneral ([ref]$yGen) 'MOVE'  'Mover todo (/MOVE): borra archivos Y carpetas del origen despues de copiar.' 'Como Mover archivos, pero ademas elimina las carpetas vacias que van quedando en el origen.'
Add-Check   $tabGeneral ([ref]$yGen) 'E'     'Copiar subcarpetas, incluidas las vacias (/E)' 'Marcada por defecto: sin esta opcion, Robocopy solo copia los archivos del nivel superior de la carpeta.' $true
Add-Check   $tabGeneral ([ref]$yGen) 'S'     'Copiar subcarpetas, sin incluir las vacias (/S)' 'Si tienes carpetas vacias que no te interesa respaldar, esto ahorra tiempo y espacio.'
Add-NumRow  $tabGeneral ([ref]$yGen) 'LEV'   'Copiar solo N niveles de subcarpetas (/LEV:n, 0 = sin limite)' 0 100 0 'Por ejemplo, con 1 solo copia el primer nivel de subcarpetas sin entrar mas profundo.'
Add-Check   $tabGeneral ([ref]$yGen) 'Z'     'Modo reanudable, recomendado en redes inestables (/Z)' 'Si la copia se corta a mitad de un archivo grande, la retoma donde quedo en vez de empezar de nuevo.'
Add-Check   $tabGeneral ([ref]$yGen) 'B'     'Modo respaldo, copia archivos protegidos si tienes permisos de backup (/B)' 'Requiere permisos de administrador o de operador de copias de seguridad en Windows.'
Add-Check   $tabGeneral ([ref]$yGen) 'ZB'    'Reanudable, y si falla usa modo respaldo automaticamente (/ZB)' 'Recomendado para copias largas por red: intenta el modo normal, y si falla usa respaldo.'
Add-Check   $tabGeneral ([ref]$yGen) 'J'     'Copia sin bufer, mas rapido con archivos grandes (/J)' 'Pensado para archivos muy grandes (videos, imagenes de disco) en discos rapidos o SSD.'
Add-Check   $tabGeneral ([ref]$yGen) 'SL'    'Copiar el enlace simbolico en si, no el archivo al que apunta (/SL)' 'Sin esto, Robocopy copiaria el archivo real al que apunta el enlace, no el enlace en si.'
Add-Check   $tabGeneral ([ref]$yGen) 'MT_ON' 'Usar copia multihilo, mas rapido con muchos archivos chicos (/MT)' 'No ayuda con un solo archivo gigante: el beneficio se nota con muchos archivos pequeños.'
Add-NumRow  $tabGeneral ([ref]$yGen) 'MT_N'  'Cantidad de hilos simultaneos (solo se usa si /MT esta activado)' 1 128 8 'El valor por defecto de Windows es 8. Mas hilos no siempre es mas rapido: depende del disco y la red.'
Add-NumRow  $tabGeneral ([ref]$yGen) 'IPG'   'Espacio entre paquetes en milisegundos, para no saturar la red (/IPG:n, 0 = desactivado)' 0 10000 0 'Un valor como 10 o 20 puede evitar que la copia sature toda la conexion de una oficina.'

# --- Pestaña Copiado ---
$yCopy = 15
Add-AttrRow $tabCopy ([ref]$yCopy) 'COPY'   'Que copiar de archivos (/COPY):' @('D','A','T','S','O','U') @('D','A','T') $script:copyLetterMeaning
Add-AttrRow $tabCopy ([ref]$yCopy) 'DCOPY'  'Que copiar de carpetas (/DCOPY):' @('D','A','T') @('D','A') $script:copyLetterMeaning
Add-Check   $tabCopy ([ref]$yCopy) 'SEC'     'Copiar con seguridad NTFS (/SEC, equivale a /COPY:DATS)' 'Util cuando el destino debe respetar los mismos permisos de acceso que el origen.'
Add-Check   $tabCopy ([ref]$yCopy) 'COPYALL' 'Copiar toda la informacion posible (/COPYALL, equivale a /COPY:DATSOU)' 'La opcion mas completa, pero requiere permisos de administrador para copiar dueño y auditoria.'
Add-Check   $tabCopy ([ref]$yCopy) 'NOCOPY'  'No copiar ninguna info de archivo, solo nombres (/NOCOPY, se usa junto a /PURGE)' 'Pensado para usarlo junto con Purgar, cuando solo quieres borrar sin copiar nada nuevo.'
Add-Check   $tabCopy ([ref]$yCopy) 'SECFIX'  'Corregir seguridad en TODOS los archivos, incluso los ya copiados antes (/SECFIX)' 'Sin esto, un archivo que Robocopy ve como "ya copiado" no se vuelve a tocar aunque cambien sus permisos.'
Add-Check   $tabCopy ([ref]$yCopy) 'TIMFIX'  'Corregir fechas en TODOS los archivos, incluso los ya copiados antes (/TIMFIX)' 'Igual que Corregir seguridad, pero para las fechas de creacion y modificacion.'
Add-Check   $tabCopy ([ref]$yCopy) 'CREATE'  'Solo crear la estructura de carpetas y archivos vacios, sin contenido (/CREATE)' 'Util para preparar el esqueleto de un respaldo antes de copiar el contenido real.'
Add-Check   $tabCopy ([ref]$yCopy) 'FAT'     'Usar nombres cortos estilo FAT 8.3 (/FAT)' 'Casi nunca se necesita hoy en dia, salvo compatibilidad con sistemas muy antiguos.'
Add-Check   $tabCopy ([ref]$yCopy) 'P256'    'Desactivar soporte de rutas largas, mas de 256 caracteres (/256)' 'Dejalo desmarcado salvo que tengas errores especificos por rutas demasiado largas.'
Add-AttrRow $tabCopy ([ref]$yCopy) 'APLUS'  'Agregar estos atributos a los archivos copiados (/A+):' @('R','A','S','H','C','N','E','T') @() $script:attrLetterMeaning
Add-AttrRow $tabCopy ([ref]$yCopy) 'AMINUS' 'Quitar estos atributos a los archivos copiados (/A-):' @('R','A','S','H','C','N','E','T') @() $script:attrLetterMeaning

# --- Pestaña Filtros ---
$yFil = 15
Add-TextRow $tabFilter ([ref]$yFil) 'XF' 'Excluir archivos (/XF) - nombres o comodines separados por espacio, ej: *.tmp *.log' '' 'Ejemplo: escribe *.tmp *.log Thumbs.db para saltarte archivos temporales y miniaturas.' 400
Add-TextRow $tabFilter ([ref]$yFil) 'XD' 'Excluir carpetas (/XD) - nombres o rutas separadas por espacio' '' 'Ejemplo: escribe node_modules .git para saltarte carpetas tecnicas que no necesitas respaldar.' 400
Add-Check   $tabFilter ([ref]$yFil) 'ARCHIVEONLY'  'Copiar solo archivos con el atributo Archivo activado (/A)' 'Windows marca este atributo automaticamente en archivos nuevos o recien modificados.'
Add-Check   $tabFilter ([ref]$yFil) 'ARCHIVERESET' 'Igual al anterior, pero quita el atributo Archivo del origen despues (/M)' 'Ideal para respaldos incrementales: cada corrida solo copia lo que cambio desde la ultima vez.'
Add-AttrRow $tabFilter ([ref]$yFil) 'IA' 'Incluir solo archivos con estos atributos (/IA):' @('R','A','S','H','C','N','E','T','O') @() $script:attrLetterMeaning
Add-AttrRow $tabFilter ([ref]$yFil) 'XA' 'Excluir archivos con estos atributos (/XA):' @('R','A','S','H','C','N','E','T','O') @() $script:attrLetterMeaning
Add-Check   $tabFilter ([ref]$yFil) 'XC' 'Excluir archivos Cambiados, mismo tamaño distinta fecha (/XC)' 'Un archivo "cambiado" tiene el mismo tamaño y fecha pero contenido distinto (caso poco comun).'
Add-Check   $tabFilter ([ref]$yFil) 'XN' 'Excluir archivos mas Nuevos en el destino (/XN)' 'Util para no sobrescribir una version mas reciente que ya existe en el destino.'
Add-Check   $tabFilter ([ref]$yFil) 'XO' 'Excluir archivos mas antiguos en destino, no actualizarlos (/XO)' 'Lo opuesto a excluir los mas nuevos: aqui te saltas los que son mas viejos en el destino.'
Add-Check   $tabFilter ([ref]$yFil) 'XX' 'Excluir archivos y carpetas extra que sobran en destino (/XX)' 'Con esto activado, Robocopy nunca borra nada en el destino, ni con Espejo ni con Purgar.'
Add-Check   $tabFilter ([ref]$yFil) 'XL' 'Excluir archivos y carpetas solitarias, que solo existen en un lado (/XL)' 'Un archivo "solitario" existe solo en el origen o solo en el destino, nunca en ambos.'
Add-Check   $tabFilter ([ref]$yFil) 'IS' 'Incluir archivos identicos en el reporte (/IS)' 'Por defecto Robocopy no reporta los archivos que ya son identicos; esto los muestra igual.'
Add-Check   $tabFilter ([ref]$yFil) 'IT' 'Incluir archivos con mismo contenido pero atributos distintos (/IT)' 'Detecta cambios de atributos (como solo lectura) aunque el contenido no haya cambiado.'
Add-TextRow $tabFilter ([ref]$yFil) 'MAXSIZE' 'Tamaño maximo en bytes (/MAX:n) - excluye archivos mas grandes' '' 'Ejemplo: 104857600 equivale a 100 MB. Util para saltarte archivos muy pesados.'
Add-TextRow $tabFilter ([ref]$yFil) 'MINSIZE' 'Tamaño minimo en bytes (/MIN:n) - excluye archivos mas chicos' '' 'Util para saltarte archivos vacios o casi vacios que no vale la pena copiar.'
Add-TextRow $tabFilter ([ref]$yFil) 'MAXAGE'  'Antiguedad maxima, en dias o fecha AAAAMMDD (/MAXAGE:n)' '' 'Ejemplo: escribe 30 para copiar solo archivos modificados en los ultimos 30 dias.'
Add-TextRow $tabFilter ([ref]$yFil) 'MINAGE'  'Antiguedad minima, en dias o fecha AAAAMMDD (/MINAGE:n)' '' 'Lo opuesto a antiguedad maxima: copia solo archivos con mas de N dias de antiguedad.'
Add-TextRow $tabFilter ([ref]$yFil) 'MAXLAD'  'Ultimo acceso maximo, en dias o fecha (/MAXLAD:n)' '' 'Se basa en la fecha en que el archivo fue leido por ultima vez, no cuando se modifico.'
Add-TextRow $tabFilter ([ref]$yFil) 'MINLAD'  'Ultimo acceso minimo, en dias o fecha (/MINLAD:n)' '' 'Util para encontrar archivos que nadie ha tocado en mucho tiempo.'
Add-Check   $tabFilter ([ref]$yFil) 'XJ'  'Excluir puntos de union / junctions (/XJ)' 'Los junctions son enlaces especiales de carpetas; sin marcar esto, Robocopy los sigue por defecto.'
Add-Check   $tabFilter ([ref]$yFil) 'FFT' 'Asumir fechas estilo FAT, con 2 segundos de margen (/FFT)' 'Necesario al copiar entre un disco NTFS y uno formateado en FAT32 o exFAT.'
Add-Check   $tabFilter ([ref]$yFil) 'DST' 'Compensar diferencia de 1 hora por horario de verano (/DST)' 'Util si copias entre equipos que manejan el horario de verano de forma distinta.'

# --- Pestaña Reintentos y Log ---
$yLog = 15
Add-NumRow  $tabLog ([ref]$yLog) 'RETRY' 'Reintentos por archivo con error (/R:n)' 0 1000000 3 'Sin este programa, el valor por defecto de Robocopy es 1 millon de reintentos, lo que puede colgar la copia por horas. 3 es razonable.'
Add-NumRow  $tabLog ([ref]$yLog) 'WAIT'  'Espera entre reintentos, en segundos (/W:n)' 0 3600 5 'Si copias por red y hay cortes frecuentes, un valor mas alto (10-30 segundos) suele dar mejor resultado.'
Add-Check   $tabLog ([ref]$yLog) 'REG'      'Guardar estos reintentos como valores por defecto en el Registro de Windows (/REG)' 'Asi no tienes que configurar Reintentos y Espera cada vez que abras el programa.'
Add-Check   $tabLog ([ref]$yLog) 'TBD'      'Esperar a que los nombres de recurso compartido esten listos (/TBD)' 'Uso poco comun, pensado para scripts que arrancan justo cuando la red todavia se esta conectando.'
Add-Check   $tabLog ([ref]$yLog) 'LISTONLY' 'Solo simular, no copiar ni borrar nada (/L)' 'Combinalo con Vista previa para revisar exactamente que archivos se moverian antes de hacerlo de verdad.'
Add-Check   $tabLog ([ref]$yLog) 'PF'       'Aplicar el horario permitido por archivo, no por pasada completa (/PF)' 'Sin esto, el horario se revisa una sola vez al iniciar toda la copia, no por cada archivo.'
Add-TextRow $tabLog ([ref]$yLog) 'RUNHOURS' 'Horario permitido para copiar, formato hhmm-hhmm (/RH)' '' 'Ejemplo: 2200-0600 para copiar solo de noche y no afectar el uso de la red durante el dia.'
Add-Check   $tabLog ([ref]$yLog) 'XEXTRA'  'Mostrar todos los archivos extra en el reporte (/X)' 'Por defecto los archivos extra solo se reportan en ciertas combinaciones; esto los muestra siempre.'
Add-Check   $tabLog ([ref]$yLog) 'VERBOSE' 'Salida detallada, muestra tambien archivos omitidos (/V)' 'Genera un log mas largo, util para diagnosticar por que algo no se copio.'
Add-Check   $tabLog ([ref]$yLog) 'TS'      'Incluir fecha/hora de origen en el reporte (/TS)' 'Util para auditorias, cuando necesitas saber exactamente cuando se creo o modifico cada archivo.'
Add-Check   $tabLog ([ref]$yLog) 'FP'      'Incluir ruta completa de archivos en el reporte (/FP)' 'Sin esto, el reporte solo muestra el nombre del archivo, no la carpeta donde esta.'
Add-Check   $tabLog ([ref]$yLog) 'BYTES'   'Mostrar tamaños siempre en bytes (/BYTES)' 'Por defecto Robocopy redondea a KB, MB o GB; esto muestra el numero exacto.'
Add-Check   $tabLog ([ref]$yLog) 'NS'      'No mostrar tamaños en el reporte (/NS)' 'Reduce el tamaño del archivo de log si vas a copiar miles de archivos.'
Add-Check   $tabLog ([ref]$yLog) 'NC'      'No mostrar clase de archivo en el reporte (/NC)' 'La "clase" es la palabra como Nuevo o Mas reciente que aparece junto a cada archivo.'
Add-Check   $tabLog ([ref]$yLog) 'NFL'     'No listar nombres de archivo en el reporte (/NFL)' 'Log mucho mas corto, pero pierdes el detalle de que archivo especifico se copio.'
Add-Check   $tabLog ([ref]$yLog) 'NDL'     'No listar nombres de carpetas en el reporte (/NDL)' 'Util si tienes muchisimas carpetas y el log se hace dificil de leer.'
Add-Check   $tabLog ([ref]$yLog) 'ETA'     'Mostrar tiempo estimado de llegada por archivo (/ETA)' 'Estimacion aproximada; puede no ser exacta si la velocidad de copia varia mucho.'
Add-Check   $tabLog ([ref]$yLog) 'UNILOG'    'Guardar el log en formato Unicode (/UNILOG en vez de /LOG)' 'Necesario si tus archivos tienen nombres con caracteres especiales o de otros idiomas.'
Add-Check   $tabLog ([ref]$yLog) 'LOGAPPEND' 'Agregar al log existente en vez de sobreescribirlo (/LOG+)' 'Util si corres la misma copia varias veces y quieres mantener el historial completo.'
Add-Check   $tabLog ([ref]$yLog) 'NJH' 'No mostrar encabezado del trabajo en el reporte (/NJH)' 'El log queda mas corto, pero pierdes el detalle de con que opciones se corrio la copia.'
Add-Check   $tabLog ([ref]$yLog) 'NJS' 'No mostrar resumen final del trabajo (/NJS)' 'Sin el resumen final, este programa no puede calcular el resultado ni el codigo de salida.'

# --- Pestaña Avanzado ---
$yAdv = 15
Add-TextRow $tabAdv ([ref]$yAdv) 'SAVEJOB' 'Guardar estos parametros como archivo de trabajo (/SAVE:archivo.RCJ)' '' 'Genera un archivo .RCJ que despues puedes cargar con "Cargar archivo de trabajo" para repetir la misma configuracion.' 400
Add-TextRow $tabAdv ([ref]$yAdv) 'LOADJOB' 'Cargar parametros desde un archivo de trabajo (/JOB:archivo.RCJ)' '' 'Si usas esto, deja origen y destino vacios arriba, y marca NOSD y NODD mas abajo.' 400
Add-Check   $tabAdv ([ref]$yAdv) 'NOSD' 'Sin carpeta de origen en la linea de comandos, se toma del job (/NOSD)' 'Uso avanzado, para cuando la carpeta de origen ya viene definida dentro del archivo .RCJ.'
Add-Check   $tabAdv ([ref]$yAdv) 'NODD' 'Sin carpeta de destino en la linea de comandos, se toma del job (/NODD)' 'Lo mismo que Sin carpeta de origen, pero para el destino.'
Add-Check   $tabAdv ([ref]$yAdv) 'QUIT' 'Solo mostrar los parametros y salir, no copiar nada (/QUIT)' 'Util para revisar que el comando generado es el que esperabas, sin arriesgarte a que copie algo.'
Add-TextRow $tabAdv ([ref]$yAdv) 'CUSTOM' 'Flags adicionales personalizados (cualquier otro que no este en las pestañas)' '' 'Para usuarios avanzados: cualquier opcion de Robocopy que no este disponible como casillero en este programa.' 400

$lblInfoAdv = New-Object System.Windows.Forms.Label
$lblInfoAdv.Text = "Nota: para que la barra de progreso funcione, este programa siempre agrega /NP y /TEE al comando (no cambian el resultado de la copia)."
$lblInfoAdv.Location = New-Object System.Drawing.Point(15, $yAdv)
$lblInfoAdv.Size = New-Object System.Drawing.Size(850, 40)
$lblInfoAdv.ForeColor = [System.Drawing.Color]::DimGray
$tabAdv.Controls.Add($lblInfoAdv)

# ------------------------------------------------------------------
# Log de salida (archivo .txt) - fuera de las pestañas
# ------------------------------------------------------------------
$chkLog = New-Object System.Windows.Forms.CheckBox
$chkLog.AutoSize = $false
$chkLog.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
$chkLog.Text = "Guardar log en:"
$chkLog.Location = New-Object System.Drawing.Point(15, 488)
$chkLog.Size = New-Object System.Drawing.Size(135, 24)
$chkLog.Checked = $true
$form.Controls.Add($chkLog)
$script:tooltip.SetToolTip($chkLog, "Genera un archivo de texto con el detalle de la copia: que se copio, que fallo, y el resumen final.")

$txtLogPath = New-Object System.Windows.Forms.TextBox
$txtLogPath.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$txtLogPath.Location = New-Object System.Drawing.Point(155, 486)
$txtLogPath.Size = New-Object System.Drawing.Size(690, 24)
$txtLogPath.Text = Join-Path $env:USERPROFILE "Desktop\robocopy_log.txt"
$form.Controls.Add($txtLogPath)

$btnLog = New-Object System.Windows.Forms.Button
$btnLog.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnLog.Text = "Examinar..."
$btnLog.Location = New-Object System.Drawing.Point(855, 484)
$btnLog.Size = New-Object System.Drawing.Size(105, 27)
$btnLog.Add_Click({
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Filter = "Archivo de texto (*.txt)|*.txt"
    $dialog.FileName = "robocopy_log.txt"
    if ($dialog.ShowDialog() -eq "OK") { $txtLogPath.Text = $dialog.FileName }
})
$form.Controls.Add($btnLog)

# ------------------------------------------------------------------
# Vista previa del comando
# ------------------------------------------------------------------
$lblPreview = New-Object System.Windows.Forms.Label
$lblPreview.AutoSize = $false
$lblPreview.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
$lblPreview.Text = "Comando que se va a ejecutar:"
$lblPreview.Location = New-Object System.Drawing.Point(15, 522)
$lblPreview.Size = New-Object System.Drawing.Size(400, 22)
$form.Controls.Add($lblPreview)

$txtPreview = New-Object System.Windows.Forms.TextBox
$txtPreview.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$txtPreview.Location = New-Object System.Drawing.Point(15, 546)
$txtPreview.Size = New-Object System.Drawing.Size(945, 24)
$txtPreview.ReadOnly = $true
$txtPreview.BackColor = [System.Drawing.Color]::WhiteSmoke
$form.Controls.Add($txtPreview)

# ------------------------------------------------------------------
# Barra de progreso y estado
# ------------------------------------------------------------------
$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$progressBar.Location = New-Object System.Drawing.Point(15, 578)
$progressBar.Size = New-Object System.Drawing.Size(945, 26)
$progressBar.Minimum = 0
$progressBar.Maximum = 100
$progressBar.Style = "Continuous"
$form.Controls.Add($progressBar)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.AutoSize = $false
$lblStatus.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$lblStatus.Text = "Listo."
$lblStatus.Location = New-Object System.Drawing.Point(15, 610)
$lblStatus.Size = New-Object System.Drawing.Size(945, 24)
$form.Controls.Add($lblStatus)

# ------------------------------------------------------------------
# Consola de salida
# ------------------------------------------------------------------
$txtOutput = New-Object System.Windows.Forms.TextBox
$txtOutput.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right -bor [System.Windows.Forms.AnchorStyles]::Bottom
$txtOutput.Location = New-Object System.Drawing.Point(15, 640)
$txtOutput.Size = New-Object System.Drawing.Size(945, 155)
$txtOutput.Multiline = $true
$txtOutput.ScrollBars = "Vertical"
$txtOutput.ReadOnly = $true
$txtOutput.Font = New-Object System.Drawing.Font("Consolas", 10)
$txtOutput.BackColor = [System.Drawing.Color]::Black
$txtOutput.ForeColor = [System.Drawing.Color]::LightGreen
$form.Controls.Add($txtOutput)

# ------------------------------------------------------------------
# Botones
# ------------------------------------------------------------------
$btnPreview = New-Object System.Windows.Forms.Button
$btnPreview.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
$btnPreview.Text = "Vista previa"
$btnPreview.Location = New-Object System.Drawing.Point(15, 808)
$btnPreview.Size = New-Object System.Drawing.Size(160, 38)
$form.Controls.Add($btnPreview)

$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
$btnRun.Text = "Ejecutar Robocopy"
$btnRun.Location = New-Object System.Drawing.Point(185, 808)
$btnRun.Size = New-Object System.Drawing.Size(230, 38)
$btnRun.BackColor = [System.Drawing.Color]::LightGreen
$form.Controls.Add($btnRun)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
$btnClose.Text = "Cerrar"
$btnClose.Location = New-Object System.Drawing.Point(825, 808)
$btnClose.Size = New-Object System.Drawing.Size(135, 38)
$btnClose.Add_Click({ $form.Close() })
$form.Controls.Add($btnClose)

$form.Add_FormClosing({
    if ($script:isRunning -and $script:proc -and -not $script:proc.HasExited) {
        try { $script:proc.Kill() } catch {}
    }
})

# ------------------------------------------------------------------
# Construye la lista de argumentos de robocopy segun la interfaz
# ------------------------------------------------------------------
function Build-RobocopyArgs {
    $a = New-Object System.Collections.Generic.List[string]
    $ctrl = $script:ctrl

    $a.Add('"' + $sourceBox.Text + '"')
    $a.Add('"' + $destBox.Text + '"')

    # General
    if ($ctrl['MIR'].Checked) { $a.Add('/MIR') } elseif ($ctrl['PURGE'].Checked) { $a.Add('/PURGE') }
    if ($ctrl['MOVE'].Checked) { $a.Add('/MOVE') } elseif ($ctrl['MOV'].Checked) { $a.Add('/MOV') }
    if ($ctrl['E'].Checked) { $a.Add('/E') } elseif ($ctrl['S'].Checked) { $a.Add('/S') }
    if ($ctrl['LEV'].Value -gt 0) { $a.Add("/LEV:$($ctrl['LEV'].Value)") }
    if ($ctrl['Z'].Checked) { $a.Add('/Z') }
    if ($ctrl['ZB'].Checked) { $a.Add('/ZB') } elseif ($ctrl['B'].Checked) { $a.Add('/B') }
    if ($ctrl['J'].Checked) { $a.Add('/J') }
    if ($ctrl['SL'].Checked) { $a.Add('/SL') }
    if ($ctrl['MT_ON'].Checked) { $a.Add("/MT:$($ctrl['MT_N'].Value)") }
    if ($ctrl['IPG'].Value -gt 0) { $a.Add("/IPG:$($ctrl['IPG'].Value)") }

    # Copiado
    $copyLetters = ($ctrl['COPY'].Keys | Where-Object { $ctrl['COPY'][$_].Checked }) -join ''
    if ($copyLetters) { $a.Add("/COPY:$copyLetters") }
    $dcopyLetters = ($ctrl['DCOPY'].Keys | Where-Object { $ctrl['DCOPY'][$_].Checked }) -join ''
    if ($dcopyLetters) { $a.Add("/DCOPY:$dcopyLetters") }
    if ($ctrl['SEC'].Checked) { $a.Add('/SEC') }
    if ($ctrl['COPYALL'].Checked) { $a.Add('/COPYALL') }
    if ($ctrl['NOCOPY'].Checked) { $a.Add('/NOCOPY') }
    if ($ctrl['SECFIX'].Checked) { $a.Add('/SECFIX') }
    if ($ctrl['TIMFIX'].Checked) { $a.Add('/TIMFIX') }
    if ($ctrl['CREATE'].Checked) { $a.Add('/CREATE') }
    if ($ctrl['FAT'].Checked) { $a.Add('/FAT') }
    if ($ctrl['P256'].Checked) { $a.Add('/256') }
    $aplus = ($ctrl['APLUS'].Keys | Where-Object { $ctrl['APLUS'][$_].Checked }) -join ''
    if ($aplus) { $a.Add("/A+:$aplus") }
    $aminus = ($ctrl['AMINUS'].Keys | Where-Object { $ctrl['AMINUS'][$_].Checked }) -join ''
    if ($aminus) { $a.Add("/A-:$aminus") }

    # Filtros
    if ($ctrl['ARCHIVERESET'].Checked) { $a.Add('/M') } elseif ($ctrl['ARCHIVEONLY'].Checked) { $a.Add('/A') }
    $iaLetters = ($ctrl['IA'].Keys | Where-Object { $ctrl['IA'][$_].Checked }) -join ''
    if ($iaLetters) { $a.Add("/IA:$iaLetters") }
    $xaLetters = ($ctrl['XA'].Keys | Where-Object { $ctrl['XA'][$_].Checked }) -join ''
    if ($xaLetters) { $a.Add("/XA:$xaLetters") }
    if ($ctrl['XF'].Text.Trim()) { $a.Add('/XF'); ($ctrl['XF'].Text -split '\s+') | Where-Object { $_ } | ForEach-Object { $a.Add($_) } }
    if ($ctrl['XD'].Text.Trim()) { $a.Add('/XD'); ($ctrl['XD'].Text -split '\s+') | Where-Object { $_ } | ForEach-Object { $a.Add($_) } }
    if ($ctrl['XC'].Checked) { $a.Add('/XC') }
    if ($ctrl['XN'].Checked) { $a.Add('/XN') }
    if ($ctrl['XO'].Checked) { $a.Add('/XO') }
    if ($ctrl['XX'].Checked) { $a.Add('/XX') }
    if ($ctrl['XL'].Checked) { $a.Add('/XL') }
    if ($ctrl['IS'].Checked) { $a.Add('/IS') }
    if ($ctrl['IT'].Checked) { $a.Add('/IT') }
    if ($ctrl['MAXSIZE'].Text.Trim()) { $a.Add("/MAX:$($ctrl['MAXSIZE'].Text.Trim())") }
    if ($ctrl['MINSIZE'].Text.Trim()) { $a.Add("/MIN:$($ctrl['MINSIZE'].Text.Trim())") }
    if ($ctrl['MAXAGE'].Text.Trim()) { $a.Add("/MAXAGE:$($ctrl['MAXAGE'].Text.Trim())") }
    if ($ctrl['MINAGE'].Text.Trim()) { $a.Add("/MINAGE:$($ctrl['MINAGE'].Text.Trim())") }
    if ($ctrl['MAXLAD'].Text.Trim()) { $a.Add("/MAXLAD:$($ctrl['MAXLAD'].Text.Trim())") }
    if ($ctrl['MINLAD'].Text.Trim()) { $a.Add("/MINLAD:$($ctrl['MINLAD'].Text.Trim())") }
    if ($ctrl['XJ'].Checked) { $a.Add('/XJ') }
    if ($ctrl['FFT'].Checked) { $a.Add('/FFT') }
    if ($ctrl['DST'].Checked) { $a.Add('/DST') }

    # Reintentos
    $a.Add("/R:$($ctrl['RETRY'].Value)")
    $a.Add("/W:$($ctrl['WAIT'].Value)")
    if ($ctrl['REG'].Checked) { $a.Add('/REG') }
    if ($ctrl['TBD'].Checked) { $a.Add('/TBD') }
    if ($ctrl['LISTONLY'].Checked) { $a.Add('/L') }
    if ($ctrl['PF'].Checked) { $a.Add('/PF') }
    if ($ctrl['RUNHOURS'].Text.Trim()) { $a.Add("/RH:$($ctrl['RUNHOURS'].Text.Trim())") }

    # Log / reporte
    if ($ctrl['XEXTRA'].Checked) { $a.Add('/X') }
    if ($ctrl['VERBOSE'].Checked) { $a.Add('/V') }
    if ($ctrl['TS'].Checked) { $a.Add('/TS') }
    if ($ctrl['FP'].Checked) { $a.Add('/FP') }
    if ($ctrl['BYTES'].Checked) { $a.Add('/BYTES') }
    if ($ctrl['NS'].Checked) { $a.Add('/NS') }
    if ($ctrl['NC'].Checked) { $a.Add('/NC') }
    if ($ctrl['NFL'].Checked) { $a.Add('/NFL') }
    if ($ctrl['NDL'].Checked) { $a.Add('/NDL') }
    if ($ctrl['ETA'].Checked) { $a.Add('/ETA') }
    if ($chkLog.Checked -and $txtLogPath.Text.Trim()) {
        if ($ctrl['UNILOG'].Checked) {
            if ($ctrl['LOGAPPEND'].Checked) { $a.Add('/UNILOG+:"' + $txtLogPath.Text + '"') } else { $a.Add('/UNILOG:"' + $txtLogPath.Text + '"') }
        } else {
            if ($ctrl['LOGAPPEND'].Checked) { $a.Add('/LOG+:"' + $txtLogPath.Text + '"') } else { $a.Add('/LOG:"' + $txtLogPath.Text + '"') }
        }
    }
    if ($ctrl['NJH'].Checked) { $a.Add('/NJH') }
    if ($ctrl['NJS'].Checked) { $a.Add('/NJS') }

    # Avanzado
    if ($ctrl['SAVEJOB'].Text.Trim()) { $a.Add('/SAVE:"' + $ctrl['SAVEJOB'].Text.Trim() + '"') }
    if ($ctrl['LOADJOB'].Text.Trim()) { $a.Add('/JOB:"' + $ctrl['LOADJOB'].Text.Trim() + '"') }
    if ($ctrl['NOSD'].Checked) { $a.Add('/NOSD') }
    if ($ctrl['NODD'].Checked) { $a.Add('/NODD') }
    if ($ctrl['QUIT'].Checked) { $a.Add('/QUIT') }
    if ($ctrl['CUSTOM'].Text.Trim()) { ($ctrl['CUSTOM'].Text.Trim() -split '\s+') | ForEach-Object { $a.Add($_) } }

    # Estas dos siempre se agregan para que la barra de progreso funcione
    $a.Add('/NP')
    $a.Add('/TEE')

    return $a
}

function Get-DryRunCoreArgs {
    param($FullArgs)
    return $FullArgs | Where-Object { $_ -notmatch '^/(LOG\+?|UNILOG\+?):' }
}

function Get-TotalFilesToCopy {
    param($FullArgs)
    try {
        $dryArgs = (Get-DryRunCoreArgs $FullArgs) + @('/L')
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "robocopy.exe"
        $psi.Arguments = ($dryArgs -join " ")
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        [void]$p.Start()
        $out = $p.StandardOutput.ReadToEnd()
        $p.WaitForExit()
        $m = [regex]::Match($out, 'Files\s*:\s*(\d+)\s+(\d+)')
        if ($m.Success) { return [int]$m.Groups[2].Value }
        return 0
    } catch {
        return 0
    }
}

function Get-RobocopyExitMessage {
    param([int]$Code)
    switch ($Code) {
        0 { "No se copio ningun archivo, no habia diferencias (todo ya estaba igual)." }
        1 { "Copia exitosa. Se copiaron todos los archivos correctamente." }
        2 { "Copia exitosa. Se encontraron archivos o carpetas extra en el destino." }
        3 { "Copia exitosa, con archivos extra en el destino." }
        4 { "Se detectaron archivos con discrepancias (mismatches). Revisa el log." }
        5 { "Copia completada, con discrepancias detectadas." }
        6 { "Copia completada, con discrepancias y archivos extra." }
        7 { "Copia completada, con discrepancias y archivos extra combinados." }
        default {
            if ($Code -ge 8) { "Ocurrieron ERRORES durante la copia (codigo $Code). Revisa el log para mas detalle." }
            else { "Resultado desconocido (codigo $Code)." }
        }
    }
}

# ------------------------------------------------------------------
# Boton: Vista previa
# ------------------------------------------------------------------
$btnPreview.Add_Click({
    $args2 = Build-RobocopyArgs
    $txtPreview.Text = "robocopy " + ($args2 -join " ")
})

# ------------------------------------------------------------------
# Boton: Ejecutar / Cancelar
# ------------------------------------------------------------------
$btnRun.Add_Click({

    if ($script:isRunning) {
        $script:cancelRequested = $true
        $lblStatus.Text = "Cancelando..."
        return
    }

    if ($sourceBox.Text.Trim() -eq "" -or $destBox.Text.Trim() -eq "") {
        [System.Windows.Forms.MessageBox]::Show("Debes elegir carpeta origen y carpeta destino.", "Falta informacion", "OK", "Warning")
        return
    }
    if (-not (Test-Path $sourceBox.Text)) {
        [System.Windows.Forms.MessageBox]::Show("La carpeta origen no existe.", "Error", "OK", "Error")
        return
    }

    $destructive = $script:ctrl['MIR'].Checked -or $script:ctrl['PURGE'].Checked -or $script:ctrl['MOVE'].Checked -or $script:ctrl['MOV'].Checked
    if ($destructive) {
        $confirm = [System.Windows.Forms.MessageBox]::Show(
            "Marcaste una opcion que BORRA o MUEVE archivos (Espejo, Purgar o Mover).`n`nOrigen: $($sourceBox.Text)`nDestino: $($destBox.Text)`n`nDeseas continuar?",
            "Confirmar operacion",
            "YesNo",
            "Warning"
        )
        if ($confirm -ne "Yes") { return }
    }

    $fullArgs = Build-RobocopyArgs
    $txtPreview.Text = "robocopy " + ($fullArgs -join " ")
    $txtOutput.Clear()
    $script:cancelRequested = $false
    $script:isRunning = $true
    $btnRun.Text = "Cancelar copia"
    $btnRun.BackColor = [System.Drawing.Color]::LightSalmon
    $btnPreview.Enabled = $false
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor

    $lblStatus.Text = "Calculando cuantos archivos hay que copiar..."
    [System.Windows.Forms.Application]::DoEvents()

    $total = Get-TotalFilesToCopy $fullArgs
    if ($total -gt 0) {
        $progressBar.Style = "Continuous"
        $progressBar.Minimum = 0
        $progressBar.Maximum = 100
        $progressBar.Value = 0
    } else {
        $progressBar.Style = "Marquee"
    }

    $filesDone = 0
    $summaryStarted = $false
    $fileLineRegex = '(?i)(New File|EXTRA File|\*EXTRA File|Newer|Older|Tweak|Changed|Lonely File|Same)'

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "robocopy.exe"
        $psi.Arguments = ($fullArgs -join " ")
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        $script:proc = $proc

        while ((-not $proc.StandardOutput.EndOfStream) -and (-not $script:cancelRequested)) {
            $line = $proc.StandardOutput.ReadLine()
            if ($null -eq $line) { break }

            $txtOutput.AppendText($line + "`r`n")
            $txtOutput.SelectionStart = $txtOutput.TextLength
            $txtOutput.ScrollToCaret()

            if ($line -match "----") {
                $summaryStarted = $true
            }
            elseif (-not $summaryStarted -and $line -match $fileLineRegex -and $line -notmatch '(?i)\bDir\b') {
                $filesDone++
                $fileName = ($line.Trim() -split '\s{2,}|\t')[-1]
                if ($total -gt 0) {
                    $pct = [Math]::Min(100, [Math]::Round(($filesDone / $total) * 100))
                    $progressBar.Value = $pct
                    $lblStatus.Text = "Copiando ($pct%): $fileName"
                } else {
                    $lblStatus.Text = "Copiando: $fileName"
                }
            }
            [System.Windows.Forms.Application]::DoEvents()
        }

        if ($script:cancelRequested -and -not $proc.HasExited) {
            try { $proc.Kill() } catch {}
            $lblStatus.Text = "Copia cancelada por el usuario."
            $progressBar.Style = "Continuous"
        } else {
            $proc.WaitForExit()
            if ($progressBar.Style -eq "Marquee") { $progressBar.Style = "Continuous" }
            if ($proc.ExitCode -lt 8) { $progressBar.Value = 100 }
            $lblStatus.Text = "Codigo $($proc.ExitCode): " + (Get-RobocopyExitMessage $proc.ExitCode)
        }
    }
    catch {
        $lblStatus.Text = "Error al ejecutar robocopy."
        [System.Windows.Forms.MessageBox]::Show("Error al ejecutar robocopy: $($_.Exception.Message)", "Error", "OK", "Error")
    }
    finally {
        $script:isRunning = $false
        $script:proc = $null
        $btnRun.Text = "Ejecutar Robocopy"
        $btnRun.BackColor = [System.Drawing.Color]::LightGreen
        $btnPreview.Enabled = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
})

# ------------------------------------------------------------------
# Mostrar la ventana
# ------------------------------------------------------------------
[void]$form.ShowDialog()

<#
    NOTA sobre bloqueo de ejecucion de scripts en Windows:
    Si al hacer doble clic o "Ejecutar con PowerShell" aparece un error
    de politica de ejecucion, abre PowerShell como Administrador y ejecuta
    una sola vez:

        Set-ExecutionPolicy -Scope CurrentUser RemoteSigned

    Luego confirma con "S" (Si). Esto permite ejecutar scripts locales
    como este sin afectar la seguridad general del equipo.
#>
