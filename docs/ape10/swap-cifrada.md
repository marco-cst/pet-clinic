# APE 10 — Swap cifrada sobre el EBS raíz no cifrado

## Evaluación y alcance

**Cierre:** el usuario confirmó el despliegue AWS satisfactorio y sus resultados
de salud, persistencia y memoria; véase [cierre-resultados.md](cierre-resultados.md).
Esta guía describe la implementación y conserva los procedimientos, no pide
repetirlos. La confirmación no incluyó salidas detalladas del verificador Swap
ni una prueba tras reboot; no se declaran esas comprobaciones por inferencia.

La implementación sustituye al diseño de Swap convencional de `7f2a4e1`, que el
usuario confirma que nunca fue ejecutado.
Se mantienen t3.micro, el EBS de 8 GiB, RDS, imagen por digest y límites de app:
**512 MiB RAM / 768 MiB RAM+Swap / heap máximo 256 MiB**.

Diagnóstico inicial comunicado por el usuario, anterior al despliegue: AL2023 x86_64, kernel
`6.18.65-135.196.amzn2023.x86_64`, cryptsetup 2.6.1, device-mapper 1.02.185,
`dm_crypt` disponible/firmado, control mapper disponible, raíz XFS sobre EBS no
cifrado, unos 5.8 GiB libres, 913 MiB de RAM y unos 500 MiB disponibles, sin Swap.
No se volvieron a consultar remotamente esos datos.

La alternativa es viable con una capa adicional de operación y E/S que **necesita
verificación específica en Linux**. La salud de app y sus métricas no sustituyen
la evidencia de la cadena cifrada o del arranque. Se usa el flujo estándar loop → dm-crypt PLAIN → Swap, no un
algoritmo propio. No requiere migrar/redimensionar EBS ni instalar otra instancia.
No se promete suficiencia de memoria, ausencia de latencia o inmunidad a fallos
de kernel/disco. Si la activación falla, el preflight bloquea app; no se recurre
a Swap sin cifrar ni a retirar verificaciones.
El loop respaldado por filesystem añade caché y trabajo de E/S; no equivale a una
partición Swap dedicada. Bajo presión extrema puede haber degradación grave:
mantener los márgenes y la recuperación, no ejecutar pruebas de agotamiento de
RAM en esta instancia compartida ni declarar capacidad sostenida por simulación.

## Arquitectura, clave y datos

```text
/var/lib/ape10-encrypted-swap/backing.bin (1 GiB asignado, root:root 0600)
  → /dev/loopN (offset 0, tamaño limitado exactamente a 1 GiB)
  → /dev/mapper/ape10-swap (dm-crypt PLAIN, aes-xts-plain64, 512 bits de clave XTS)
  → mkswap y swapon SOLO sobre el mapper validado
```

La clave se lee directamente desde `/dev/random` mediante cryptsetup:
`--key-file /dev/random --keyfile-size 64`. No se almacena en variables de shell,
archivos, `.env`, argumentos con el valor, logs ni marcadores. Se especifican
modo, cifrado, tamaño, sector de 512 bytes y offset; no se depende de defaults
que puedan variar entre versiones. La clave vive en el kernel mientras existe
el mapeo. El modo PLAIN no escribe keyslots/cabeceras LUKS ni usa un PBKDF costoso.

Una activación nueva tras arranque genera una clave nueva y una nueva cabecera
Swap **dentro del dispositivo descifrado**. Repetir el preparador/verificador con
el dispositivo activo y reconocido no recrea clave ni ejecuta mkswap. No se
soporta hibernación/resume de esa Swap. No se intentan recuperar páginas de otro
arranque con la clave anterior.

Solo son persistentes el fichero de respaldo, una identidad no secreta (UUID del
filesystem, inode y tamaño), el helper y la unidad. El registro de propiedad de
loop/boot está en `/run/ape10-encrypted-swap/`, root 0700, sobre tmpfs. **No contiene
la clave.** Un fichero/mapeo desconocido, symlink, hardlink, loop de otro respaldo,
offset/tamaño distinto, otro holder o montaje causa rechazo, no adopción ni cierre.

