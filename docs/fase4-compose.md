# Fase 4 — Docker Compose con MySQL

## Configuración implementada

`docker-compose.yml` contiene exclusivamente `app` y `mysql`, proyecto `petclinic`.
App usa `petclinic:optimized`, con build multi-stage declarado y
`pull_policy: never`; en esta fase se reutilizó con `up -d --no-build`.
MySQL es la imagen oficial 8.4 fijada por digest. El servidor y cliente confirmaron
la versión **8.4.13**; no se dedujo únicamente de la etiqueta del registro.

| Elemento | Configuración |
|---|---|
| Red | `backend`, nombre efectivo `petclinic_backend`, bridge |
| Volumen | `mysql_data`, nombre efectivo `petclinic_mysql_data` |
| Montaje | `/var/lib/mysql`, lectura/escritura |
| Publicación app | `127.0.0.1:8080:8080` |
| Publicación MySQL al host | Ninguna |
| Healthcheck | SELECT 1 autenticado por TCP |
| Dependencia | `depends_on.mysql.condition: service_healthy` |

Variables: perfil `mysql`, `MYSQL_URL`, `MYSQL_USER`, `MYSQL_PASS`, y
`SPRING_DOCKER_COMPOSE_ENABLED=false`. MySQL recibe `MYSQL_DATABASE`, `MYSQL_USER`,
`MYSQL_PASSWORD` (mismo valor de MYSQL_PASS) y `MYSQL_ROOT_PASSWORD`.
La aplicación usa **petclinic, no root**. `.env` es privado; `.env.example` solo
contiene ejemplos. Cambiar las variables no modifica cuentas ya inicializadas.

## Resultados históricos

Verificación del 26-12-2026:

- Configuración válida, servicios app y MySQL activos; MySQL healthy.
- HTTP 200 en portada y veterinarios; Actuator UP; perfil mysql en logs.
- Conexión real JDBC MySQL, versión 8.4.13 y cuenta SQL `petclinic@%`.
- Siete tablas: owners, pets, specialties, types, vet_specialties, vets y visits.
- Datos iniciales: 10 propietarios, 13 mascotas, 6 veterinarios y 4 visitas.
- Sesiones del pool identificadas desde el contenedor app, no H2.
- Volumen nombrado montado y red compartida verificados; sin prueba de recreación
  todavía en esta fase. Esa comprobación se realizó en fase 5.

La URL local exige cifrado (`sslMode=REQUIRED`), no validación de identidad.
El entrypoint inicializa base/usuario y la aplicación crea tablas/datos de ejemplo.
No se modificó el código de negocio ni la licencia Apache 2.0 de Spring PetClinic.

## Reproducción y capturas locales

En un clon limpio y motor sin otro proyecto homónimo, preparar `.env` en privado
desde el ejemplo y construir la imagen optimizada siguiendo el README:

```powershell
docker compose config --quiet
docker compose pull mysql
docker compose up -d --no-build
docker compose ps
docker compose port app 8080
(Invoke-WebRequest -UseBasicParsing http://localhost:8080/).StatusCode
Invoke-RestMethod http://localhost:8080/actuator/health
docker compose exec -T mysql mysql --version
.\scripts\capture-phase4-evidence.ps1 -OutputDirectory docs/evidencias/fase4
```

El script usa rutas relativas a su repositorio, consulta SQL como usuario no root
y genera registros **locales ignorados**. No reconstruye ni reinicia recursos.
No guardar entornos completos, `.env` ni configuración resuelta con contraseñas
en Git o capturas. Revisar siempre lo generado.

Avisos observados: CA autofirmada, permisos de ruta PID e inicialización temporal
de root sin contraseña antes de configurar cuentas. La comprobación administrativa
posterior aceptó la contraseña configurada y rechazó una vacía. No fueron fallos
del arranque ni prueba de seguridad de producción.

Los puertos `3306/tcp, 33060/tcp` visibles en ps no representan publicación al host.
No se ejecutó la suite completa, se publicaron imágenes ni se realizaron acciones
AWS. Los workflows heredados se dejaron posteriormente solo en modo manual para
la rama pública; no son prueba de validación de este laboratorio.
