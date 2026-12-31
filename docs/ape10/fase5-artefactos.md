# APE 10 — Fase 5: artefactos de inicialización y despliegue

**Estado final:** despliegue EC2/RDS completado satisfactoriamente por el usuario:
HTTP **200**, Actuator **UP**, JDBC TLS `VERIFY_IDENTITY`, persistencia del
propietario **ID 11** y mascota **ID 14** tras recrear app, **11 muestras sin
reinicios ni eventos OOM** y memoria final **246,4 MiB / 512 MiB**.
La estimación oficial de AWS Pricing Calculator comunicada es **USD 41,19/mes**.
Véase el [cierre técnico](cierre-resultados.md) para procedencia y límites.

Instalación, truststore e inicialización (capturas **33–37**) y el rechazo inicial
por memoria (captura **38**) se conservan como antecedentes, no como estado actual.
Se trabaja en la rama `ape10`, basada en `73a5368`. El agente no ejecutó comandos
AWS/SSH/SCP ni SQL remoto durante el cierre, ni reconstruyó/republicó la imagen.
Los resultados remotos son **comunicados por el usuario**, no medidos mediante
una nueva conexión del agente. La publicación Git se limita a `ape10`.

Spring PetClinic conserva su autoría de Spring Projects y contribuidores,
[Apache 2.0](../../LICENSE.txt) y el historial original:
https://github.com/spring-projects/spring-petclinic.git.

## 1. Infraestructura comunicada y alcance

Según la comprobación manual del estudiante: Ohio (`us-east-2`), EC2 t3.micro de
1 GiB, Amazon Linux 2023 x86_64, IP privada `10.0.10.29`; RDS MySQL 8.4.13 privado,
sin acceso público, con 3306 limitado al grupo de seguridad EC2. El cliente
MariaDB 10.5.29 y TLS verificado ya funcionan. Docker CLI **25.0.14**, Engine
**25.0.18** y Compose **v5.6.1** están instalados; Docker está activo y habilitado.
Apache/Nginx están inactivos. No es necesario repetir la instalación.

La base `petclinic` ya fue inicializada: **7 tablas y 47 registros** originales,
con `utf8mb4`/`utf8mb4_unicode_ci`. La cuenta `petclinic_app@10.0.10.29` tiene
únicamente SELECT/INSERT/UPDATE/DELETE sobre `petclinic`. Se verificaron TLS 1.3
y `TLS_AES_256_GCM_SHA384`. El PKCS12 contiene **tres CA raíz**, modo `0444`,
y su contraseña tiene propietario `10001:10001` y modo `0400`.
`ape08_db` debe permanecer intacta. **Estos datos no se volvieron a consultar**
desde esta sesión. El endpoint real se configura en EC2, en un `.env` ignorado;
no se replica aquí. Se utiliza el bundle oficial ya descargado en
`~/ape10/certs/us-east-2-bundle.pem`.

Imagen fijada, sin build:

```text
marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e
```

El descriptor remoto se consultó nuevamente en Docker Hub: contiene el manifiesto
ejecutable `linux/amd64`
`sha256:a7e8f32d468d10c45ef4fdd81bee4900c6a9211ea9478b9d206c021163ddd827`.
El descriptor `unknown/unknown` adicional es una attestation, no otra plataforma
ejecutable. No se descargó ni modificó ninguna imagen durante esta fase.

## 2. Archivos preparados

Todos los artefactos están separados del despliegue local del APE 09:

| Archivo en `deploy/aws/` | Función |
|---|---|
| [compose.aws.yml](../../deploy/aws/compose.aws.yml) | Proyecto `ape10-petclinic`, solo app, imagen por digest, puerto 80→8080, límites y mounts de solo lectura |
| [env.example](../../deploy/aws/env.example) | Solo el endpoint como marcador; no contiene contraseñas |
| [application-aws.properties](../../deploy/aws/application-aws.properties) | Configuración externa: TLS, secretos, SQL desactivado, pool y Actuator |
| [install-docker.sh](../../deploy/aws/install-docker.sh) | Instalación manual de Docker y Compose fijado, más herramientas de preparación |
| [prepare-truststore.sh](../../deploy/aws/prepare-truststore.sh) | Construcción offline del truststore a partir del bundle oficial existente |
| [init-db.sh](../../deploy/aws/init-db.sh) | Inicialización única con precondiciones, cuenta nueva, permisos mínimos y verificación TLS |
| [preflight.sh](../../deploy/aws/preflight.sh) | Comprobaciones previas, sin iniciar app ni modificar RDS |
| [prepare-swap.sh](../../deploy/aws/prepare-swap.sh), [ape10-encrypted-swap.service](../../deploy/aws/ape10-encrypted-swap.service) | 1 GiB de Swap cifrada, clave efímera y unidad opcional; no se activa el respaldo directamente |
| [monitor-startup.sh](../../deploy/aws/monitor-startup.sh), [recover-startup.sh](../../deploy/aws/recover-startup.sh) | Monitorización limitada y parada segura únicamente de la app verificada |
| [sql/schema.sql](../../deploy/aws/sql/schema.sql), [sql/data.sql](../../deploy/aws/sql/data.sql) | Copias de los originales, únicamente normalizadas a LF |
| [sql/SHA256SUMS](../../deploy/aws/sql/SHA256SUMS) | Integridad de las dos copias antes de importar |
| [sql/verify.sql](../../deploy/aws/sql/verify.sql) | Lecturas con la cuenta app: TLS, grants y recuentos |
| `.gitattributes` / `.gitignore` | LF reproducible y exclusión de `.env`, `secrets/`, `certs/`, `state/` y logs |

En la preparación inicial no se alteraron `src/`, Dockerfiles, Compose,
`.env.example` originales, licencia ni el informe de fase 2. El cierre actualiza
los informes, no los artefactos operativos. No se copió el antiguo `user.sql`, que contiene una
contraseña de ejemplo y `GRANT ALL PRIVILEGES` inadecuados para este despliegue.

## 3. Inicialización única y cuenta de aplicación — ya completada

**No volver a ejecutar `init-db.sh`.** La descripción siguiente conserva el
procedimiento original y sus salvaguardas; no es una instrucción de repetirlo.

El inicializador solo acepta `--database=petclinic`; **no crea ni modifica otras
bases**. Antes de escribir comprueba:

- MySQL 8.4, esquema y charset/collation esperados, conexión TLS.
- Esquema sin tablas, rutinas o eventos; sin ninguna cuenta `petclinic_app` previa.
- Ausencia de marcadores de intento anterior y del secreto app.
- SHA-256 de los scripts originales.
- Políticas `sql_require_primary_key=0` y `sql_generate_invisible_primary_key=0`.
  La tabla original `vet_specialties` tiene una restricción única compuesta, pero
  no PK explícita. Si las políticas difieren, **se detiene**, sin cambiar parámetros
  globales compartidos de RDS ni alterar la estructura original.

El script utiliza `admin` únicamente para este bootstrap manual. El cliente pide
la contraseña administrativa **dos veces en la terminal EC2**, nunca en un
argumento, variable de entorno, Git o chat. Genera una contraseña app aleatoria
de 48 caracteres hexadecimales, sin mostrarla, y crea una cuenta nueva equivalente a:

```sql
-- Esquema conceptual: la contraseña NO se escribe manualmente en este ejemplo.
CREATE USER 'petclinic_app'@'10.0.10.29'
  IDENTIFIED BY '<GENERADA_LOCALMENTE_POR_EL_SCRIPT>'
  REQUIRE SSL WITH MAX_USER_CONNECTIONS 5;
GRANT SELECT, INSERT, UPDATE, DELETE ON petclinic.*
  TO 'petclinic_app'@'10.0.10.29';
```

**No ejecutar ese ejemplo SQL ni repetir el inicializador:** la cuenta ya existe.
No hay `CREATE USER IF NOT EXISTS`, `GRANT ALL`, permisos DDL de
aplicación, permisos globales o acceso concedido a `ape08_db`.

El host de la cuenta presupone el SNAT normal del bridge Docker hacia la ENI
`10.0.10.29`. Una IP diferente o cambios de red requieren revisión, no ampliar
automáticamente a `%`. Después de importar, se verifica con `petclinic_app`, no
con admin; el secreto se entrega al cliente en un archivo temporal privado,
no en argv/env. `SHOW GRANTS` no consulta hashes de autenticación.