El fichero se asigna con `dd` y fsync, no con un truncate disperso. Se exige
espacio ≥3 GiB antes de crearlo, dejando aproximadamente 2 GiB de margen. Una
creación parcial se conserva para revisar: no se sobrescribe en el reintento.
El antiguo `/swapfile-ape10`, si apareciera, provoca rechazo y no se activa.

## Persistencia y arranque sin ciclo de dependencias

[ape10-encrypted-swap.service](../../deploy/aws/ape10-encrypted-swap.service) es
una unidad oneshot **opcional**, instalada con el helper root-owned
`/usr/local/libexec/ape10-encrypted-swap` por
[prepare-swap.sh](../../deploy/aws/prepare-swap.sh).

- `After=local-fs.target systemd-modules-load.service` y
  `RequiresMountsFor=/var/lib/ape10-encrypted-swap`.
- `WantedBy=multi-user.target`: no se convierte en un `Requires` de Docker, SSH
  o del objetivo de arranque. Un fallo puede dejar estado `degraded`, no una
  dependencia obligatoria que impida llegar a la sesión normal.
- No se crea una unidad `.swap` temprana, ni se enlaza con `swap.target` o con
  el orden temprano de `cryptsetup.target`. No se escriben `crypttab`/`fstab`.
  Así se evita el ciclo típico de necesitar el filesystem antes de una Swap
  que, a su vez, se ordenaría antes de `local-fs`/`basic`.
- Activación limitada a 60 s y sin reinicio automático; también hay límite de
  parada de 60 s. La asignación inicial de 1 GiB ocurre manualmente antes de
  habilitar la unidad, no en cada boot.
- `RuntimeDirectoryPreserve=yes` conserva evidencia de propiedad si falla una
  activación/parada; `/run` se pierde al reiniciar. No se guarda material de clave.

El helper compara bytes antes de instalar; no reemplaza helper/unidad existentes
con contenido diferente. El fichero de respaldo se reconoce por identidad y
permisos antes de asociarlo a loop. La versión desplegada debe coincidir con la
revisada: preflight compara el helper instalado con el artefacto transferido.
Las consultas de Swap, loop, montajes y holders deben ejecutarse correctamente;
un error de consulta no se interpreta como ausencia de recursos. Los montajes se
enumeran y comparan por major/minor, no solo por el alias del mapper.

La topología está diseñada para no bloquear el boot; la comprobación real con
systemd/kernel EC2 sigue pendiente. No reiniciar la instancia solo para una foto.
El efecto real tras reboot debe probarse en una ventana autorizada posterior.
Los timeouts de systemd limitan los procesos en condiciones normales; no garantizan
interrumpir E/S bloqueada en el kernel. El servicio no es una dependencia crítica
del boot, pero una avería de kernel/EBS queda fuera de esa garantía operativa.

## Preflight, tamaños y monitorización

Se conservan RAM disponible ≥450 MiB, Swap usable ≥1023 MiB y Swap libre ≥768 MiB.
PLAIN no resta una cabecera de cifrado: el mapper mide exactamente 1 GiB. mkswap
reserva una página; el mínimo de 1023 MiB admite ese redondeo, pero no un respaldo
físico menor. Se comprueban tamaño loop/mapper y tamaño usable publicado por swapon.

[preflight.sh](../../deploy/aws/preflight.sh) exige unidad habilitada/activa y
helper root 0755 idéntico al revisado. `verify` confirma simultáneamente:

1. Propiedad/identidad del respaldo y registro del boot actual.
2. Loop propio, offset 0 y tamaño exacto; no una partición raíz.
3. Tipo PLAIN, cipher y longitud esperados mediante `cryptsetup status`.
4. UUID de clase `CRYPT-PLAIN`, dependencias sysfs y ausencia de otros holders.
5. Una sola Swap activa, canónica al mapper: acepta que Linux la nombre
   `/dev/dm-N`; rechaza Swap adicional convencional.

No se usa `dmsetup table`, `--showkeys` ni ninguna operación de extracción de clave.
Longitud, cipher, nombres de dispositivos y contadores **no son la clave**.
Se preservan controles de secretos/CA, endpoint inicializado, SQL desactivado,
TLS `VERIFY_IDENTITY`, puerto, disco, límites kernel/Docker y digest/plataforma.
La consulta de puerto ahora falla cerrada si `ss` no puede ejecutarse.

