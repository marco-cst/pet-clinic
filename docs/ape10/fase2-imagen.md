# APE 10 — Fases 2A y 2B: imagen existente y publicación

**Informe histórico de publicación de imagen.** El despliegue EC2/RDS se completó
posteriormente: véase [cierre y resultados reales](cierre-resultados.md).
Los estados «pendiente» y «no ejecutado» siguientes corresponden a esta fase,
no al estado final del APE 10. No repetir login, tag, push o pull para cerrar la entrega.

Comprobaciones realizadas el **30-12-2026**, UTC−05. Las secciones 1–7 registran
la preparación local de la fase 2A. Las secciones 8–11 documentan la publicación
autorizada en Docker Hub durante la fase 2B, **sin reconstrucción**. No se iniciaron
contenedores ni se accedió a la cuenta AWS. Se conserva la aplicación **Spring PetClinic**, de Spring
Projects y sus contribuidores, bajo [Apache 2.0](../../LICENSE.txt):
https://github.com/spring-projects/spring-petclinic.git.

## 1. Preparación del repositorio

Se creó un clon independiente de `https://github.com/marco-cst/pet-clinic.git`
mediante `--single-branch --branch main --no-tags`. No se clonó el repositorio
privado local ni se utilizó su rama de trabajo como base.

| Comprobación | Resultado |
|---|---|
| Commit inicial de `main` | `73a5368461af099331ae924e82231fc1d524c243` |
| Rama de desarrollo creada | `ape10`, en ese mismo commit |
| Remoto `origin` del clon nuevo | `https://github.com/marco-cst/pet-clinic.git` |
| Historial académico nuevo | Un commit sobre `3be767b4d6ebde5e331302c546d31a3e6884737c` |
| Tags | Ninguno |
| Commits privados del APE 09 | Los seis objetos comprobados están ausentes del clon |
| Contexto copiado | Únicamente `APE09.md` y `APE10.md`, idénticos por SHA-256 |
| Exclusiones | `contexto/` y `docs/evidencias/` ignorados; sin archivos de esas rutas versionados |

Los repositorios/worktrees anteriores permanecen intactos. Se inventariaron y
compararon las **165 evidencias originales**, con SHA-256 idéntico, sin borrar
archivos. No se copiaron `.env`, claves SSH, credenciales AWS ni evidencias
antiguas al nuevo proyecto: únicamente se guardó un inventario privado de hashes.

Al finalizar la fase, HEAD sigue en `73a5368`: este informe es un archivo nuevo
sin commit. No se hizo push ni se alteró ninguna rama remota.

## 2. Docker y herramientas

| Componente | Resultado observado |
|---|---|
| Docker Desktop | Instalado y operativo; versión `4.98.0.245422` |
| Docker CLI / motor | `29.9.2` / `29.9.2` |
| Docker Compose | `v5.6.1` |
| Contexto | `desktop-linux` |
| Motor | Linux, arquitectura `x86_64` |
| Recursos informados por el motor local | 12 CPU; `8165011456` bytes de memoria |
| SSH y SCP | Ejecutables disponibles; no se abrieron conexiones ni transfirieron archivos |
| OpenSSH | `OpenSSH_for_Windows_9.5p2, LibreSSL 3.8.2` |

El motor respondió correctamente a `docker version`, `docker info` e inspección
de imagen. El servicio Windows de Docker aparecía detenido, pero sus procesos
y la API Linux estaban operativos: no se interpretó el estado del servicio por
sí solo como un fallo. No fue necesario iniciar Docker desde esta sesión.
Los recursos de la tabla pertenecen a Docker Desktop, **no a la futura EC2**.

## 3. Imagen reutilizable del APE 09

Se inspeccionó la imagen local existente, seleccionando únicamente metadatos;
no se consultaron variables de entorno completas ni credenciales.

| Campo | Valor observado |
|---|---|
| Referencia local | `petclinic:optimized` |
| ID | `sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e` |
| Tamaño exacto `.Size` | **392422160 bytes** |
| Sistema operativo | `linux` |
| Arquitectura | `amd64` |
| Usuario | `10001:10001` |
| Directorio de trabajo | `/app` |
| ENTRYPOINT | `["java","-jar","/app/petclinic.jar"]` |
| CMD | `["--spring.output.ansi.enabled=never"]` |
| Creación informada por Docker | `2026-12-27T02:00:17.782725929Z` |
| Licencia OCI | `Apache-2.0` |
| Revisión OCI | Commit upstream `3be767b4d6ebde5e331302c546d31a3e6884737c` |

