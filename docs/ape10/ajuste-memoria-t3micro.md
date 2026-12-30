# APE 10 — Consolidación y ajuste de memoria de t3.micro

## Estado y conservación

El repositorio completo se trasladó por **copia**, sin borrar el temporal ni tocar
el APE 09. Se verificaron **267 archivos / 149650998 bytes**, incluidos `.git`,
contexto, cambios pendientes y evidencias ignoradas: todos los SHA-256 y el estado
Git coincidían antes de continuar en el destino permanente. Las rutas personales
y el manifiesto completo se conservan solo en evidencias privadas.

La rama `ape10` continúa el commit público sanitizado `73a5368`; no incorpora
ninguno de los seis commits privados del APE 09. Se consolidó el trabajo previo
**antes** de cambiar memoria: `468f2b1` (informe de imagen) y `f5c60f3` (artefactos
seguros EC2/RDS). El ajuste se conserva en un tercer commit independiente.
La aplicación, Dockerfiles y Compose del APE 09 no se modifican.

## Progreso real comunicado por el usuario

**Capturas 33–37:** transferencia de artefactos y hashes SQL correctos; CLI Docker
25.0.14, Engine 25.0.18 y Compose v5.6.1 instalados, Docker activo/habilitado;
PKCS12 con tres CA raíz, modo 0444 y contraseña 0400 propiedad 10001:10001;
`petclinic` inicializada con siete tablas y 47 registros, cuenta
`petclinic_app@10.0.10.29`, cuatro permisos DML exclusivamente sobre `petclinic`,
TLS 1.3 y `TLS_AES_256_GCM_SHA384`.

No se repitieron estas operaciones, ni se volvieron a abrir sesiones AWS/SSH/SCP
desde el agente. No se recibieron ni fabricaron archivos de captura. **No volver
a ejecutar `init-db.sh`, `prepare-truststore.sh` ni sustituir `.env`, certificados,
secretos o marcadores.** `ape08_db` permanece fuera de las operaciones.

**Captura 38, datos comunicados, no medidos remotamente por el agente:**

| Recurso | Valor |
|---|---:|
| RAM total / utilizada / disponible | 913 / 251 / 500 MiB |
| Swap | 0 MiB |
| Disco EBS / libre | 8 GiB / 5.8 GiB |
| dockerd / containerd RSS | 86.2 / 43.6 MiB |
| Contenedores activos | 0 |

El umbral anterior de 768 MiB disponibles no era coherente con ese host ya
preparado. La muestra APE 09 de **339.3 MiB** es una observación puntual de Docker
Desktop, no un pico garantizado ni un benchmark de EC2.

## Decisiones y límites

| Parámetro | Decisión provisional |
|---|---|
| Swap del host | Fichero de **1 GiB** en EBS existente; root:root 0600 |
| RAM máxima del contenedor | **512 MiB** (`536870912` bytes) |
| `memswap_limit` | **768 MiB** (`805306368` bytes): suma RAM+Swap, no 768 MiB de Swap |
| Swap máxima del contenedor | **256 MiB**; se deja el resto de Swap del host para otras necesidades |
| Heap / reserva blanda | Se conservan `-Xms64m -Xmx256m` y `mem_reservation: 384m` |
| Hikari / Tomcat / tmpfs | Se conservan pool máximo 3, hilos máximo 30 y tmpfs máximo 64 MiB |
| Reintentos | `on-failure:3`, acotados para esta prueba; no reinicio automático tras reboot del host/daemon |
| Admisión RAM | `MemAvailable` **≥450 MiB** |
| Admisión Swap | `SwapTotal` **≥1023 MiB** y `SwapFree` **≥768 MiB** |

Un fichero de exactamente 1 GiB pierde al menos una página de cabecera: Linux
puede mostrar **1023 MiB** al redondear. El mínimo usable de 1023 MiB evita rechazar
erróneamente el fichero aprobado; no equivale a aprobar un fichero físico menor.
El preparador comprueba exactamente `1073741824` bytes y asignación no dispersa.

Con 450 MiB disponibles, la muestra de 339.3 MiB deja unos 110.7 MiB, pero el
límite de 512 MiB **puede superar la RAM disponible**: la Swap amortigua transitorios,
no elimina esa presión. Heap, metaspace, stacks, código, buffers, TLS y tmpfs
comparten el presupuesto. La reserva blanda no es RAM garantizada. No se aumentó
el heap ni se asignó toda la Swap a Java.

Docker Engine 25 admite `mem_limit` y el límite combinado `memswap_limit` tanto
con cgroup v1 como v2 **si el kernel lo soporta**. El preflight exige
`MemoryLimit=true` y `SwapLimit=true`, y comprueba los bytes resueltos por Compose.
En cgroup v2 se espera `memory.swap.max=268435456`; no se configura
`mem_swappiness` de contenedor, que no es portable a cgroup v2. No se cambia la
política global `vm.swappiness` del host sin mediciones.