[monitor-startup.sh](../../deploy/aws/monitor-startup.sh) vuelve a verificar el
cifrado en cada muestra; conserva OOM/eventos/cgroup, límites y umbrales anteriores.
[recover-startup.sh](../../deploy/aws/recover-startup.sh) sigue parando únicamente
la app verificada, **sin retirar Swap**, y conserva diagnóstico adicional del
cifrado. La política `on-failure:3` y los controles de salud no se relajaron.

## Transferencia incremental — cinco archivos

**Referencia histórica del despliegue; no retransmitir ni reinstalar durante el cierre.**

No reenviar Compose (no cambió), configuración app, `.env`, secretos, certificados,
SQL, marcadores, contexto ni evidencias. Desde el clon permanente:

```powershell
$clave = '<RUTA_LOCAL_CLAVE_PEM>'
$ipPublica = '<IP_PUBLICA_ACTUAL_EC2>'
$archivos = @('prepare-swap.sh', 'ape10-encrypted-swap.service',
    'preflight.sh', 'monitor-startup.sh', 'recover-startup.sh') |
    ForEach-Object { Join-Path (Get-Location) "deploy/aws/$_" }
scp -i $clave @archivos "ec2-user@${ipPublica}:ape10/aws/"
if ($LASTEXITCODE -ne 0) { throw 'Transferencia incompleta; detenerse.' }
```

La clave SSH permanece local; no copiar su contenido ni desactivar la identidad
del servidor. El agente no ejecutó este SCP ni comandos remotos.

## Secuencia manual EC2 y evidencia sin claves

### Activar y verificar — continuación de captura 39

```bash
(
set -euo pipefail
cd "$HOME/ape10/aws"
for f in prepare-swap.sh preflight.sh monitor-startup.sh recover-startup.sh; do bash -n "$f"; done
sudo bash prepare-swap.sh
sudo systemd-analyze verify /etc/systemd/system/ape10-encrypted-swap.service
sudo systemctl is-enabled ape10-encrypted-swap.service
sudo systemctl is-active ape10-encrypted-swap.service
sudo /usr/local/libexec/ape10-encrypted-swap verify
sudo cryptsetup status ape10-swap
sudo dmsetup info -c --noheadings -o name,uuid,attr,open ape10-swap
sudo losetup --list --associated /var/lib/ape10-encrypted-swap/backing.bin --output NAME,BACK-FILE,OFFSET,SIZELIMIT,RO
sudo swapon --show=NAME,TYPE,SIZE,USED --bytes
free -m
sudo bash preflight.sh
)
```

`prepare` crea/instala/habilita la unidad y activa solo la Swap cifrada propia.
No formatea raíz, particiones, backing ni loop. Si algo falla, no continuar al
despliegue ni usar los comandos del procedimiento convencional.

Las capturas deben mostrar la cadena backing→loop→dm-crypt, cipher, tamaños,
unidad habilitada/activa, contadores y preflight, nunca claves. No volcar el
respaldo, RAM, tablas device-mapper con claves, `.env` ni logs de depuración.

### Arranque de app — solo con preflight aprobado y decisión manual

```bash
(
set -euo pipefail
cd "$HOME/ape10/aws"
sudo docker compose --env-file .env -f compose.aws.yml pull app
sudo docker compose --env-file .env -f compose.aws.yml up -d --no-build --pull never app
if sudo bash monitor-startup.sh; then
    echo 'Arranque inicial aceptado; faltan observación prolongada y CRUD.'
else
    sudo bash recover-startup.sh
    echo 'ARRANQUE NO APROBADO: Swap cifrada se conserva; revisar antes de otro intento.' >&2
    false
fi
)
```

No volver a ejecutar `init-db.sh` o `prepare-truststore.sh`. RDS, cuenta, datos,
certificados y contraseñas ya preparados no se recrean ni se transfieren.

## Recuperación y desactivación controlada

Un fallo de activación deja los recursos parciales y el registro de propiedad
para revisión; no se limpian a ciegas dispositivos desconocidos. Si cryptsetup
falló después de asociar el loop, `deactivate` puede retirar **solo** el loop
registrado si no tiene holders. Un loop sin registro, nombre mapper ocupado o
identidad discrepante requiere revisión manual, no adopción ni formateo.