El tamaño coincide **exactamente**, con diferencia de **0 bytes**, con el
[informe multi-stage del APE 09](../fase3-multistage.md). Plataforma, usuario,
ENTRYPOINT, CMD y directorio coinciden con el [Dockerfile](../../Dockerfile).
La plataforma `linux/amd64` es la correspondiente al despliegue previsto sobre
Amazon Linux 2023 **x86_64**, no ARM/Graviton.

**Decisión: reutilizar la imagen existente, sin reconstruirla.** Esta comprobación
valida los metadatos y su correspondencia con la documentación; no repite build,
arranque, HTTP, CRUD, conexión RDS ni pruebas TLS. El tamaño no es consumo de RAM
ni tamaño de descarga comprimida. Tampoco demuestra por sí solo la procedencia
de todo el contenido de la imagen.

Docker también informa una referencia local
`petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e`.
No es una referencia del repositorio Docker Hub autorizado ni acredita que se
haya publicado allí. El **digest del registro de destino** deberá registrarse y
verificarse después del push autorizado, sin asumir que coincide con el ID local.

## 4. Etiqueta y cuenta confirmadas

```text
marcocst/petclinic:ape09-optimized-amd64-v1
```

La cuenta Docker Hub **marcocst** y el repositorio público **marcocst/petclinic**
fueron confirmados expresamente por el estudiante para la fase 2B; no se
infirieron del usuario GitHub. La etiqueta identifica la primera versión publicada del
artefacto optimizado; la asociación con `73a5368` y con el ID local debe conservarse
en el registro del despliegue. La revisión OCI sigue identificando al upstream;
no se cambió para simular una reconstrucción desde el commit académico.

En la fase 2A todavía no se había creado la etiqueta ni realizado login o push.
La publicación y el digest obtenidos después de la autorización constan en las
secciones 9–10. El despliegue posterior utilizará la referencia inmutable, no solo
la etiqueta.

## 5. Alcance AWS y decisiones posteriores

Según la comprobación manual comunicada por el estudiante, se reutilizarán los
recursos existentes de **us-east-2 (Ohio)**: la EC2 **t3.micro** detenida y el RDS
disponible. No se verificaron desde esta sesión ni se encendieron recursos.
Sus identificadores se omiten de este informe público.

Se mantienen las decisiones aprobadas para fases siguientes:

- Compose AWS independiente con solo app; sin cambiar el
  [Compose local del APE 09](../../docker-compose.yml).
- Imagen fijada por digest; puerto 80 del host hacia 8080 del contenedor.
- RDS privado; esquema nuevo `petclinic`, conservando los datos del APE 08.
- JDBC con `sslMode=VERIFY_IDENTITY` y truststore Java con CA oficiales de RDS.
- Inicialización única y usuario de aplicación con privilegios mínimos.
- Límites JVM/contenedor sujetos a pruebas; Actuator limitado a `health`.

No se implementó configuración AWS, se instaló AWS CLI ni se cambió lógica de
negocio. Las tareas pendientes no son pruebas ya superadas.

## 6. Evidencias privadas y capturas

Las evidencias se conservan **solo localmente** en
`docs/evidencias/ape10/fase2/`, cubierta por `.gitignore`. Incluyen estado Git,
metadatos seleccionados de imagen, versiones, comparación e integridad del
respaldo. La recopilación normalizada está en `checks-20261230-140513/` dentro
de esa carpeta. No se añaden enlaces públicos a los registros privados.

Desde la raíz del nuevo proyecto, estos comandos permiten tomar capturas reales
sin construir, iniciar servicios, publicar o mostrar secretos:

```powershell
# Captura 1: ape10, commit de partida, remoto y ausencia de tags.
git status --short --branch
git log -1 --format='%h %s'
git remote -v
git branch -a
git tag --list

# Captura 2: exclusiones, sin mostrar el contenido de los archivos privados.
git check-ignore -v -- contexto/APE09.md contexto/APE10.md docs/evidencias/ape10/fase2/session.json

# Captura 3: disponibilidad del motor Linux y Compose.
docker version --format 'Client={{.Client.Version}} Server={{if .Server}}{{.Server.Version}}{{end}}'
docker compose version
docker info --format 'OS={{.OSType}} Architecture={{.Architecture}}'

# Captura 4: identidad, tamano exacto, plataforma y usuario de la imagen.
docker image inspect petclinic:optimized --format 'ID={{.Id}} SizeBytes={{.Size}} Platform={{.Os}}/{{.Architecture}} User={{.Config.User}}'
docker image inspect petclinic:optimized --format 'ENTRYPOINT={{json .Config.Entrypoint}} CMD={{json .Config.Cmd}}'

# Captura 5: herramientas de transferencia, sin usar claves ni conectarse.
Get-Command ssh, scp | Select-Object Name, CommandType
ssh -V
```