El usuario confirmó **7 tablas y 47 filas originales**:

| Tabla | Filas |
|---|---:|
| vets | 6 |
| specialties | 3 |
| vet_specialties | 5 |
| types | 6 |
| owners | 10 |
| pets | 13 |
| visits | 4 |

Los scripts originales usan `CREATE TABLE IF NOT EXISTS` e `INSERT IGNORE`, pero
eso **no autoriza repetir semillas**. La aplicación queda con
`SPRING_SQL_INIT_MODE=never` y `spring.jpa.hibernate.ddl-auto=none`.

DDL/creación de cuenta no forman una transacción atómica. Un fallo puede dejar
un estado parcial: se conserva `state/init-petclinic.started`, el secreto y un
log root-only sanitizado, y se bloquea la repetición. No hay borrado, rollback
simulado, reinserción o reparación automática. El archivo `complete` se escribe
solo al finalizar y registra el endpoint para compararlo con la configuración.

## 4. JDBC, certificados y secretos

La URL se construye con el endpoint DNS real, no IP:

```text
jdbc:mysql://<endpoint-rds>:3306/petclinic?sslMode=VERIFY_IDENTITY&connectTimeout=10000&socketTimeout=60000&tcpKeepAlive=true
```

`prepare-truststore.sh` trabaja **sin descargar certificados**: toma el bundle
oficial existente, rechaza material de clave privada, valida certificados y
selecciona CA raíz autofirmadas válidas con `CA:TRUE`, sin importar intermedias.
Genera un PKCS12 usando `keytool` y una contraseña aleatoria, también sin newline.
El modo `--check-only` solo comprueba el bundle; no acredita por sí mismo su origen
oficial ni prueba una conexión RDS.

**El truststore real ya está preparado: no volver a ejecutar el script ni rotar
su contraseña en esta continuación.**

Montajes de app:

- `application-aws.properties` → `/run/config/application-aws.properties`, solo lectura.
- Truststore → `/run/certs/rds-truststore.p12`, solo lectura. Contiene certificados
  públicos, no claves privadas; archivo host root `0444`.
- Secretos → `/run/secrets/petclinic.app.password` y
  `/run/secrets/rds.truststore.password`, leídos mediante Spring `configtree`.

El directorio host `secrets/` es root `0700`; cada secreto es propietario numérico
`10001:10001`, modo `0400`, legible por el usuario del contenedor. Los secretos
de Compose local son archivos montados, **no un almacén cifrado**. No se confía
en `uid/gid/mode` de YAML para cambiar permisos de un secreto basado en archivo.

No hay contraseña en `.env`, `MYSQL_PASS`, `JAVA_TOOL_OPTIONS`, URL JDBC ni
variables de `docker inspect`. La configuración externa obligatoria y el import
sin `optional:` deben hacer fallar el arranque si falta un secreto; no se debe
recurrir a los valores de demostración del perfil MySQL original.

Connector/J recibe `sslMode=VERIFY_IDENTITY`, URL/tipo/contraseña del truststore
por propiedades y `fallbackToSystemTrustStore=false`. No se habilita
`allowPublicKeyRetrieval` ni se desactiva validación. La prueba exitosa del cliente
MariaDB inicial no sustituía la prueba JDBC/Java; el usuario confirmó después la
conexión real de la aplicación mediante TLS con `VERIFY_IDENTITY`.

## 5. Límites de t3.micro y resultado observado

| Parámetro | Configuración de los artefactos |
|---|---|
| Límite duro contenedor | 512 MiB (`536870912` bytes) |
| Objetivo blando `mem_reservation` | 384 MiB, no reserva garantizada |
| Memoria+swap máxima | 768 MiB: 512 MiB RAM + hasta 256 MiB Swap de contenedor |
| Swap del host | Mapper dm-crypt de 1 GiB sobre respaldo propio; ver alcance de verificación en el cierre |
| Heap JVM | `-Xms64m -Xmx256m`; salida ante OOM |
| CPU / procesos | 1 CPU de cuota; 128 PID/hilos |
| Pool Hikari | Máximo 3, mínimo idle 1; cuenta SQL limitada a 5 |
| Hilos Tomcat | Máximo 30, mínimo spare 5 |
| Temporales | tmpfs `/tmp` de hasta 64 MiB, contabilizado en el contenedor |
| Logs Docker | 2 archivos de hasta 5 MiB |