Para retirar la Swap propia, primero detener solo app con recuperación. El helper
rechaza Swapoff si app está activa, no puede establecer ese estado o falta RAM
para recuperar las páginas usadas **más 256 MiB de margen**. No desactiva otros
swap/dispositivos ni cambia servicios ajenos. Swapoff puede generar E/S/latencia;
elegir un momento sin carga, sin prometer impacto cero en procesos concurrentes.

```bash
(
set -euo pipefail
cd "$HOME/ape10/aws"
sudo bash recover-startup.sh
sudo systemctl stop ape10-encrypted-swap.service
# También limpia un intento fallido cuyo ExecStop no llegó a ejecutarse.
sudo /usr/local/libexec/ape10-encrypted-swap deactivate
sudo swapon --show
free -m
# Opcional: evitar activación en próximos boots, solo después de verificar la retirada.
sudo systemctl disable ape10-encrypted-swap.service
)
```

No se borran backing, unidad o metadatos persistentes. Si una guarda falla,
**dejar Swap/mapping activos** y revisar; no cerrar mapper ni detach loop ni
usar force/swapoff global. La unidad puede quedar `failed` manteniendo Swap activa:
es una retención conservadora, no un motivo para borrar estado. Después de resolver
la causa, comprobar con `verify` y decidir entre parada segura o un único nuevo
`systemctl start`/`enable --now`; no repetir bootstrap de BD.

Durante apagado, si Docker ya no permite demostrar que app está detenida o falta
RAM, el helper no fuerza la retirada. El timeout es finito; el kernel destruye
los mapeos/clave al apagar. No se escribe la clave para recuperarla después.

## Límites de seguridad y validación

Esto protege **la confidencialidad de las páginas Swap en disco**, no cifra
integralmente EBS, archivos de secretos/credenciales, logs, dumps, RAM o RDS.
AES-XTS no proporciona autenticación de sectores ni protección frente a root
comprometido con acceso al kernel/mapper. No habilitar hibernación ni dar por
seguros snapshots/dumps de memoria. Las credenciales ya presentes en el EBS sin
cifrar siguen requiriendo su propia protección; no se migran ni modifican aquí.

Las pruebas locales separan sintaxis/configuración/orden estático de systemd de
la simulación de lifecycle, ownership, bloqueos, fallos y recuperación. No ejecutan
cryptsetup/mkswap/swapon reales, no generan ni muestran una clave real, ni prueban
un reboot systemd real. El tipo de nodo especial se simula en los fixtures Windows:
**kernel, dm-crypt/loop sobre XFS, flags cryptsetup 2.6.1, efecto tras reboot,
latencia y memoria se deben validar realmente en Linux antes de declarar éxito**.
Evidencias privadas y resultados bajo `docs/evidencias/ape10/consolidacion/`, ignorado.

Resultado local: **45 escenarios simulados aprobados**, **7 scripts Bash** con
sintaxis válida y Compose validado sin cambios de límites. Incluyen activación
nueva/idempotente, boot simulado con reapertura, rechazo de backing/mapper ajenos,
cifrado/offset/sectores/tamaños incorrectos, holders/montajes, fallos de consultas,
cryptsetup/swapon/swapoff, preflight, OOM, recuperación y guardas de desactivación.
También se validaron estáticamente la unidad, **13 bloques Bash documentados** y
**4 bloques PowerShell**; no se ejecutó `systemd-analyze` localmente en Windows.
Las verificaciones de conservación mantienen los **267 archivos** de la copia
temporal y las **165 evidencias originales** de APE 09 con sus SHA-256 intactos;
contexto, secretos y evidencias siguen excluidos del commit público.

Referencias revisadas: [cryptsetup-open 2.6.1](https://manpages.debian.org/bookworm/cryptsetup-bin/cryptsetup-open.8.en.html),
[losetup](https://man7.org/linux/man-pages/man8/losetup.8.html) y
[systemd.service](https://man7.org/linux/man-pages/man5/systemd.service.5.html).
La revisión de opciones y código upstream no sustituye ejecutar el paquete/kernel
de Amazon Linux del host.