`ssh -V` escribe normalmente la versión en stderr; eso no significa que falle
SSH. No capturar `.env`, entornos de contenedores, configuración Docker completa,
tokens o claves. Las capturas se toman manualmente: no se fabricaron imágenes.

## 7. Resultado de la fase 2A

**Fase 2A satisfecha para preparación e inspección local.** No se encontraron
discrepancias en los metadatos esperados ni impedimentos locales para reutilizar
la imagen. La confirmación de cuenta/repositorio, autorización y publicación
posteriores se documentan a continuación; no formaban parte de las pruebas 2A.

No se modificaron los archivos funcionales del APE 09. Durante **2A** no hubo
reconstrucción, retag, arranque de contenedores, conexiones SSH/SCP, acceso AWS,
commits o push.

## 8. Fase 2B — Auditoría previa a la publicación

Se verificaron nuevamente el ID local, los **392422160 bytes**, `linux/amd64`,
usuario `10001:10001`, ENTRYPOINT y CMD de la sección 3. Todos coincidieron.

Se exportó la imagen a un archivo privado ignorado, sin ejecutar su contenido.
La auditoría no se limitó al sistema de archivos final: recorrió **todas las capas**,
incluidos archivos que pudieran quedar ocultos o eliminados posteriormente.

| Alcance | Resultado real |
|---|---|
| Capas de sistema de archivos | **8**, digests y DiffIDs verificados |
| Entradas en las capas | **2423** |
| Archivos examinados, incluidos archivos dentro de JAR/ZIP | **39903** |
| Archivos JAR/ZIP examinados recursivamente | **97** |
| Entradas de historial de construcción | **20** |
| Bloques de attestation/procedencia | **1**, revisado antes de publicar |
| Capas heredadas comparadas con Temurin oficial fijado por digest | **5**, coincidencia exacta |
| Dependencias implicadas en candidatos comparadas con Maven Central | **5**, SHA-256 idéntico |
| Candidatos iniciales / sin resolver tras revisión | **324 / 0** |

Se revisaron nombres y rutas de archivos, configuración/variables incluidas en
la propia imagen, historial y patrones de claves/tokens/contraseñas. **No se
abrieron los almacenes de credenciales del host**, `.env` locales, claves SSH ni
credenciales AWS. No se imprimieron valores sensibles.

La búsqueda conservadora generó candidatos que se resolvieron con comprobaciones:

- **266** eran enlaces relativos de sistema, idénticos a los de la base oficial.
- **40** eran plantillas públicas de OpenSSL/GnuPG, traducciones de interfaz o
  selectores CSS. Los JAR implicados coincidieron por SHA-256 con sus artefactos
  públicos de Maven Central, usando las coordenadas declaradas, incluido
  `org.webjars.npm:font-awesome`.
- **17** eran el paquete Java `org/apache/catalina/users`, no rutas personales
  del sistema. También se verificó el artefacto público correspondiente.
- Un candidato binario en GnuTLS contenía **cuatro claves de autotest publicadas
  deliberadamente por el proyecto**. Se compararon con
  `lib/crypto-selftests-pk.c` de GnuTLS 3.8.14 y se verificó que la biblioteca
  procedía de la capa oficial sin cambios. No eran claves privadas del laboratorio.

También se identificaron tres configuraciones de demostración de PetClinic
idénticas a las fuentes upstream: no son credenciales reales del laboratorio.
Sus valores de ejemplo no deben utilizarse como credenciales de RDS.

**Resultado: auditoría previa aprobada, sin hallazgos privados pendientes.** El
escaneo de patrones y la comparación de procedencia no garantizan detectar todo
secreto desconocido ni sustituyen una auditoría completa de vulnerabilidades.
La imagen conserva sus valores originales de desarrollo; la configuración AWS
deberá imponer las restricciones de inicialización, TLS y Actuator ya aprobadas.

## 9. Autenticación, etiqueta y publicación realizadas

1. Se confirmó mediante consulta pública que `marcocst/petclinic` existe y es
   **público**. La etiqueta autorizada devolvía `not found`.
2. `docker login` aceptó la sesión existente administrada por Docker. No se
   proporcionaron contraseñas, no hubo flujo adicional de navegador y no se
   solicitó la contraseña de Google. Solo se conservó el resultado sanitizado.
3. Se ejecutó `docker tag` sobre la imagen existente. El ID de origen y destino
   siguió siendo el mismo, sin reconstrucción.
4. Inmediatamente antes del push se comprobó otra vez la ausencia de la etiqueta
   remota. No se sobrescribió una versión diferente.