Resultado final comunicado: **246,4 MiB de 512 MiB**, con **11 muestras sin
reinicios ni eventos OOM**. Es una lectura final y una ventana observada, no un
máximo garantizado, una medición de toda la RAM del host o una prueba de carga.

El host reportó **913 MiB totales, 500 MiB disponibles y 0 Swap**: el umbral original
de 768 MiB no era viable. El heap no es toda la memoria: faltan metaspace, código,
buffers, hilos, TLS y tmpfs. Ahora se exige RAM disponible ≥450 MiB, Swap activa
correspondiente al fichero de 1 GiB (mínimo usable 1023 MiB por su cabecera), Swap
libre ≥768 MiB y soporte real de límites RAM/Swap por Docker/kernel. Además exige
verificar que toda la Swap activa sea el mapper dm-crypt propio: se confirmó el
EBS raíz sin cifrar y no se ejecutó el preparador convencional anterior.
**No es garantía de suficiencia**: el límite de 512 MiB aún puede ejercer presión
sobre 500 MiB disponibles. Se conserva heap máximo 256 MiB y se limita la Swap
de app a 256 MiB para amortiguar picos, no para sostener una carga sobredimensionada.
Los reinicios se acotan con `on-failure:3`; no se reanuda automáticamente tras
reiniciar el daemon/host. Véanse justificación, monitorización, recuperación y
continuación segura en [ajuste-memoria-t3micro.md](ajuste-memoria-t3micro.md).
La implementación vigente y su transferencia incremental están en
[swap-cifrada.md](swap-cifrada.md). Los secretos ya guardados en EBS no quedan
cifrados por esta solución.

Rootfs de solo lectura, usuario 10001, capacidades eliminadas y
`no-new-privileges`; escritura únicamente en tmpfs según los artefactos revisados.
El despliegue comunicado funciona con esa configuración, sin afirmar una auditoría
independiente de cada control en ejecución. Se comprobó offline que existe `wget` para el
healthcheck. El único Actuator habilitado/expuesto es `health`, sin detalles ni
componentes; JMX excluido. Puerto IPv4 `0.0.0.0:80` → `8080`.

No se añadió autenticación a PetClinic ni HTTPS web: es una entrega de laboratorio
con datos ficticios. Limitar 80 en el grupo de seguridad a los orígenes de prueba
autorizados; SSH 22 restringido. TLS JDBC protege app→RDS, no navegador→EC2.

## 6. Secuencia original — referencia histórica, no repetir el despliegue

