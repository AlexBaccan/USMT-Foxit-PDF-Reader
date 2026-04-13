# Herramienta de migración de perfiles con USMT (Foxit PDF Reader + menú inicio)

Scripts de backup y restauración de las preferencias de **Foxit PDF Reader** y del **menú de inicio** de los perifles de usuarios de Windows utilizando **USMT** (User State Migration Tool)

> igual puedes modificar el script para que solo sea uno? integrar el load y el save y cargar de manera dinamica que funcion quieres usando un flag en el cli de powershell, algo como `archivo.ps1 --use-load` / `archivo.ps1 --use-save`

## ¿Qué incluye?

- **`BackupSave.ps1`** : Script de captura (origen).  
  Ejecutar en el equipo del usuario **antes** del cambio de PC o perfil.
- **`BackupLoad.ps1`** : Script de restauración (destino).  
  Ejecutar en el equipo **destino** o después de reinstalar el sistema.
- **`MigCustom.xml`** : Archivo de migración personalizado para Foxit PDF Reader (configuración y datos de usuario).

Además, los scripts requieren los archivos XML estándar de USMT:

- `MigApp.xml`
- `MigDocs.xml`
- `MigUser.xml`

Estos tres ficheros deben estar en la misma carpeta que los scripts. Suelen distribuirse con Windows ADK o con la propia USMT.

> deberias incluir el link al adk https://learn.microsoft.com/es-es/windows-hardware/get-started/adk-install y algo de info sobre el usmt: como y cuando genera esos xml. asume que el man que esta haciendo cosas sabe y que no tenga que googlear nada

## Requisitos previos

- **`Windows 11`** (x64).
  > solo windows 11? windows 10 no?
- **`Permisos de administrador`** local en ambos equipos.
- **`USMT`** instalada (Windows Assessment and Deployment Kit – ADK).  
  Los scripts buscan `scanstate.exe` y `loadstate.exe` en las rutas típicas:
  - `C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64`
  - `C:\Program Files\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64`
- El usuario de destino **debe haber iniciado sesión al menos una vez** en el equipo nuevo (dado que hay configuraciones que no se aplican si no es el caso).
- Carpeta de almacenamiento (accesible desde ambos equipos) para guardar los datos de migración. Puede ser una ruta local o de red.
- Es de vital importancia cerciorarse de que tanto la **versión del software** que se migre como el **idioma** de los equipos sean los mismos.

## Archivos necesarios en la carpeta del script

Asegúrate de que los siguientes archivos coexistan en el mismo directorio:

    Carpeta_de_trabajo/
        ├── BackupSave.ps1
        ├── BackupLoad.ps1
        ├── MigCustom.xml
        ├── MigApp.xml
        ├── MigDocs.xml
        └── MigUser.xml

