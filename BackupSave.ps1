<#
.SYNOPSIS
    Captura el perfil de usuario indicado vía USMT y guarda su configuración de menú de inicio.

.DESCRIPTION
    Este script debe ejecutarse en el equipo ORIGEN. Realiza un backup del perfil de usuario
    especificado usando scanstate.exe y copia el archivo start2.bin a la carpeta de almacenamiento para su posterior restauración.

.PARAMETER userOriginal
    Nombre del usuario a migrar ('DOMINIO\Usuario' o 'EQUIPO\Usuario').

.PARAMETER almacen
    Ruta a la carpeta donde se guardarán los datos de migración.

.PARAMETER rutaUSMT
    (Opcional) Ruta a la carpeta que contiene scanstate.exe. Si no se indica, se buscará en las rutas más comunes.

.EXAMPLE
    .\BackupSave.ps1 -userOriginal "CONTOSO\juan.perez" -almacen "\\servidor\compartido\migracion"

    Captura el perfil de 'juan.perez' y guarda los datos en la carpeta especificada (puede ser una dirección de red o una dirección local).
    Es importante que la ruta del Almacén no sea "C:\", ya que por permisos no podremos escribir en la raíz.

.NOTES
    Requiere permisos de administrador y tener instalado Windows ADK (USMT).
    Se recomienda ejecutar el script desde el directorio donde está almacenado scanstate.exe y los scripts .XML
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$userOriginal,

    [Parameter(Mandatory = $true)]
    [string]$almacen,

    [Parameter(Mandatory = $false)]
    [string]$rutaUSMT
)

# Funciones auxiliares

<#
    Función Write-Log: función para escribir logs
        Parámetros:
            $Message: mensaje que se escribirá en el log.
            $Level: nivel del mensaje, en este caso será INFO por defecto.
        Variables:
            $fecha: Fecha actual en formato "AÑO-MES-DIA HORA:MIN:SEG".
        Funcionalidad:
            Almacena la fecha actual y la imprime por pantalla junto con el mensaje y nivel indicados en los parámetros previos.
#>
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $fecha = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$fecha] [$Level] $Message"
}

<#
    Función Test-Admin: función para comprobar estatus de administrador
        Variables:
            $identity: obtiene la identidad del usuario que está ejecutando el script.
            $principal: crea el objeto "WindowsPrincipal" a partir de la identidad anterior.
        Funcionalidad:
            Devuelve un boolean (true, false) como resultado de la comprobación de si el usuario pertenece al grupo "Administrator".