No se amplían EC2, EBS o RDS. De 5.8 GiB libres se consumiría aproximadamente
1 GiB, quedando unos 4.8 GiB antes del pull/logs. El script exige al menos 3 GiB
libres antes de crear el fichero, dejando 2 GiB de margen; se conserva el control
de disco Docker del preflight. La capacidad facturada no aumenta, pero presión
de E/S, latencia y créditos CPU pueden afectar rendimiento/costos. No se promete
que Swap elimine OOM o haga adecuada cualquier carga en t3.micro.

Swap puede contener páginas con secretos. **0600 no cifra el fichero**: confirmar
manualmente el cifrado y la política de snapshots del EBS raíz existente antes
de habilitarla si la política del laboratorio lo exige; no inferirlo del cifrado
de RDS. Este procedimiento no cambia el volumen ni el cifrado y no consulta AWS.

## Preparador Swap seguro

[prepare-swap.sh](../../deploy/aws/prepare-swap.sh) solo prepara `/swapfile-ape10`:

- Exige root, AL2023 x86_64, ext4/xfs, espacio y utilidades del sistema.
- No reemplaza enlaces simbólicos, archivos desconocidos, tamaños/modos/propietarios
  inesperados, hardlinks ni ficheros dispersos. No reformatea un Swap existente.
- Crea el fichero exclusivo con `dd` y sincronización, etiqueta `ape10-swap`, 0600.
- Reconoce un fichero propio válido y ya activo: repetir no vuelve a escribirlo.
- Revisa conflictos/duplicados en `/etc/fstab`, se bloquea con `flock`, valida la
  copia candidata y conserva un backup antes de actualizarla atómicamente.
- Añade una sola entrada `sw,nofail`; una entrada válida existente se conserva.
  No borra entradas duplicadas ajenas ni adopta referencias ambiguas por UUID/label.
- No hace `swapoff`, resize, limpieza, parada de servicios o cambios de secretos.

Si falla la asignación, queda un fichero parcial **para revisión**, no para
reformatearlo a ciegas. Si falla la persistencia tras activar Swap, se puede
revisar y repetir el procedimiento idempotente; no borrar el fichero activo.
El backup de fstab queda bajo `/etc/fstab.ape10-before-*`; nunca publicarlo.

## Continuacion manual: captura 39

**El agente no ejecutó esta secuencia.** Usar solo después de revisar los cambios.
No retransmitir los 13 artefactos iniciales ni ejecutar bootstrap.

### 1. Windows: transferir únicamente cinco archivos

Desde el clon permanente, sustituir la ruta de clave y la IP pública actual.
No copiar la clave ni desactivar la comprobación de identidad SSH.

```powershell
$clave = '<RUTA_LOCAL_CLAVE_PEM>'
$ipPublica = '<IP_PUBLICA_ACTUAL_EC2>'
$actualizados = @('compose.aws.yml', 'preflight.sh', 'prepare-swap.sh',
    'monitor-startup.sh', 'recover-startup.sh') |
    ForEach-Object { Join-Path (Get-Location) "deploy/aws/$_" }
scp -i $clave @actualizados "ec2-user@${ipPublica}:ape10/aws/"
if ($LASTEXITCODE -ne 0) { throw 'Transferencia incompleta; detenerse.' }
```

No se transfieren `.env`, `secrets/`, `certs/`, SQL, `state/`, contexto o evidencias.

### 2. EC2: revisar y habilitar Swap, sin arrancar app

```bash
(
set -euo pipefail
cd "$HOME/ape10/aws"
for f in prepare-swap.sh preflight.sh monitor-startup.sh recover-startup.sh; do bash -n "$f"; done
sudo bash prepare-swap.sh
free -m
sudo swapon --show
sudo stat -c '%U:%G %a %s %n' /swapfile-ape10
sudo awk '$1=="/swapfile-ape10" && $0 !~ /^[[:space:]]*#/ {print}' /etc/fstab
sudo docker compose --env-file .env -f compose.aws.yml config --quiet
sudo bash preflight.sh
)
```

**Captura 39:** salida real de Swap, 0600, tamaño de 1 GiB, entrada única de fstab
y preflight con RAM/Swap disponibles y soporte de límites Docker. Si RAM sigue
por debajo de 450 MiB, Swap libre por debajo de 768 MiB, o el kernel no limita
Swap, detenerse: no quitar controles, parar otros servicios o redimensionar.
Si ya existe Swap de otra procedencia o fstab conflictivo, el preparador se detiene
para revisión. No reiniciar EC2 solo para capturar persistencia: esta se verifica
en configuración; su efecto tras un reboot queda pendiente de una ventana autorizada.