> **Nota:** `MigApp.xml`, `MigDocs.xml` y `MigUser.xml` son los archivos originales de USMT. Si no los tienes, puedes copiarlos desde la carpeta de instalación de USMT (`%ProgramFiles(x86)%\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool\amd64\`) o desde cualquier instalación existente de Windows ADK.

> ngl: las instrucciones son simples, pero pesadas de seguir porque tienes que hacer mucha comprobación previa. cual seria las posibilidad de hacer un menu en powershell? que busque directamente los ficheros y rutas

## Funcionamiento

### Captura del perfil de usuario (BackupSave.ps1)

- Comprueba que se ejecuta como administrador.
- Busca `scanstate.exe` (USMT).
- Captura el perfil del usuario especificado (`-userOriginal`) usando:
  - `MigApp.xml` → aplicaciones comunes
  - `MigDocs.xml` → documentos y archivos de usuario
  - `MigUser.xml` → configuración adicional de Windows
  - `MigCustom.xml` → carpetas y registro de Foxit Software
- Guarda el resultado en la carpeta `-almacen`.
- Además, copia el archivo `start2.bin` (menú de inicio personalizado) del perfil del usuario al almacén.

### Restauración del perfil de usuario (BackupLoad.ps1)

- Verifica permisos de administrador.
- Busca `loadstate.exe`.
- Aplica los datos del almacén (`-almacen`) sobre el perfil del usuario destino (`-userDestino`), mapeando el usuario original (`-userOriginal`) al destino.
- Utiliza los mismos archivos XML para definir qué restaurar.
- Copia `start2.bin` desde el almacén al perfil del usuario destino y reinicia el proceso `StartMenuExperienceHost` para que los cambios sean visibles.

## Parámetros

### BackupSave.ps1 (captura)

| Parámetro      | Obligatorio | Descripción                                                  |
| -------------- | ----------- | ------------------------------------------------------------ |
| `userOriginal` | Sí          | Usuario origen (formato `DOMINIO\nombre` o `EQUIPO\nombre`). |
| `almacen`      | Sí          | Ruta donde se guardarán los datos de migración.              |
| `rutaUSMT`     | No          | Ruta a la carpeta que contiene `scanstate.exe`.              |

### BackupLoad.ps1 (restauración)

| Parámetro      | Obligatorio | Descripción                                           |
| -------------- | ----------- | ----------------------------------------------------- |
| `userOriginal` | Sí          | Usuario original (el mismo que se usó en la captura). |
| `userDestino`  | Sí          | Usuario destino (en el equipo nuevo).                 |
| `almacen`      | Sí          | Ruta a la carpeta que contiene los datos migrados.    |
| `rutaUSMT`     | No          | Ruta a la carpeta que contiene `loadstate.exe`.       |

## Ejemplos de uso

### Capturar perfil (en el equipo origen)

#### Ejecutar como administrador

`.\BackupSave.ps1 -userOriginal "DOMINIO\UsuarioAleatorio" -almacen "D:\Migracion\UsuarioAleatorio"`

#### Si USMT no está en las rutas más comunes

`.\BackupSave.ps1 -userOriginal "DOMINIO\UsuarioAleatorio" -almacen "\\servidor\compartido\migracion" -rutaUSMT "C:\USMT\amd64"`

### Restauración del perfil (en el equipo destino)

#### Ejecutar como administrador

`.\BackupLoad.ps1 -userOriginal "DOMINIO\UsuarioAleatorio" -userDestino "DOMINIO\UsuarioAleatorio" -almacen "D:\Migracion\UsuarioAleatorio"`

#### Si el nombre del usuario destino es diferente (se crea y habilita el nuevo usuario automáticamente)

`.\BackupLoad.ps1 -userOriginal "DOMINIO\UsuarioAleatorio" -userDestino "DOMINIO\UsuarioNuevo" -almacen "\\servidor\compartido\migracion"`

## Configuración de Foxit PDF Reader

El archivo `MigCustom.xml` incluye los siguientes componentes:

**Archivos de usuario** (conservar preferencias, historial, ajustes de interfaz, etc)

- `%CSIDL*APPDATA%\Foxit Software\\\**\\\_`
- `%CSIDL*LOCAL_APPDATA%\Foxit Software\\\**\\\_`

**Registro de usuario** (claves de configuración y personalización).

- `HKCU\Software\Foxit Software\\\*`

> **Nota**: Si deseas migrar otra aplicación, puedes editar `MigCustom.xml` añadiendo nuevas rutas o claves de registro, o crear tu propio XML adicional e incluirlo en los arrays `$xmlFiles` de los scripts.

## Códigos de salida

- 0: Operación realizada con éxito.
- 1: Error (Falta de permisos, herramientas, archivos XML no encontrados, fallo en USMT, rutas erróneas, etc)

Los logs se generan automáticamente en la carpeta de almacenamiento que se haya indicado.
`scanstate.log` es el log de la captura
`loadstate.log` es el log de la restauración

## Advertencias

- El script no migra controladores, aplicaciones completas (solo configuración), ni archivos del sistema.

- La restauración del menú de inicio (`start2.bin`) funciona en Windows 10 y Windows 11. Si no se encuentra el archivo, se omite sin detener la restauración del perfil.

- Si el usuario destino no ha iniciado sesión previamente, su perfil no estará creado y `loadstate.exe` fallará. Usa `/lac` (local account create) que ya está incluido en el script para crearlo automáticamente.

- Para entornos con dominios, asegúrate de que el equipo destino tenga conectividad con el controlador de dominio o usa cuentas locales.

## Notas adicionales

- Si se usan rutas de red para `-almacen`, asegúrate de que la cuenta de sistema (o con la que ejecutes el script) tenga permisos de lectura y escritura.

- Se puede ajustar el nivel de detalle escrito en los logs cambiando el parámetro `/v:5` desde `/v:1`(sólo errores) hasta `/v:13`(máximo detalle).

## Pruebas realizas

- Migración local: completada sin problemas. Toda la configuración y preferencias restauradas de forma exitosa.

- Migración entre equipos: bloqueado por el antivirus. No se han podido hacer más pruebas.

[![Autor](https://img.shields.io/badge/Hecho_por-Alejandro%20Freire%20Gil-blue)](https://github.com/AlexBaccan)
