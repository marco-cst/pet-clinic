# APE 10 — Cierre técnico y resultados reales

## Alcance y procedencia

**Despliegue AWS completado satisfactoriamente**, según la confirmación final del
estudiante. Este informe consolida los resultados comunicados; el agente no abrió
sesiones SSH, consultó RDS ni repitió operaciones de infraestructura para publicarlo.
No se inventan capturas, intervalos de muestreo ni métricas no suministradas.

Se conserva la aplicación original de **Spring Projects y sus contribuidores**,
[Spring PetClinic](https://github.com/spring-projects/spring-petclinic.git), bajo
[Apache 2.0](../../LICENSE.txt). El laboratorio añade despliegue y documentación,
no reivindica la autoría de la aplicación ni altera su lógica de negocio.

## Arquitectura desplegada

- **EC2 t3.micro con Amazon Linux 2023**, arquitectura x86_64.
- **Amazon RDS MySQL 8.4.13 en subred privada**; no se ejecuta un segundo MySQL
  dentro de Compose AWS. Los datos se mantienen en RDS, fuera del contenedor app.
- Imagen pública existente
  [`marcocst/petclinic:ape09-optimized-amd64-v1`](https://hub.docker.com/r/marcocst/petclinic/tags?name=ape09-optimized-amd64-v1),
  reutilizada sin reconstruirla durante este cierre.
- Compose fija la referencia inmutable
  `marcocst/petclinic@sha256:d3bc1f05cef212483a71e0f2a70f21c414ab0e4d631a2bbef3a722e4e174c18e`.
- **JDBC mediante TLS con `sslMode=VERIFY_IDENTITY`**, usando el DNS de RDS y
  truststore de CA. No se deshabilita la validación del certificado/hostname.
- Acceso web de laboratorio mediante **HTTP** al puerto 80 de EC2; TLS JDBC no
  convierte ese acceso en HTTPS ni añade autenticación de usuarios.

Los [artefactos de despliegue](fase5-artefactos.md) separan configuración,
certificados públicos y secretos. `.env`, contraseñas, PEM, truststores, marcadores,
logs y evidencias crudas no se incluyen en Git. No se publican endpoints de la
instancia/base, rutas personales ni datos personales de los registros de prueba.

## Resultados reales confirmados

| Prueba | Resultado comunicado |
|---|---|
| Acceso a la aplicación | **HTTP 200** |
| Salud de Spring Boot | Actuator **UP** |
| Conexión de aplicación a RDS | JDBC/TLS con **`VERIFY_IDENTITY`** |
| Persistencia tras recrear el contenedor app | Propietario **ID 11** y mascota **ID 14** conservados |
| Monitorización | **11 muestras**, sin reinicios ni eventos OOM observados |
| Memoria final del contenedor | **246,4 MiB / 512 MiB** |
| Estimación oficial de AWS Pricing Calculator | **USD 41,19 mensuales** |

La prueba de persistencia verifica esos registros tras la recreación del contenedor;
no requiere reinsertarlos ni volver a inicializar la base. No equivale a probar
backup/restauración, failover o reinicio completo de EC2/RDS.

Las 11 muestras acreditan la ventana observada, **no una prueba de carga ni ausencia
de OOM futura**. Los 246,4 MiB son la lectura final suministrada: no el máximo de
arranque, consumo total del host o una reserva de RAM garantizada. No se infiere
la duración o frecuencia de la monitorización, ni se atribuyen las 11 muestras
automáticamente al monitor corto de arranque incluido en el repositorio.

## Presupuesto de memoria y Swap

Se mantienen los límites revisados de los artefactos, sin modificar infraestructura:

| Parámetro | Configuración |
|---|---|
| RAM máxima de app | **512 MiB** |
| RAM+Swap máxima de app | **768 MiB**; hasta 256 MiB de Swap para app |
| Heap JVM | `-Xms64m -Xmx256m` |
| Reserva blanda de Compose | 384 MiB; no reserva física garantizada |
| Swap definida para el host | **1 GiB cifrado**, respaldo → loop → dm-crypt PLAIN |

El [ajuste de memoria](ajuste-memoria-t3micro.md) conserva el diagnóstico inicial
y las guardas de admisión. La [Swap cifrada](swap-cifrada.md) usa clave efímera y
una unidad systemd opcional. No se aportaron en esta confirmación las salidas
detalladas del verificador de la cadena Swap ni una prueba tras reboot: **no se
declaran nuevas verificaciones de kernel/arranque por inferencia**.

Swap cifrada no cifra integralmente el EBS raíz ni los secretos ya almacenados
en él. Los márgenes, controles de propiedad y recuperación siguen siendo necesarios;
no se desactivan por haber obtenido una muestra de memoria favorable.

## Estimación económica

El estudiante confirmó una estimación de **USD 41,19 al mes** obtenida mediante
la herramienta oficial [AWS Pricing Calculator](https://calculator.aws/).
Se registra el total proporcionado, sin inventar un desglose por servicio ni un
enlace compartido de cálculo que no fue suministrado.

**Es una estimación, no una factura ni una garantía de coste.** La utilización,
almacenamiento, transferencias, región, impuestos y posibles descuentos pueden
afectar el importe real. No se presupone gratuidad ni se modifican recursos para
ajustarlos al cálculo durante la publicación.

## Validación local y límites

La preparación previa registró **45 escenarios simulados** de Swap cifrada,
preflight, monitorización y recuperación aprobados; no son ejecuciones reales
del kernel EC2. Para el cierre se revisan de nuevo sintaxis/configuración,
integridad de artefactos, enlaces, licencia y privacidad de archivos e historial.

La revisión de cierre aprobó la sintaxis de **7 scripts Bash**, la configuración
Compose, los hashes de las copias SQL, **62 enlaces/anclas locales**, **13 bloques
Bash** y **17 bloques PowerShell** de documentación, estos últimos sin ejecutar
sus comandos. Los workflows permanecen exclusivamente manuales.
El escaneo del historial alcanzable incluyó blobs, mensajes de commit y contenido
de archivos JAR/ZIP: sin hallazgos privados pendientes. Las coincidencias de
ejemplos públicos y expresiones JavaScript heredadas se revisaron como tales;
no se confunden con credenciales reales del laboratorio. Apache 2.0 y la atribución
se conservan, y los artefactos de despliegue no cambian.

No se afirma haber ejecutado CI automático, pruebas de carga, pentesting,
backup/restauración, alta disponibilidad, reboot de EC2 o HTTPS web. Tampoco se
repiten `init-db.sh`, `prepare-truststore.sh`, recreaciones o apagados para obtener
evidencias adicionales. Las evidencias privadas permanecen locales e ignoradas.

## Publicación y operación posterior

La rama de entrega es [`ape10`](https://github.com/marco-cst/pet-clinic/tree/ape10).
Se publica mediante un refspec explícito, sin force push, tags ni cambios a
`main` o `publicacion-ape09`; véase [publicación y privacidad](../publicacion.md).
El cierre modifica documentación, no los artefactos operativos, la imagen o AWS.

Los procedimientos anteriores se conservan como referencia, **no como instrucciones
para repetir un despliegue ya completado**. Antes de cualquier operación futura,
revisar el estado real y autorizarla separadamente. No borrar datos, marcadores,
secretos o certificados; no usar `down -v`, limpiezas globales o inicialización
de base como método de recuperación.