#>
function Test-Admin {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

<#
    Función Get-USMTPath: función que devuelve la ruta del fichero scanstate.exe
        Variables:
            $rutasComunes: almacena las dos rutas más comunes donde se almacenan los ejecutables de USMT.
        Funcionalidad:
            Se comprueba la validez de la ruta indicada anteriormente en $rutaUSMT.
            En caso negativo, se pruebas las rutas comunes.
            Como respuesta, devuelve la ruta donde se encuentra scanstate.exe ó un error de ruta no encontrada.
#>
function Get-USMTPath {
    if ($rutaUSMT -and (Test-Path "$rutaUSMT\scanstate.exe")) {
        return $rutaUSMT
    }
    $rutasComunes = @(
        "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64",
        "${env:ProgramFiles}\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64"
    )
    foreach ($path in $rutasComunes) {
        if (Test-Path "$path\scanstate.exe") { return $path }
    }
    throw "No se encontró scanstate.exe. Especifica la ruta con -rutaUSMT."
}

<# Verificaciones iniciales necesarias
    Comprobación de permisos al ejecutar - se necesita ser administrador.
    Comprobación de rutas - se necesita la ruta exacta de las herramientas USMT
        En caso contrario, devuelve un ERROR
    Comprobación (y creación) de la carpeta que almacenará los ficheros .MIG y demás ficheros a migrar
#>
if (-not (Test-Admin)) {
    Write-Log "Este script debe ejecutarse como administrador." -Level "ERROR"
    exit 1
}

try {
    $toolsPath = Get-USMTPath
    Write-Log "Herramientas USMT encontradas en: $toolsPath"
}
catch {
    Write-Log $_.Exception.Message -Level "ERROR"
    exit 1
}

# Crear carpeta de almacenamiento si no existe
if (-not (Test-Path $Almacen)) {
    New-Item -ItemType Directory -Force -Path $almacen | Out-Null
    Write-Log "Carpeta de almacenamiento creada: $almacen"
}

<#  Captura del perfil con scanstate.exe
    En caso de que el script personalizado se llame de forma diferente a "MigCustom.xml", sólo hay que cambiar la línea 95.
    $scriptDir: almacena la ruta del directorio donde se ejecuta el script
#>
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$xmlFiles = @(
    "$scriptDir\MigApp.xml",
    "$scriptDir\MigDocs.xml",
    "$scriptDir\MigUser.xml",
    "$scriptDir\MigCustom.xml"
)

# Validar existencia de los ficheros XML
foreach ($xml in $xmlFiles) {
    if (-not (Test-Path $xml)) {
        Write-Log "Archivo XML no encontrado: $xml" -Level "ERROR"
        exit 1
    }
}

<#
    $xmlArgs: almacena la cadena de argumentos dentro de $xmlFiles separándolas por un espacio: "/i:MigApp.xml /i:MigDocs.xml ..."
    $arguments: almacena la cadena completa del comando, uniendo $xmlArgs junto a las opciones restantes (/ue, /ui, /o /v:5 /l)
        /ue: exclusión de usuarios, se excluyen todos los usuarios del sistema
        /ui: inclusión de usuarios, se incluye el usuario indicado en $userOriginal
        /o: overwrite, reescribe el fichero .MIG en caso de que ya exista uno en la ubicación indicada $almacen
        La opción de /v:5 puede variar entre los valores 1-13 dependiendo de cuánta información se necesite en el log.
#>
$xmlArgs = ($xmlFiles | ForEach-Object { "/i:`"$_`"" }) -join " "
$arguments = "`"$almacen`" $xmlArgs /ue:*\* /ui:`"$userOriginal`" /o /v:5 /l:`"$almacen\scanstate.log`""


# $process: ejecuta scanstate.exe con los argumentos almacenados anteriormente en $arguments y almacena en la variable un objeto para consultar la salida de la ejecución
Write-Log "Iniciando captura del perfil '$userOriginal'..."
$process = Start-Process -FilePath "$toolsPath\scanstate.exe" -ArgumentList $arguments -Wait -NoNewWindow -PassThru

if ($process.ExitCode -ne 0) {
    Write-Log "Error durante ScanState. Código de salida: $($process.ExitCode)" -Level "ERROR"
    exit 1
}
Write-Log "Perfil capturado correctamente."

# Almacenamiento del menú de inicio
try {
    <#
        $userOriginalNombre: divide la variable $userOriginal (dominio\nombre ó equipo\nombre), divide por la "\" y toma el último valor, es decir, el nombre del usuario
        $startBinPath: almacena la ruta donde se encuentra el archivo start2.bin (el identificador "cw5n1h2txyewy" es el mismo para todas las instalaciones W10 y W11).

        Si el archivo existe, se almacena la ruta de destino en $destStartBin añadiendo el nombre del fichero a la ruta indicada anteriormente en $almacen
        Por último, se copia el objeto a la ruta obtenida y se muestra por pantalla un mensaje confirmando el resultado.
        En caso negativo, se emite un error.
    #>
    $userOriginalNombre = $userOriginal.Split('\')[-1]
    $startBinPath = "C:\Users\$userOriginalNombre\AppData\Local\Packages\Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy\LocalState\start2.bin"

    if (Test-Path $startBinPath) {
        $destStartBin = Join-Path $almacen "start2.bin"
        Copy-Item -Path $startBinPath -Destination $destStartBin -Force
        Write-Log "Menú de inicio (start2.bin) copiado al almacén: $destStartBin"
    }
    else {
        Write-Log "No se encontró start2.bin en el perfil del usuario. Se omite la copia del menú de inicio." -Level "WARN"
    }
}
catch {
    Write-Log "Error al copiar start2.bin: $($_.Exception.Message)" -Level "WARN"
}


Write-Log "Proceso de backup finalizado. Los datos están en: $almacen"