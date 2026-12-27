# Fase 3 — Imagen multi-stage

Spring PetClinic mantiene su autoría original y licencia Apache 2.0. Se usan
exactamente la base Maven/JDK 17, fuentes y comando de compilación de baseline;
las etiquetas y digests están en los Dockerfiles.

## Diseño

- `builder`: Maven 3.9.16 / JDK 17, `clean package -DskipTests` con las mismas
  opciones de batch y transferencia que baseline.
- `runtime`: Temurin JRE 17 Alpine; `COPY --from=builder` transfiere solo el JAR.
  Se conserva la licencia por separado. No se copian Maven, fuentes ni caché.
- Usuario numérico no root `10001:10001`, puerto interno 8080 y Compose automático
  de Spring Boot deshabilitado.

```dockerfile
ENTRYPOINT ["java", "-jar", "/app/petclinic.jar"]
CMD ["--spring.output.ansi.enabled=never"]
```

ENTRYPOINT define el ejecutable y CMD sus argumentos predeterminados. Los
argumentos después de la imagen reemplazan todo CMD; `--entrypoint` reemplaza el
ejecutable. Java se comprobó como PID 1. La sustitución de argumentos se verificó
sin iniciar un servicio adicional. No se fija perfil ni puerto mediante CMD.

## Tamaños y pruebas históricas

Medición del 26-12-2026, misma plataforma `linux/amd64` y métrica `.Size`:

| Imagen | Bytes | DISK USAGE | CONTENT SIZE |
|---|---:|---:|---:|
| baseline | **1315369581** | 1.32GB | 479MB |
| optimized | **392422160** | 392MB | 131MB |

`diferencia = 922947421 bytes`.
`reducción = 922947421 / 1315369581 × 100 = 70,16639539 % ≈ 70,17 %`.

La comparación incorpora separación de etapas y cambio de Maven/JDK/Ubuntu a
JRE/Alpine; no mide de forma aislada solo multi-stage. El JAR de ambas imágenes
fue idéntico byte a byte. La compilación optimizada original reutilizó caché;
no se presenta como una nueva ejecución de Maven.

Se verificó ausencia de `mvn`, `mvnw`, `javac`, `jar`, fuentes Java y caché Maven
en runtime. `/app` contenía solo JAR y licencia. Runtime observado: JRE 17.0.21.1+2.
Ambas variantes devolvieron HTTP 200 en portada y veterinarios, y salud UP con H2.

## Reproducción

```powershell
docker build --platform linux/amd64 -f Dockerfile -t petclinic:optimized .
$b = [long](docker image inspect petclinic:baseline --format '{{.Size}}')
$o = [long](docker image inspect petclinic:optimized --format '{{.Size}}')
[Math]::Round(([decimal]($b - $o) / $b * 100), 8)
docker run -d --name petclinic-optimized-h2 -p 127.0.0.1:8081:8080 -e SPRING_PROFILES_ACTIVE=default -e SPRING_DOCKER_COMPOSE_ENABLED=false -e SPRING_DATASOURCE_URL=jdbc:h2:mem:petclinic -e 'MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE=health,info' petclinic:optimized
(Invoke-WebRequest -UseBasicParsing http://localhost:8081/).StatusCode
Invoke-RestMethod http://localhost:8081/actuator/health
docker exec petclinic-optimized-h2 ls -la /app
docker exec petclinic-optimized-h2 sh -c 'command -v mvn'
$LASTEXITCODE
```

Esperar el arranque; usar nombre/puerto libres. La búsqueda de Maven debe devolver
127, esperado para una herramienta ausente. **No se ejecutó la suite**: las pruebas
se compilaron y se omitió su ejecución. No se probaron MySQL/RDS o persistencia
en esta fase. Alpine usa musl y su parche JRE difiere del JDK builder.

Evidencias crudas locales: `docs/evidencias/`, fuera de Git. Estos resultados
históricos no implican un nuevo build durante la sanitización para publicación.