5. Se ejecutó únicamente el siguiente push, el **30-12-2026, 14:26 UTC−05**, con
   código de salida **0**:

```powershell
# Operaciones ya realizadas una vez con autorización. No repetir solo para capturas.
docker tag petclinic:optimized marcocst/petclinic:ape09-optimized-amd64-v1
docker push marcocst/petclinic:ape09-optimized-amd64-v1
```

Enlace público de la versión:
[Docker Hub — ape09-optimized-amd64-v1](https://hub.docker.com/r/marcocst/petclinic/tags?name=ape09-optimized-amd64-v1).

No se publicó `baseline`, `latest` ni otra etiqueta. No se hizo push a GitHub.

## 10. Digest remoto y correspondencia con la imagen local

| Identificador | Valor verificado |
|---|---|
| Digest remoto del índice OCI publicado | `sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e` |
| Manifiesto ejecutable `linux/amd64` | `sha256:a7e8f32d468d10c45ef4fdd81bee4900c6a9211ea9478b9d206c021163ddd827` |
| Digest de configuración de esa imagen | `sha256:9781bf4709682f89391ed56a3a07dbdd5159c9315d7a36ffcffbce94d7fb2c66` |
| Configuración y capas del manifiesto remoto frente al export local | Misma configuración y **8 digests de capas idénticos** |
| Acceso público | Consulta anónima a la API pública de Docker Hub satisfactoria; tag, digest y plataforma coincidentes |
| Imagen local original después del push | Mismo ID, sin modificación |

El índice incluye **un manifiesto ejecutable linux/amd64 y una attestation**,
esta última identificada como `unknown/unknown`. No representa otra arquitectura
ejecutable ni una segunda etiqueta publicada.

En este caso concreto el digest remoto coincide con el ID mostrado por Docker
Desktop, porque identifica el índice OCI exportado. Se comprobó realmente; no se
dedujo esa igualdad como regla general. El digest de configuración es distinto
y **no debe usarse como referencia de `docker pull`**.

Comando preparado para usar posteriormente en EC2 x86_64, **no ejecutado en AWS**:

```powershell
docker pull --platform linux/amd64 marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e
```

El comando descarga por digest; no construye ni inicia un contenedor. El arranque,
la conexión con RDS, TLS, CRUD y consumo de recursos quedan para fases posteriores.

## 11. Evidencias y capturas de la fase 2B

Los registros privados están bajo `docs/evidencias/ape10/fase2b/`, ignorado por Git.
Se conservaron el export local, inventario de capas, resultados iniciales y revisión
de candidatos, comparación con fuentes públicas, estado sanitizado de autenticación,
salida del push y manifiestos remotos. **No publicar el directorio ni el export**.
El resultado final de auditoría es `audit-reviewed-report.json`; el informe inicial
conserva los candidatos antes de clasificarlos.

Capturas reproducibles sin repetir la publicación ni mostrar credenciales:

```powershell
# Captura A: misma imagen bajo la referencia local y la etiqueta autorizada.
docker image inspect petclinic:optimized marcocst/petclinic:ape09-optimized-amd64-v1 --format 'ID={{.Id}} Bytes={{.Size}} Platform={{.Os}}/{{.Architecture}} User={{.Config.User}}'

# Captura B: resumen de auditoria, sin contenidos de archivos ni valores secretos.
$audit = Get-Content -Raw docs/evidencias/ape10/fase2b/audit-reviewed-report.json | ConvertFrom-Json
$audit | Select-Object Passed, LayerCount, FilesScannedIncludingNestedArchives, ZipArchivesScanned, InitialCandidates, ReviewedNonPrivateCandidates, UnresolvedCandidates | Format-List

# Captura C: salida conservada del push real; no volver a ejecutar docker push.
Get-Content docs/evidencias/ape10/fase2b/docker-push.txt

# Captura D: digest y plataforma del artefacto remoto, mediante consulta de lectura.
docker buildx imagetools inspect marcocst/petclinic:ape09-optimized-amd64-v1
docker buildx imagetools inspect marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e

# Captura E: rama de trabajo y exclusion de evidencias.
git status --short --branch
git check-ignore -v -- docs/evidencias/ape10/fase2b/publication-report.json
```

Para la captura web, abrir el enlace público de Docker Hub y mostrar la etiqueta,
digest y plataforma, evitando paneles de sesión o autenticación. No se fabricaron
capturas ni se exponen tokens, códigos de dispositivo o contraseñas.

**Resultado 2B: publicación y verificación remota satisfactorias.** Solo se
actualiza este informe público; la aplicación y el despliegue local siguen intactos.
No se accedió a AWS, no se borraron recursos y no se hicieron commits ni push Git.
