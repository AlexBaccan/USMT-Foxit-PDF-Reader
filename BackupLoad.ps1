<#
.SYNOPSIS
    Restaura un perfil de usuario previamente capturado con USMT y aplica la configuración del menú de inicio.

.DESCRIPTION
    Este script debe ejecutarse en el equipo DESTINO. Utiliza LoadState.exe para aplicar los datos de migración 
    al usuario especificado y copia el archivo start2.bin para personalizar su menú de inicio.

.PARAMETER userOriginal
    Nombre del usuario original (el que se usó en el backup, ej: 'DOMINIO\UsuarioOrigen').

.PARAMETER userDestino
    Nombre del usuario de destino (ej: 'DOMINIO\UsuarioDestino').

.PARAMETER almacen
    Ruta a la carpeta que contiene los datos de migración (debe ser la misma usada en el backup).

.PARAMETER rutaUSMT
    (Opcional) Ruta a la carpeta que contiene loadstate.exe. Si no se indica, se buscará en las rutas más comunes.

.EXAMPLE
    .\BackupLoad.ps1 -userOriginal "CONTOSO\juan.perez" -userDestino "CONTOSO\maria.lopez" -almacen "\\servidor\compartido\migracion"

    Restaura el perfil de 'juan.perez' en la cuenta de 'maria.lopez' y aplica su menú de inicio.

.NOTES
    Requiere permisos de administrador y que el usuario destino haya iniciado sesión al menos una vez.
    Se recomienda ejecutar el script desde el directorio donde está almacenado scanstate.exe y los scripts .XML
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$userOriginal,

    [Parameter(Mandatory = $true)]
    [string]$userDestino,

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
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$timestamp] [$Level] $Message"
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
    Función Get-USMTPath: función que devuelve la ruta del fichero loadstate.exe
        Variables:
            $rutasComunes: almacena las dos rutas más comunes donde se almacenan los ejecutables de USMT.
        Funcionalidad:
            Se comprueba la validez de la ruta indicada anteriormente en $rutaUSMT.
            En caso negativo, se pruebas las rutas comunes.
            Como respuesta, devuelve la ruta donde se encuentra loadstate.exe ó un error de ruta no encontrada.
#>
function Get-USMTPath {
    if ($rutaUSMT -and (Test-Path "$rutaUSMT\loadstate.exe")) {
        return $rutaUSMT
    }
    $rutasComunes = @(
        "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64",
        "${env:ProgramFiles}\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64"
    )
    foreach ($path in $rutasComunes) {
        if (Test-Path "$path\loadstate.exe") { return $path }
    }
    throw "No se encontró loadstate.exe. Especifica la ruta con -rutaUSMT."
}

<# Verificaciones iniciales necesarias
    Comprobación de permisos al ejecutar - se necesita ser administrador.
    Comprobación de rutas - se necesita la ruta exacta de las herramientas USMT
        En caso contrario, devuelve un ERROR
    Comprobación de existencia de la carpeta que almacena los ficheros .MIG y demás ficheros a migrar
#>
if (-not (Test-Admin)) {
    Write-Log "Este script debe ejecutarse como administrador." -Level "ERROR"
    exit 1
}

try {
    $toolsPath = Get-USMTPath
    Write-Log "Herramientas USMT encontradas en: $toolsPath"
} catch {
    Write-Log $_.Exception.Message -Level "ERROR"
    exit 1
}

if (-not (Test-Path $almacen)) {
    Write-Log "No se encuentra la carpeta de almacenamiento: $almacen" -Level "ERROR"
    exit 1
}

<#  Carga del perfil con loadstate.exe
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
        /lac: local account create, para crear la cuenta de usuario local en caso de no haberlo hecho previamente
        /lae: local account enable, para activar la cuenta creada
        /l: crea el log en la ruta indicada
        La opción de /v:5 puede variar entre los valores 1-13 dependiendo de cuánta información se necesite en el log.
#>
$xmlArgs = ($xmlFiles | ForEach-Object { "/i:`"$_`"" }) -join " "
$arguments = "`"$almacen`" $xmlArgs /mu:`"$userOriginal`":`"$userDestino`" /lac /lae /v:5 /l:`"$almacen\loadstate.log`""

# $process: ejecuta loadstate.exe con los argumentos almacenados anteriormente en $arguments y almacena en la variable un objeto para consultar la salida de la ejecución
Write-Log "Iniciando restauración del perfil. Origen: '$userOriginal' -> Destino: '$userDestino'..."
$process = Start-Process -FilePath "$toolsPath\loadstate.exe" -ArgumentList $arguments -Wait -NoNewWindow -PassThru

if ($process.ExitCode -ne 0) {
    Write-Log "Error durante LoadState. Código de salida: $($process.ExitCode)" -Level "ERROR"
    exit 1
}
Write-Log "Perfil restaurado correctamente."

# Carga del menú de inicio
<#
        $userDestinoNombre: divide la variable $userDestino (dominio\nombre ó equipo\nombre), divide por la "\" y toma el último valor, es decir, el nombre del usuario
        $destBinPath: almacena la ruta donde se copiará el archivo start2.bin (el identificador "cw5n1h2txyewy" es el mismo para todas las instalaciones W10 y W11).

        Si la carpeta destino no existe, se crea antes de copiar el start2.bin
        Por último, se copia el objeto a la ruta obtenida y se muestra por pantalla un mensaje confirmando el resultado.
        En caso negativo, se emite un error.
    #>
$sourceStartBin = Join-Path $almacen "start2.bin"
if (Test-Path $sourceStartBin) {
    try {
        $userDestinoNombre = $userDestino.Split('\')[-1]
        $destStartBinPath = "C:\Users\$userDestinoNombre\AppData\Local\Packages\Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy\LocalState"
        
        # Crear carpeta de destino si no existe
        New-Item -ItemType Directory -Force -Path $destStartBinPath | Out-Null
        
        Copy-Item -Path $sourceStartBin -Destination $destStartBinPath -Force
        Write-Log "Menú de inicio (start2.bin) aplicado al usuario '$userDestinoNombre'."
        
        # Reiniciar el proceso del menú inicio para que los cambios sean visibles
        Stop-Process -Name "StartMenuExperienceHost" -Force -ErrorAction SilentlyContinue
        Write-Log "Proceso StartMenuExperienceHost reiniciado."
    } catch {
        Write-Log "Error al aplicar start2.bin: $($_.Exception.Message)" -Level "WARN"
    }
} else {
    Write-Log "No se encontró start2.bin en el almacén. Se omite la personalización del menú de inicio." -Level "WARN"
}

Write-Log "Proceso de restauración finalizado."