**Los pasos A–E ya fueron realizados por el usuario (capturas 33–37). No repetir
la transferencia completa, instalación, generación de secretos/truststore o SQL.**
El arranque y la persistencia también fueron confirmados posteriormente; no
repetirlos para cerrar la entrega. Los procedimientos del
[ajuste de memoria](ajuste-memoria-t3micro.md#continuacion-manual-captura-39)
quedan como referencia para futuras operaciones autorizadas.
**Si falla cualquier paso, detenerse.** No ejecutar la inicialización sobre un
esquema poblado, no borrar volúmenes/tablas ni modificar `ape08_db` para resolver
errores. Las operaciones de instalación, bootstrap y arranque siguientes solo
se ejecutarán manualmente en la fase autorizada correspondiente.

### A. Crear directorios desde la sesión EC2 ya abierta

```bash
# HISTÓRICO: mkdir -p "$HOME/ape10/aws/sql"
```

### B. Transferir únicamente artefactos desde Windows

Desde la raíz del clon APE 10. Sustituir los dos marcadores; la IP privada no se
utiliza como destino público SCP. La clave permanece local: no copiar su contenido.
No desactivar la comprobación de identidad SSH del servidor.

```powershell
$clave = '<RUTA_LOCAL_A_LA_CLAVE_PEM>'
$ipPublica = '<IP_PUBLICA_ACTUAL_EC2>'
$archivos = @('compose.aws.yml', 'env.example', 'application-aws.properties',
    'install-docker.sh', 'prepare-truststore.sh', 'init-db.sh', 'preflight.sh') |
    ForEach-Object { Join-Path (Get-Location) "deploy/aws/$_" }
# HISTÓRICO, NO EJECUTAR: transferencia inicial ya completada.
# scp -i $clave @archivos "ec2-user@${ipPublica}:ape10/aws/"
# scp -i $clave deploy/aws/sql/schema.sql deploy/aws/sql/data.sql deploy/aws/sql/verify.sql deploy/aws/sql/SHA256SUMS "ec2-user@${ipPublica}:ape10/aws/sql/"
```

No se transfieren `contexto/`, evidencias, `.env`, secretos, claves, truststores
de prueba ni el repositorio privado. Los scripts se ejecutan mediante `bash`,
sin depender del bit ejecutable del checkout Windows. Se imponen finales LF.

### C. EC2: integridad e instalación, sin app

```bash
cd "$HOME/ape10/aws"
chmod 0644 application-aws.properties
sha256sum --check sql/SHA256SUMS
bash -n install-docker.sh
bash -n prepare-truststore.sh
bash -n init-db.sh
bash -n preflight.sh
# HISTÓRICO, ya instalado: sudo bash install-docker.sh
sudo docker version
sudo docker compose version
```

El instalador verifica AL2023/x86_64, instala Docker, OpenSSL, Python y Corretto 17
headless para `keytool`, reutilizando `curl-minimal` si existe. No hace upgrade
general del sistema ni agrega usuarios al grupo `docker` (equivalente a root).
Exige 2 GiB libres antes de instalar; el preflight exige 1 GiB libre para Docker.
No confundir los 20 GiB de RDS con el disco de EC2, cuyo espacio se debe comprobar.
Instala Compose **v5.6.1** globalmente desde el release oficial, verificando SHA-256
`47737f4236e6d3ccea7291995203f8f018058783b4c3a9469119811a0b5db8c0`.
Si existe otro plugin/version, se detiene en lugar de sobrescribirlo. Después
habilita/inicia Docker Engine, **no la aplicación**. La compatibilidad con la
versión que suministre `dnf` se debe confirmar en esa EC2.

### D. EC2: endpoint no secreto y truststore

```bash
cd "$HOME/ape10/aws"
# HISTÓRICO: .env y truststore ya existen; no escribirlos de nuevo.
# sudo bash prepare-truststore.sh "$HOME/ape10/certs/us-east-2-bundle.pem"
```

No usar `source .env`, copiar contraseñas allí, imprimir los secretos o importar
certificados de origen no verificado. El script no sustituye un truststore previo;
su rotación requiere un procedimiento separado.

### E. EC2: inicialización única de `petclinic`

Ya completada. La base no está vacía; no repetir, borrar marcadores ni recrear la cuenta.

```bash
cd "$HOME/ape10/aws"
# HISTÓRICO, NO EJECUTAR: sudo bash init-db.sh "$RDS_HOST" "$HOME/ape10/certs/us-east-2-bundle.pem" 10.0.10.29
```

Responder a las solicitudes de contraseña admin **solo en esa terminal**. La
cuenta app no usa admin ni su contraseña. No añadir `--force`, repetir el script,
ejecutar el ejemplo SQL o capturar la SQL temporal. Si se detectan políticas PK
incompatibles, cuenta preexistente o importación parcial, detenerse y revisar;
no modificar parámetros globales del RDS compartido.

### F. EC2: preflight sin despliegue

```bash
cd "$HOME/ape10/aws"
sudo bash preflight.sh
```

Comprueba permisos, marcadores, puerto 80 libre, memoria disponible, Compose,
coincidencia del endpoint inicializado y descriptor/plataforma de la imagen.
No abre conexiones SQL, no hace pull ni crea contenedores. Un fallo no se debe
resolver suprimiendo verificaciones o mostrando contraseñas.

### G. Descarga y arranque — referencia del procedimiento completado

**El usuario confirmó el despliegue; no repetirlo automáticamente.** Esta secuencia
simple fue sustituida por el arranque monitorizado y con recuperación del
[ajuste de memoria](ajuste-memoria-t3micro.md#continuacion-manual-captura-39).

```bash
cd "$HOME/ape10/aws"
# No arrancar sin Swap/preflight/monitorización del procedimiento actualizado.
# sudo docker compose --env-file .env -f compose.aws.yml pull app
# sudo docker compose --env-file .env -f compose.aws.yml up -d --no-build --pull never app
sudo docker compose --env-file .env -f compose.aws.yml ps
sudo docker compose --env-file .env -f compose.aws.yml logs --tail 80 app
curl --fail http://127.0.0.1/actuator/health
sudo docker stats --no-stream $(sudo docker compose --env-file .env -f compose.aws.yml ps -q app)
```

No combinar este YAML con `docker-compose.yml` del APE 09. No usar `build`, MySQL
local, usuario admin, etiqueta `latest`, `down -v`, prune ni operaciones sobre
otros proyectos. Una respuesta HTTP y el healthcheck no sustituyen la prueba
posterior de lectura/escritura y persistencia sobre RDS.

## 7. Validaciones locales reales y límites

| Comprobación | Resultado |
|---|---|
| Git | `ape10` descendiente de `73a5368`; aplicación, licencia y artefactos intactos durante el cierre; informes actualizados |
| SQL | Dos copias idénticas salvo LF; hashes correctos; 7 tablas y 47 semillas originales |
| Bash | Sintaxis válida de 7 scripts; 45 escenarios simulados de Swap cifrada/preflight/monitorización/recuperación aprobados; los 25 anteriores corresponden al diseño histórico |
| Compose | `config --quiet` y JSON válidos usando hostname de prueba `.invalid`; solo app, sin build/MySQL |
| Secretos | No presentes en entorno; mounts/targets y exclusiones comprobados; ningún secreto real creado localmente |
| Imagen remota | Descriptor OCI y manifiesto `linux/amd64` comprobados en Docker Hub, sin pull |
| Instalación Compose | Checksum del asset contrastado con el release oficial v5.6.1 |
| Certificados offline | `--check-only` acepta una CA pública de prueba y rechaza un bundle inválido |
| Java | Importación/lectura PKCS12 con Java 17 y `-storepass:file` correctas, usando contraseña ficticia de validación |

La CA de prueba procede de la base pública de la imagen ya auditada, **no del
bundle real de RDS en EC2**. No se demuestra con ella el TLS JDBC real ni se
transfiere a EC2. No se ejecutó SQL contra ningún servidor ni se validó su sintaxis
con un parser MySQL en vivo. Las comprobaciones YAML/Bash/estáticas no garantizan
grants, permisos bind de Linux, arranque Spring ni memoria suficientes en EC2.

Evidencias privadas: `docs/evidencias/ape10/fase5/`, ignoradas. Incluyen resumen,
Compose resuelto con datos ficticios, descriptor y comprobación offline PKCS12.
No se publican rutas personales, `.env` reales, logs crudos o material secreto.

## 8. Capturas para el informe

**Referencia de comprobaciones locales, no nuevas pruebas remotas:**

```powershell
git status --short --branch
git diff --stat -- src Dockerfile Dockerfile.baseline docker-compose.yml
docker compose --env-file deploy/aws/env.example -f deploy/aws/compose.aws.yml config --quiet
docker buildx imagetools inspect marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e
git check-ignore -v -- deploy/aws/.env deploy/aws/secrets/petclinic.app.password deploy/aws/certs/rds-truststore.p12 docs/evidencias/ape10/fase5/validation-report.json
$r = Get-Content -Raw docs/evidencias/ape10/consolidacion/memory-validation.json | ConvertFrom-Json
$r | Select-Object BashScriptsSyntaxValidated, SimulationCasesPassed, Compose512MiBRam768MiBCombinedValidated, ActualKernelSwapChanged, ActualDockerResourcesChanged, RemoteCommandsExecuted | Format-List
```

**Ya documentado por el usuario:** capturas 33–37 (herramientas, truststore, SQL y
TLS), captura 38 (memoria insuficiente), y resultados finales de salud, persistencia
y monitorización resumidos en el [cierre](cierre-resultados.md). No se asignan
números de captura a resultados cuya numeración final no fue comunicada ni se
repiten operaciones para fabricar evidencia.
Describir qué se comprobó y cuándo, separando resultados comunicados, validación
local y pruebas futuras. No mostrar archivos de secretos, SQL temporal, hashes
de autenticación, configuración Docker completa o credenciales. Revisar cualquier
log antes de incorporarlo a la entrega; no se fabricaron capturas.
