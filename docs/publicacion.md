# Publicación pública y privacidad — APE 09 y APE 10

## Entrega APE 10

La rama de entrega es [`ape10`](https://github.com/marco-cst/pet-clinic/tree/ape10)
en `https://github.com/marco-cst/pet-clinic`. El
[cierre técnico](ape10/cierre-resultados.md) recoge el despliegue AWS confirmado
por el estudiante. Su publicación no ejecuta operaciones AWS ni reconstruye la
imagen Docker; conserva [Apache 2.0](../LICENSE.txt) y atribución a Spring PetClinic.

Antes del push se revisan los archivos y objetos alcanzables por `ape10`, incluidos
blobs históricos y mensajes de commit, no solo `.gitignore` o el árbol actual.
Se distinguen los valores públicos de demostración heredados de upstream de
credenciales reales. Los seis commits privados de APE 09 quedan fuera de la
ascendencia pública. No se publican evidencias, claves PEM, secretos, `.env` reales
ni rutas personales; un escaneo heurístico no garantiza detectar todo secreto desconocido.

Las secciones siguientes conservan los resultados históricos de sanitización de
APE 09; sus recuentos no representan la nueva auditoría del cierre APE 10.

## Procedencia y separación de historiales

Spring PetClinic pertenece a **Spring Projects y sus contribuidores originales**:
https://github.com/spring-projects/spring-petclinic.git, **Apache 2.0**.
El punto de partida público es `3be767b4d6ebde5e331302c546d31a3e6884737c`.
No se modifica su historial, licencia ni lógica de negocio.

La rama **`publicacion-ape09`** se preparó con un único commit nuevo sobre ese
commit original. No es un merge ni un cherry-pick de los commits de trabajo:
incorpora exclusivamente la instantánea final sanitizada. El repositorio público
personal conserva `main` y `publicacion-ape09` en `73a5368`; no se modifican al
publicar `ape10`. Los respaldos con historial privado permanecen solo locales.
No publicar esos respaldos ni tags mediante opciones globales de push.

## Privacidad

La auditoría revisó los seis commits locales del APE y sus blobs, incluidos textos
UTF-16. Se localizaron rutas personales en evidencias históricas; no se detectaron
las contraseñas reales revisadas. Hubo coincidencias heurísticas genéricas en
archivos técnicos/binarios, que no justifican modificar la aplicación original.

Se excluyen del árbol y del historial nuevo público:

- `docs/evidencias/` y `docs/evidencias-locales/`: logs, dumps, snapshots e inventarios.
- `contexto/`, `.env` y variantes, salvo `.env.example` con valores ficticios.
- Almacenes locales de credenciales, claves/certificados privados, backups,
  volcados, archivos temporales y overrides locales no destinados a distribución.

Los archivos de evidencia no se borran: permanecen en el directorio de trabajo
original y en sus commits locales. La preparación usa un worktree separado, para
no retirar del disco los archivos que seguían versionados en la rama de trabajo.
Los informes públicos son resúmenes sanitizados de resultados reales. No contienen
rutas del equipo, volcados del entorno ni enlaces que dependan de esos archivos.

Los scripts versionados derivan su raíz de `$PSScriptRoot` y aceptan salidas
relativas; no dependen de una carpeta personal ni de un nombre de usuario. Los
paths de contenedor como `/app` y `/var/lib/mysql` son parte de la configuración,
no rutas personales. Los helpers privados de validación no se distribuyen.

`.gitignore` no impide `git add -f`: no forzar la inclusión de material privado.
Un escaneo de patrones no garantiza detectar todos los secretos desconocidos.
La identidad y correo de **autor Git** son metadatos públicos legítimos, distintos
de usuarios del sistema o contraseñas: revisarlos antes del push. No se inventa
una identidad ni se anonimiza la autoría upstream.

Los valores de demostración heredados en propiedades de la aplicación y en
`k8s/` ya son públicos en upstream: no son las credenciales privadas del
laboratorio ni son adecuados para producción. Se conservan sin alterar código.

## CI heredado

Maven, Gradle y Kind conservan sus jobs, pero solo tienen `workflow_dispatch`.
No se ejecutan automáticamente por push/PR. PostgreSQL/Kind no forman parte de
la validación del APE 09 y requieren adaptación antes de un uso manual. No se
añadieron servicios ni se ejecutó la suite o esos workflows para esta preparación.

## Comprobaciones y alcance

Para la instantánea sanitizada de APE 09 se verificó que el único padre del commit
nuevo fuera el commit fuente original,
que ningún commit privado local sea ancestro de publicación, que no haya archivos
privados en el árbol/historial nuevo, que funcionen los enlaces Markdown locales
y que el Compose conserve su configuración. Se comparan fuentes, POM, Dockerfiles,
Compose y licencia con la instantánea funcional anterior. No se reconstruyen
imágenes ni se ejecutan acciones Docker que cambien recursos.

Resultados históricos de las comprobaciones de preparación de APE 09:

| Comprobación | Resultado |
|---|---|
| Archivos candidatos revisados | 148; sin coincidencias con las cuatro contraseñas privadas comprobadas ni patrones de clave/token revisados |
| Integridad del respaldo | 165 evidencias con SHA-256 idéntico; `main` y respaldo sin cambios |
| Aplicación y licencia | Idénticas al commit upstream |
| Archivos retenidos sin sanitización | 134 idénticos a la instantánea de trabajo, incluidos Dockerfiles, Compose y scripts |
| Enlaces Markdown locales | 14 válidos, sin depender de evidencias excluidas |
| Sintaxis PowerShell | Dos scripts y 15 bloques de documentación válidos, sin ejecutarlos |
| Compose normal y override | Configuración válida usando `.env.example`; sin levantar recursos |
| CI | Tres workflows solo manuales, con jobs intactos; no ejecutados |

La privacidad de archivos no equivale a una auditoría completa de seguridad de la
aplicación. Las limitaciones de pruebas y mediciones se describen en el README.
El informe PDF con capturas reales y la revisión académica siguen pendientes si
todavía no se han entregado; no se generan evidencias ficticias.

## Publicar únicamente `ape10`

Usar autenticación administrada por Git/GitHub, nunca tokens incrustados en URLs.
Desde la rama `ape10`, tras aprobar la auditoría y crear los commits:

```powershell
$repoPersonal = 'https://github.com/marco-cst/pet-clinic.git'
if ((git branch --show-current).Trim() -ne 'ape10') { throw 'Rama incorrecta.' }
if (git status --porcelain) { throw 'Hay cambios pendientes.' }
git log --oneline '73a5368..ape10'
git ls-remote --heads $repoPersonal refs/heads/main refs/heads/publicacion-ape09 refs/heads/ape10
git -c push.followTags=false push --dry-run --no-follow-tags $repoPersonal 'refs/heads/ape10:refs/heads/ape10'
if ($LASTEXITCODE -ne 0) { throw 'Revisar el destino antes de publicar.' }
git -c push.followTags=false push --no-follow-tags $repoPersonal 'refs/heads/ape10:refs/heads/ape10'
if ($LASTEXITCODE -ne 0) { throw 'Publicacion no confirmada; no usar force.' }
```

El refspec explícito publica solo `ape10` y sus ancestros; no actualiza otras
ramas ni tags. Verificar el hash remoto y comparar también `main` y
`publicacion-ape09` con la consulta previa:

```powershell
$local = (git rev-parse refs/heads/ape10).Trim()
$refRemota = git ls-remote --heads $repoPersonal refs/heads/ape10
if ($LASTEXITCODE -ne 0 -or -not $refRemota) { throw 'No se pudo verificar la rama remota.' }
$remoto = ($refRemota -split '\s+')[0]
if ($remoto -ne $local) { throw 'El hash remoto no coincide.' }
git ls-remote --heads $repoPersonal refs/heads/main refs/heads/publicacion-ape09
```

**No usar `--all`, `--mirror`, `--tags`, `--force` ni refspecs hacia `main` o
`publicacion-ape09`.** La rama publicada no incluye archivos ignorados ni objetos
privados no alcanzables por su historial. No se cambia infraestructura AWS ni
se repiten bootstrap, creación de secretos o publicación de imagen.