### 3. Arranque manual único y monitorización

Solo con preflight satisfactorio y decisión de iniciar esta prueba. La imagen
sigue siendo el mismo digest, sin reconstrucción ni republicación:

```bash
(
set -euo pipefail
cd "$HOME/ape10/aws"
sudo docker compose --env-file .env -f compose.aws.yml pull app
sudo docker compose --env-file .env -f compose.aws.yml up -d --no-build --pull never app
if sudo bash monitor-startup.sh; then
    echo 'Arranque inicial aceptado; falta observación prolongada y CRUD.'
else
    sudo bash recover-startup.sh
    echo 'ARRANQUE NO APROBADO: revisar evidencias antes de otro intento.' >&2
    false
fi
)
```

El monitor comprueba hasta 300 s, exige tres muestras `healthy` consecutivas,
memoria/swap real configurada, contadores Docker/cgroup y eventos OOM. Cualquier
reinicio, OOM, salida 137, estado detenido/unhealthy, timeout o margen de emergencia
insuficiente (<100 MiB RAM o <256 MiB Swap libre) rechaza la prueba. Es un control
de observación; por sí solo no detiene la app. La secuencia invoca recuperación
si falla. `on-failure:3` limita reintentos mientras se interviene.

Comprobar carga y Swap sostenidas después del arranque:

```bash
sudo docker compose --env-file .env -f compose.aws.yml ps
free -m
vmstat 1 10
curl --fail --max-time 10 http://127.0.0.1/actuator/health
sudo docker stats --no-stream $(sudo docker compose --env-file .env -f compose.aws.yml ps -q app)
```

`docker stats` no muestra toda la Swap: el monitor registra `memory.swap.current`
en cgroup v2 o la diferencia memsw−RAM en v1 cuando está disponible. Si no encuentra
el contador, lo declara, sin inventar una medición. Observar `si/so` de vmstat,
latencia y capacidad de respuesta SSH: una ráfaga de paginación puede ser transitoria,
pero intercambio continuo y latencia elevada indican que la configuración no es
sostenible. Tras el primer arranque, observar al menos 10–15 minutos, probar una
lectura/escritura ficticia y confirmar que no aumentan OOM/reinicios. Ninguna de
esas pruebas se da por ejecutada aquí.

## Recuperación sin destruir estado

[recover-startup.sh](../../deploy/aws/recover-startup.sh) valida etiquetas de
proyecto/servicio y digest antes de actuar; conserva diagnóstico privado y detiene
**solo** el contenedor app de `ape10-petclinic`, sin borrarlo. Preserva RDS, datos,
Swap, Docker Engine, otros contenedores, secretos, certificados y marcadores.

```bash
cd "$HOME/ape10/aws"
sudo bash recover-startup.sh
free -m
sudo swapon --show
```

Los registros están en `state/startup-*` y `state/recovery-*`, root-only e ignorados.
No subir logs crudos: pueden contener datos de aplicación. Revisar OOM de JVM
frente a OOM de cgroup/kernel, permisos, TLS y tiempos antes de otro intento.
Un Java OOM puede terminar con código distinto de 137 sin `OOMKilled`: reinicio
o parada también rechazan la prueba. La parada es reversible, no una pérdida de
datos, pero la app queda indisponible. No hacer `down -v`, prune, swapoff, borrar
marcadores o inicializar de nuevo. Si falla incluso con Swap limitada, reevaluar
con medidas y autorización; no aumentar heap, Swap o tamaño de EC2 automáticamente.

## Validación local y límites de la evidencia

Se valida sintaxis Bash/PowerShell, Compose resuelto (RAM 512 MiB, total 768 MiB),
controles conservados y privacidad. Las pruebas aisladas usan utilidades simuladas
para idempotencia/fstab, rechazo de estados inseguros y umbrales de memoria/Swap;
**no ejecutan swapon, mkswap, dd real, Docker de escritura o comandos remotos**.
No prueban soporte efectivo del kernel EC2 ni rendimiento de Java: preflight y
monitorización lo comprobarán manualmente. Las evidencias de copia y pruebas se
guardan únicamente en `docs/evidencias/ape10/consolidacion/`, ignorado.

Resultado local: **25 escenarios simulados aprobados** (incluyen segunda ejecución
sin reformatear/duplicar fstab, espacio insuficiente, archivos desconocidos,
permisos incorrectos, fstab inválido, umbrales RAM/Swap, falta de soporte del
kernel, rechazo de secretos inseguros o digest incorrecto, OOM/reinicio y protección
de otros proyectos durante recuperación), **7 scripts Bash** con sintaxis válida.
