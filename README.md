# APE 09 y APE 10 — Spring PetClinic con Docker y AWS

APE 09 compara imágenes convencional y multi-stage y ejecuta MySQL con Compose.
APE 10 reutiliza la imagen publicada y despliega la aplicación en EC2 con RDS privado.
No se modifica la lógica de negocio de Spring PetClinic.

## APE 10 — despliegue completado

Resultados reales confirmados por el estudiante; no se volvieron a ejecutar
operaciones AWS durante el cierre y publicación de esta rama:

| Comprobación | Resultado |
|---|---|
| Servidor | EC2 **t3.micro**, Amazon Linux 2023 |
| Base de datos | Amazon RDS **MySQL 8.4.13**, en subred privada |
| Imagen Docker Hub | [`marcocst/petclinic:ape09-optimized-amd64-v1`](https://hub.docker.com/r/marcocst/petclinic/tags?name=ape09-optimized-amd64-v1) |
| JDBC | TLS con **`VERIFY_IDENTITY`** |
| Disponibilidad | **HTTP 200** y Actuator **UP** |
| Persistencia | Tras recrear el contenedor se conservaron propietario **ID 11** y mascota **ID 14** |
| Monitorización | **11 muestras**, sin reinicios ni eventos OOM observados |
| Memoria final del contenedor | **246,4 MiB de 512 MiB**; muestra final, no pico garantizado |
| Estimación AWS Pricing Calculator | **USD 41,19 mensuales**; estimación, no factura |

El despliegue fija la imagen por digest, separa secretos de Git y conserva los
límites de 512 MiB RAM, 768 MiB RAM+Swap y heap Java máximo de 256 MiB.
TLS protege app→RDS; el acceso web del laboratorio sigue siendo HTTP, no HTTPS.
No es una certificación de seguridad, capacidad sostenida ni alta disponibilidad.

Véanse el [cierre técnico y resultados](docs/ape10/cierre-resultados.md), los
[artefactos AWS](docs/ape10/fase5-artefactos.md), el
[ajuste de memoria](docs/ape10/ajuste-memoria-t3micro.md) y la
[Swap cifrada](docs/ape10/swap-cifrada.md). Los comandos locales de APE 09 que
siguen **no deben usarse para reinicializar el despliegue AWS ya existente**.

## Procedencia, autoría y licencia

Aplicación original de **Spring Projects y sus contribuidores**:
**https://github.com/spring-projects/spring-petclinic.git**.
Commit de partida: **`3be767b4d6ebde5e331302c546d31a3e6884737c`**.
Se conservan [LICENSE.txt](LICENSE.txt), **Apache 2.0** y las cabeceras de copyright.
El laboratorio añade infraestructura y documentación, sin reivindicar la autoría
de PetClinic. La [documentación original](https://github.com/spring-projects/spring-petclinic/blob/3be767b4d6ebde5e331302c546d31a3e6884737c/README.md)
describe el uso upstream con Maven/Gradle e IDE. Se respeta el DCO (`git commit -s`).

## APE 09 — tecnologías y requisitos locales

| Componente | Utilizado |
|---|---|
| Aplicación | Spring Boot 4.2.0, MVC, Thymeleaf y Spring Data JPA |
| Builder | Maven 3.9.16 / JDK 17 |
| Runtime | Temurin JRE 17, Alpine, UID/GID 10001 |
| Base de datos | MySQL Community Server 8.4.13; imagen oficial fijada por digest |
| Entorno probado | Windows 11, PowerShell, Docker Desktop Linux, `linux/amd64` |
| Herramientas observadas | Git 2.51.0, Docker 29.9.2 y Compose 5.6.1 |

Se requieren Git, Docker operativo, `docker compose`, acceso a Docker Hub/Maven
Central y el puerto local **8080 libre**. No hace falta Java/Maven en el host.
Los comandos son PowerShell; no se certifican otras arquitecturas. En Windows,
Docker Desktop utiliza una VM/WSL2 para los contenedores Linux.

## Arquitecturas

### APE 10 — AWS

```mermaid
flowchart LR
    browserAWS["Navegador autorizado"] -->|"HTTP :80"| ec2["EC2 t3.micro / Amazon Linux 2023"]
    hub["Docker Hub / imagen por digest"] --> ec2
    ec2 -->|"App en contenedor / JDBC TLS VERIFY_IDENTITY :3306"| rds[("RDS MySQL 8.4.13 / subred privada")]
```

RDS conserva los datos independientemente del ciclo de vida del contenedor app.
No se publica el endpoint RDS, la IP pública de EC2 ni información personal de
los registros de prueba. El alcance y las limitaciones están en el informe de cierre.

### APE 09 — Docker Compose local

```mermaid
flowchart LR
    browser["Navegador local"] -->|"127.0.0.1:8080 → 8080"| app
    subgraph backend["Red bridge: petclinic_backend"]
        app["app: petclinic:optimized"] -->|"JDBC: mysql:3306"| mysql["mysql: MySQL 8.4.13"]
    end
    mysql -->|"/var/lib/mysql"| volume[("Volumen: petclinic_mysql_data")]
```

Solo app publica puerto, en loopback. MySQL no publica 3306 ni 33060 al host.
El healthcheck ejecuta `SELECT 1` autenticado y `depends_on` espera
`service_healthy`; la disponibilidad HTTP se comprueba aparte.

## Estructura

```text
Dockerfile.baseline                Una etapa Maven/JDK
Dockerfile                         Builder + runtime JRE
docker-compose.yml                 App/MySQL, red y volumen
deploy/aws/                        Compose de app, TLS, memoria y operación EC2/RDS
compose.validation.yml             Override opcional para pruebas aisladas
.env.example                       Ejemplos, no credenciales reales
.gitignore / .dockerignore         Exclusiones de privacidad y build
pom.xml / src/                     Aplicación original
LICENSE.txt                        Apache 2.0
scripts/                           Captura local de evidencias
docs/ape10/                        Imagen publicada, operación AWS y cierre técnico
docs/                              Informes técnicos sanitizados de APE 09
```

**No se publican evidencias crudas.** `docs/evidencias/`, `docs/evidencias-locales/`,
`contexto/`, `.env`, credenciales, logs y dumps se mantienen locales e ignorados.
Los informes conservan resultados históricos, sin enlaces a esos archivos.
Ver [preparación de publicación y privacidad](docs/publicacion.md).

## Reproducción local del APE 09 desde un clon limpio

### 1. Obtener el repositorio del laboratorio

Clonar exclusivamente la rama pública del APE 10; también conserva el laboratorio local:

```powershell
git clone --single-branch --branch ape10 https://github.com/marco-cst/pet-clinic.git
if ($LASTEXITCODE -ne 0) { throw 'No se pudo clonar.' }
Set-Location pet-clinic
```

El upstream de Spring no contiene esta adaptación. La rama `publicacion-ape09`
conserva la instantánea pública anterior. El clon no
incluye `.env`, imágenes ni datos de MySQL. No iniciar dos copias en el mismo motor
con el proyecto fijo `petclinic`, volumen existente y contraseñas diferentes.

### 2. Configuración privada

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
notepad .env
```

Reemplazar ambas contraseñas de ejemplo por valores largos, distintos y privados.
Conservar el usuario no root `petclinic`. No mostrar `.env` en capturas.
Cambiar `.env` no cambia las cuentas de un volumen MySQL ya inicializado.

### 3. Construir y ejecutar

```powershell
docker compose config --quiet
if ($LASTEXITCODE -ne 0) { throw 'Configuracion invalida.' }
docker build --platform linux/amd64 -f Dockerfile.baseline -t petclinic:baseline .
if ($LASTEXITCODE -ne 0) { throw 'Fallo baseline.' }
docker build --platform linux/amd64 -f Dockerfile -t petclinic:optimized .
if ($LASTEXITCODE -ne 0) { throw 'Fallo optimized.' }
docker compose pull mysql
if ($LASTEXITCODE -ne 0) { throw 'Fallo MySQL.' }
docker compose up -d --no-build
if ($LASTEXITCODE -ne 0) { throw 'Revisar servicios.' }
docker compose ps
```

Compose declara `build`, pero app usa `pull_policy: never`: primero se construye
su imagen y luego se reutiliza con `--no-build`. Esperar MySQL healthy y el mensaje
`Started PetClinicApplication`; abrir http://localhost:8080/.

## Dockerfiles, CMD y ENTRYPOINT

- **Baseline:** una etapa conserva Maven/JDK, fuentes y caché. Usa CMD para
  `java -jar target/spring-petclinic-4.0.0-SNAPSHOT.jar` y hereda el ENTRYPOINT
  de Maven que delega al comando.
- **Multi-stage:** mismo builder, entradas y comando Maven. El runtime recibe
  únicamente el JAR ejecutable mediante `COPY --from=builder` y, aparte, la licencia.
  No conserva Maven, compilador, fuentes ni caché; ejecuta Java sin root.
- Comando común: `mvn --batch-mode --no-transfer-progress -DskipTests clean package`.
  Las bases están fijadas por digest en los Dockerfiles.

```dockerfile
ENTRYPOINT ["java", "-jar", "/app/petclinic.jar"]
CMD ["--spring.output.ansi.enabled=never"]
```

ENTRYPOINT fija el ejecutable y CMD sus argumentos predeterminados. Los argumentos
tras la imagen reemplazan todo el CMD: `docker run petclinic:optimized --server.port=9090`
conserva el JAR y cambia sus argumentos. `--entrypoint` sustituye el ejecutable.
El formato exec permite que Java reciba señales como PID 1.

## Tamaños reales y reducción

Mediciones históricas del 26-12-2026, `linux/amd64`, usando el mismo campo `.Size`
de `docker image inspect`. Son resultados observados, no garantías para cada rebuild.

| Imagen | Bytes exactos | DISK USAGE mostrado |
|---|---:|---:|
| baseline | **1315369581** | 1.32GB |
| optimized | **392422160** | 392MB |

**Diferencia: 922947421 bytes.**
`(1315369581 - 392422160) / 1315369581 × 100 = 70,16639539 % ≈ 70,17 %`.
La reducción combina separar etapas y pasar de Maven/JDK/Ubuntu a JRE/Alpine;
no mide solo el efecto de multi-stage. En la comparación original el JAR fue
idéntico en ambas imágenes. El README también es entrada de build: sus cambios
pueden invalidar caché y alterar mediciones futuras.

```powershell
docker image inspect petclinic:baseline petclinic:optimized --format '{{.RepoTags}} {{.Size}} {{.Os}}/{{.Architecture}}'
$b = [long](docker image inspect petclinic:baseline --format '{{.Size}}')
$o = [long](docker image inspect petclinic:optimized --format '{{.Size}}')
[Math]::Round(([decimal]($b - $o) / $b * 100), 2)
```

## Variables, red y persistencia

| Variable | Función |
|---|---|
| `SPRING_PROFILES_ACTIVE=mysql` | Perfil definido en Compose; sin él la aplicación original usa H2 |
| `MYSQL_URL` | `jdbc:mysql://mysql:3306/petclinic?sslMode=REQUIRED` |
| `MYSQL_USER` | Usuario de aplicación no root |
| `MYSQL_PASS` | Contraseña app; Compose la asigna a `MYSQL_PASSWORD` del servidor |
| `MYSQL_DATABASE` | Base inicial, debe coincidir con la URL |
| `MYSQL_ROOT_PASSWORD` | Administración, no conexión de app |
| `SPRING_DOCKER_COMPOSE_ENABLED=false` | Desactiva Compose automático de Spring Boot |
| `SERVER_PORT=8080` | Puerto interno |
| `MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE=health,info` | Limita Actuator en Compose |

La red `backend` se crea como `petclinic_backend`; el volumen `mysql_data`, como
`petclinic_mysql_data`, se monta en `/var/lib/mysql`. Los scripts originales crean
siete tablas y datos de ejemplo. El volumen no sustituye un backup.
`sslMode=REQUIRED` cifra, pero no verifica la identidad del servidor.

## Verificación y operación

```powershell
docker compose ps
(Invoke-WebRequest -UseBasicParsing http://localhost:8080/).StatusCode
Invoke-RestMethod http://localhost:8080/actuator/health
docker compose logs --tail 100 app mysql
docker compose exec -T app id
docker compose exec -T app java -version
docker compose exec -T mysql mysql --version
docker network inspect petclinic_backend
docker volume inspect petclinic_mysql_data
```

Resultados verificados durante la práctica: HTTP 200, Actuator UP, MySQL healthy,
perfil mysql, tablas y conexión real con usuario no root. Para generar evidencias
**locales ignoradas** sin publicar entornos ni contraseñas:

```powershell
.\scripts\capture-phase4-evidence.ps1 -OutputDirectory docs/evidencias/verificacion
```

Nunca versionar `.env`, configuración resuelta, `inspect` con variables, logs
sin revisar ni datos personales. Los scripts enmascaran secretos conocidos, pero
la revisión manual sigue siendo necesaria.

## Prueba de persistencia

En una instalación nueva, crear una sola vez desde la UI un propietario ficticio
con apellido exacto `PersistenciaApe`. Si falta o es ambiguo, detener la prueba.
Capturar antes, ejecutar `docker compose down` **sin `-v`**, verificar que existe
el volumen, recrear con `docker compose up -d --no-build` y capturar después.
No reinsertar al propietario. Comparar ID/datos, IDs nuevos de contenedor, volumen
y UUID MySQL. Usar el [procedimiento con abortos de seguridad](docs/fase5-persistencia.md#comandos-reproducibles).

**Resultado histórico:** propietario ID **11**, todos sus datos conservados;
contenedores nuevos, mismo volumen y UUID MySQL. En un clon el ID puede variar:
debe conservarse el valor inicial. No repetir la recreación solo para una captura.

## Contenedores frente a máquinas virtuales

| Aspecto | Contenedores, en general | Máquinas virtuales, en general |
|---|---|---|
| Aislamiento | Comparten kernel, namespaces/cgroups y permisos | SO/kernel propios, frontera de hipervisor |
| Recursos | Menor sobrecarga al no tener un SO por servicio | Memoria/disco para cada SO |
| Portabilidad | OCI para SO/arquitectura compatibles | Imagen de SO y formato/hipervisor compatibles |
| Arranque | Evita arrancar un SO por aplicación | Incluye arranque del SO |
| Usos | Desarrollo, CI y servicios reproducibles | SO distintos, cargas heredadas, separación más fuerte |

**Observado, no benchmark VM:** reducción de imagen del 70,17 %, persistencia y
HTTP verificados. En una muestra local de fase 5: app 0.44 % CPU / 339.3 MiB,
mysql 1.47 % / 442.5 MiB. El arranque app con MySQL registrado en esa fase fue
de unos 13,93 s. No son mínimos, dimensionamiento ni costos AWS. No se midieron
VMs comparables ni la sobrecarga de la VM/WSL2 de Docker Desktop por separado.

## CI heredado, límites y parada segura

Los **tres workflows heredados están solo en `workflow_dispatch`**: no se ejecutan
por push o pull request. Se conservan para consulta/manual y **no forman parte de
la validación APE 09**. Sus pruebas PostgreSQL y Kind requieren adaptación antes
de usarlos. No se ejecutó ni se afirma una suite de CI aprobada.

`-DskipTests` compila pruebas pero omite toda su ejecución. Hubo builds,
Checkstyle y comprobaciones manuales HTTP/SQL/persistencia, no CRUD completo
automatizado, carga, multi-arquitectura, backup/restauración ni endurecimiento
de producción. Las cuentas de inicialización y `.env` son para laboratorio.

```powershell
docker compose stop
docker compose up -d --no-build
```

También `docker compose down` conserva el volumen. **No añadir `-v`, borrar el
volumen ni realizar limpiezas globales.** No rotar contraseñas de una instalación
inicializada simplemente editando `.env`.

## Informes, APE 10 e inteligencia artificial

Informes sanitizados: [baseline](docs/fase2-baseline.md),
[multi-stage](docs/fase3-multistage.md), [Compose](docs/fase4-compose.md),
[persistencia](docs/fase5-persistencia.md), [documentación](docs/fase6-validacion.md),
[validación aislada](docs/validacion-final.md) y [publicación](docs/publicacion.md).
Las evidencias crudas y los commits privados de trabajo de APE 09 se conservan
solo en respaldo local;
no son enlaces de descarga públicos. Los resultados no se inventaron ni se
volvieron a ejecutar durante la preparación de privacidad.

APE 10 **completó el despliegue en EC2 con RDS privado**, reutilizando la imagen
publicada en Docker Hub y TLS `VERIFY_IDENTITY`. El
[informe de cierre](docs/ape10/cierre-resultados.md) separa resultados comunicados
del despliegue, validaciones locales y pruebas no acreditadas. La publicación de
Git no implica aprobación o entrega del informe académico con capturas privadas.

Se utilizó **OpenCode con GPT-6.1 Sol Fast** para revisión, infraestructura,
documentación y ejecución local asistida. Las métricas de despliegue fueron
confirmadas por el estudiante; las pruebas simuladas se identifican como tales.
La IA no sustituye la autoría original ni la
comprensión, revisión y responsabilidad académica del estudiante.
