# Validación final aislada del APE 09

## Créditos y alcance

Aplicación original: **Spring Projects y contribuidores de Spring PetClinic**,
**https://github.com/spring-projects/spring-petclinic.git**, Apache 2.0.
Se conservan [LICENSE.txt](../LICENSE.txt) y las cabeceras originales. Se parte de
`3be767b4d6ebde5e331302c546d31a3e6884737c`, sin modificar código de negocio.

Este informe publica el resumen sanitizado de la validación real del 26-12-2026.
Los logs crudos, rutas del equipo, identificadores transitorios y commits locales
de trabajo no se incluyen. La preparación de privacidad no volvió a ejecutar los
tests ni inventó nuevas mediciones.

## CI heredado

Maven ejecutaba `./mvnw -B verify` y Gradle `./gradlew build`. Ambos incluyen
`PostgresIntegrationTests`, que activa Compose y solicita `postgres`. El Compose
del laboratorio solo contiene app/mysql y requiere variables privadas.
Una comprobación de configuración, sin ejecutar tests, devolvió salida 1:
`no such service: postgres`.

Kind usa PostgreSQL en `k8s/` y una imagen externa distinta de la validada aquí.
Se consultó la disponibilidad de las imágenes heredadas, sin ejecutar esas pruebas.
**Para publicación se desactivaron los triggers automáticos de los tres workflows**:
solo admiten `workflow_dispatch`. No forman parte de la validación APE 09, no se
ejecutaron y sus jobs requieren adaptación antes de usarlos manualmente.

Una futura corrección que conserve tests podría usar un Compose exclusivo de CI
con PostgreSQL y `SPRING_DOCKER_COMPOSE_FILE`; no está implementada. Omitir tests
mediante `-DskipTests`/`-x test` solo validaría empaquetado, no la suite. No se
añadió ningún servicio adicional al laboratorio.

## Build y prueba funcional observados

Se clonó la instantánea final del laboratorio sin `.env` ni contexto privado,
se preparó un entorno con contraseñas nuevas y se usaron proyecto, imagen, red,
volumen y puerto distintos de la instalación original.

| Verificación | Resultado real |
|---|---|
| Build optimizado, JDK 17, linux/amd64 | BUILD SUCCESS, `--no-cache` |
| Maven | 41.924 s según log |
| Compilación | 30 fuentes principales, 20 de pruebas |
| Checkstyle | 0 infracciones |
| Ejecución de pruebas | Omitida con `-DskipTests` |
| Tamaño `.Size` | **392422160 bytes** |
| MySQL | **8.4.13**, healthy, usuario no root |
| Datos nuevos | 10 propietarios, 6 veterinarios, 0 PersistenciaApe |
| UUID del servidor | Distinto del original |
| Publicación temporal | Loopback, puerto 18080; MySQL sin publicación |
| Portada/veterinarios | HTTP 200 |
| Actuator | HTTP 200, UP |
| Arranque app | 8.225 s según log, no benchmark |

El RUN Maven se ejecutó realmente; las bases podían estar cacheadas. Los avisos
de CycloneDX, CA autofirmada e inicialización de MySQL no bloquearon el smoke test.
No se ejecutó la suite completa ni se afirmó validación de CI/Kind.

Los servicios originales conservaron sus IDs, volumen, red, UUID MySQL e imágenes.
**PersistenciaApe mantuvo ID 11 y todos sus campos**, comprobados por SQL y web.
Al terminar solo se detuvieron los servicios temporales; no se eliminaron recursos
ni se hicieron acciones AWS.

## Reproducción aislada

El override público [compose.validation.yml](../compose.validation.yml) sustituye
la lista de puertos con `!override`, evitando conservar por mezcla la publicación
original 8080. Requiere Compose compatible con esa extensión.
Preparar otra copia limpia y `.env` desde el ejemplo, con contraseñas propias.
Añadir variables no secretas, escogiendo valores nuevos y un puerto libre:

```text
VALIDATION_APP_IMAGE=petclinic:validacion-manual
VALIDATION_APP_PORT=18081
```

Definir `$clon` con la ubicación elegida y ejecutar desde el repositorio:

```powershell
$proyecto = 'petclinic-validacion-manual' # Debe ser nuevo, nunca petclinic
$imagen = 'petclinic:validacion-manual'
$override = Join-Path (Get-Location) 'compose.validation.yml'
$dc = @('compose', '--project-directory', $clon, '--env-file', "$clon/.env", '-p', $proyecto, '-f', "$clon/docker-compose.yml", '-f', $override)
docker @dc config --quiet
if ($LASTEXITCODE -ne 0) { throw 'Configuracion invalida.' }
docker build --no-cache --platform linux/amd64 -f "$clon/Dockerfile" -t $imagen $clon
if ($LASTEXITCODE -ne 0) { throw 'Build fallido.' }
try {
    docker @dc up -d --no-build
    if ($LASTEXITCODE -ne 0) { throw 'Arranque fallido.' }
    docker @dc ps
    docker @dc logs --tail 100 app mysql
    # Esperar HTTP operativo; no basta con estado Running.
    (Invoke-WebRequest -UseBasicParsing http://localhost:18081/).StatusCode
    Invoke-RestMethod http://localhost:18081/actuator/health
} finally {
    docker @dc stop
}
```

Comprobar previamente nombres/puerto libres, un único binding loopback y volumen
y red nuevos. No usar el proyecto `petclinic`, credenciales del volumen original
ni una etiqueta de imagen que se quiera conservar. Los registros que se generen
son locales e ignorados; no forman parte del clon público.

## Decisión y entrega

La validación funcional fue satisfactoria para la práctica Docker/Compose. La
rama pública conserva informes sanitizados, no volcados o enlaces a evidencias
privadas. Los workflows solo manuales no certifican tests. La publicación requiere
un repositorio personal autorizado y la entrega académica su PDF/capturas reales.
Se reconoce la asistencia de OpenCode/GPT, sin transferir la autoría original ni
sustituir la responsabilidad de revisión del estudiante.
