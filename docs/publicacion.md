# Preparación de la publicación pública

## Procedencia y separación de historiales

Spring PetClinic pertenece a **Spring Projects y sus contribuidores originales**:
https://github.com/spring-projects/spring-petclinic.git, **Apache 2.0**.
El punto de partida público es `3be767b4d6ebde5e331302c546d31a3e6884737c`.
No se modifica su historial, licencia ni lógica de negocio.

La rama **`publicacion-ape09`** se prepara con un único commit nuevo sobre ese
commit original. No es un merge ni un cherry-pick de los commits de trabajo:
incorpora exclusivamente la instantánea final sanitizada. `main` y
**`respaldo-ape09-privado`** mantienen el historial de trabajo anterior solo local.
No publicar esas ramas ni sus tags mediante opciones globales de push.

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

Se verifica que el único padre del commit nuevo sea el commit fuente original,
que ningún commit privado local sea ancestro de publicación, que no haya archivos
privados en el árbol/historial nuevo, que funcionen los enlaces Markdown locales
y que el Compose conserve su configuración. Se comparan fuentes, POM, Dockerfiles,
Compose y licencia con la instantánea funcional anterior. No se reconstruyen
imágenes ni se ejecutan acciones Docker que cambien recursos.

Resultados de las comprobaciones de preparación:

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

## Publicar solo la rama sanitizada

Crear primero en GitHub un **repositorio personal vacío**, sin inicializar README,
licencia o `.gitignore`. Sustituir la URL por la propia. Usar autenticación del
gestor Git/GitHub, no tokens incrustados en la URL.
Desde cualquier worktree de este repositorio, revisar antes de publicar:

```powershell
$base = '3be767b4d6ebde5e331302c546d31a3e6884737c'
git log --oneline "$base..publicacion-ape09"
git show -s --format=fuller publicacion-ape09
if ((git rev-parse 'publicacion-ape09^').Trim() -ne $base) { throw 'Base de publicacion inesperada.' }
git ls-tree -r --name-only publicacion-ape09 -- docs/evidencias contexto .env
```

La última consulta debe estar vacía. Tras revisar identidad y contenido:

```powershell
$repoPersonal = 'https://github.com/TU_USUARIO/petclinic-ape09.git'
git -c push.followTags=false push --dry-run --no-follow-tags $repoPersonal 'refs/heads/publicacion-ape09:refs/heads/main'
git -c push.followTags=false push --no-follow-tags $repoPersonal 'refs/heads/publicacion-ape09:refs/heads/main'
```

El refspec explícito publica únicamente la rama sanitizada y su historia upstream;
`--no-follow-tags` evita incluir tags por configuración. **No usar `--all`,
`--mirror`, `--tags`, `--force` ni publicar `main`/respaldo locales.** No hace falta
modificar `origin`, que continúa siendo el upstream. Estos comandos son para el
usuario: no se ejecuta ningún push durante la preparación.
