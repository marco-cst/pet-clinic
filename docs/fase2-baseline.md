# Fase 2 — Imagen convencional

Informe histórico sanitizado de Spring PetClinic, aplicación original de
Spring Projects y contribuidores, Apache 2.0. Fuente:
https://github.com/spring-projects/spring-petclinic.git,
commit `3be767b4d6ebde5e331302c546d31a3e6884737c`.

## Implementación

`Dockerfile.baseline` usa una sola etapa con Maven 3.9.16 / JDK 17, fijada por
digest. Copia POM, fuentes, README y licencia; ejecuta:

```text
mvn --batch-mode --no-transfer-progress -DskipTests clean package
```

El JAR esperado es `target/spring-petclinic-4.0.0-SNAPSHOT.jar`. CMD ejecuta Java
y hereda el ENTRYPOINT de Maven. Se conservan deliberadamente compilador, fuentes
y caché como línea base. **`-DskipTests` compila las pruebas pero omite toda su
ejecución**, incluidas las integraciones con Docker. No se certifica la suite.

## Resultados observados

Medición del 26-12-2026, `linux/amd64`:

| Comprobación | Resultado |
|---|---|
| Imagen | `petclinic:baseline` |
| `.Size` de inspect | **1315369581 bytes** |
| Docker DISK USAGE / CONTENT SIZE | 1.32GB / 479MB |
| Compilación | BUILD SUCCESS; 56.636 s según Maven |
| Fuentes compiladas | 30 principales y 20 de pruebas |
| Checkstyle | 0 infracciones |
| Ejecución de pruebas | Omitida |
| Runtime | Java 17.0.20.1, Spring Boot 4.2.0 |
| Prueba H2 | HTTP 200 en portada/veterinarios; Actuator UP |

La prueba usó `jdbc:h2:mem:petclinic`, perfil `default`, Compose automático
deshabilitado y Actuator limitado a health/info. La licencia dentro de la imagen
coincidió con la original. No se probó persistencia ni MySQL en esta fase.

## Reproducción, PowerShell

Requiere puerto/nombre libres; no reemplazar contenedores existentes:

```powershell
docker build --platform linux/amd64 -f Dockerfile.baseline -t petclinic:baseline .
docker image inspect petclinic:baseline --format '{{.Size}}'
docker image ls petclinic:baseline
docker run -d --name petclinic-baseline-h2 -p 127.0.0.1:8080:8080 -e SPRING_PROFILES_ACTIVE=default -e SPRING_DOCKER_COMPOSE_ENABLED=false -e SPRING_DATASOURCE_URL=jdbc:h2:mem:petclinic -e 'MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE=health,info' petclinic:baseline
docker logs --tail 100 petclinic-baseline-h2
(Invoke-WebRequest -UseBasicParsing http://localhost:8080/).StatusCode
Invoke-RestMethod http://localhost:8080/actuator/health
```

Esperar el mensaje de arranque antes de HTTP. H2 es volátil. Los avisos de ausencia
de `.git` y de esquema CycloneDX no bloquearon el build; JaCoCo no generó cobertura
al omitirse las pruebas. Los tamaños son históricos y pueden variar al reconstruir.

Los registros crudos permanecen **solo localmente**, bajo `docs/evidencias/`,
ignorados por Git. No se publican rutas del equipo, volcados ni capturas inventadas.
