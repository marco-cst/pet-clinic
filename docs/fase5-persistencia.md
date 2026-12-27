# Fase 5 — Persistencia y operación

## Precondición y alcance

Se verificó mediante SQL dentro de MySQL y búsqueda/ficha web un único propietario
preexistente con apellido **PersistenciaApe**, **ID 11**. El agente no lo creó ni
presenció su registro original. Si falta o es ambiguo, se debe detener la prueba:
no crear un sustituto para aparentar persistencia.

`scripts/capture-phase5-snapshot.ps1` solo lee Docker/HTTP/SQL y escribe evidencia
local. No ejecuta down/up ni INSERT y rechaza sobrescribir snapshots existentes.
Los archivos generados en `docs/evidencias/` están ignorados y no forman parte
de esta publicación.

## Resultado histórico, 26-12-2026

| Comprobación | Resultado después de recrear |
|---|---|
| Propietario | ID 11 conservado |
| Campos comparados | id, first_name, last_name, address, city y telephone idénticos |
| Datos en HTML | Coinciden con SQL |
| IDs de app y MySQL | Nuevos, distintos de los anteriores |
| Volumen | Mismo `petclinic_mysql_data`, fecha y rutas de montaje conservadas |
| UUID MySQL | Idéntico |
| Red | Recreada, según lo esperado |
| HTTP y salud | HTTP 200, Actuator UP, MySQL healthy |
| Conexión SQL | MySQL 8.4.13, usuario no root y sesiones del pool de app |

Se ejecutó `down` sin `-v`, se comprobó que el volumen existía **antes** de up,
y se recrearon servicios sin recompilar. No se reinsertó ni editó al propietario.
Ese registro tampoco aparece en las semillas originales. No se tocaron otros
contenedores, imágenes o volúmenes.

## Comandos reproducibles

Elegir una carpeta nueva para no sobrescribir evidencia local. El bloque completo
interrumpe temporalmente el laboratorio; un error de precondición aborta antes
de down. No ejecutarlo solo para obtener una captura:

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $run = 'docs/evidencias/fase5-repeticion'
    .\scripts\capture-phase5-snapshot.ps1 -Stage before -OutputRoot $run
    docker compose down
    if ($LASTEXITCODE -ne 0) { throw 'Down fallo.' }
    docker volume inspect petclinic_mysql_data
    if ($LASTEXITCODE -ne 0) { throw 'Volumen ausente: NO recrear ni insertar.' }
    docker compose up -d --no-build
    if ($LASTEXITCODE -ne 0) { throw 'Up fallo.' }
    .\scripts\capture-phase5-snapshot.ps1 -Stage after -OutputRoot $run
    $b = Get-Content -Raw "$run/before/snapshot.json" | ConvertFrom-Json
    $a = Get-Content -Raw "$run/after/snapshot.json" | ConvertFrom-Json
    foreach ($field in @('id','first_name','last_name','address','city','telephone')) {
        if ($b.Owner.$field -cne $a.Owner.$field) { throw "Dato distinto: $field" }
    }
    if ($b.App.Id -eq $a.App.Id -or $b.MySql.Id -eq $a.MySql.Id) { throw 'Los IDs no cambiaron.' }
    foreach ($field in @('Name','CreatedAt','Mountpoint','Source','Destination')) {
        if ($b.Volume.$field -cne $a.Volume.$field) { throw "Volumen distinto: $field" }
    }
    if ($b.MySql.ServerUuid -ne $a.MySql.ServerUuid) { throw 'UUID distinto.' }
}
```

Para observar sin recrear: `docker compose ps`, `exec -T app id`,
`exec -T app java -version`, `exec -T mysql mysql --version` y los logs de ambos.
La consulta SQL usa MYSQL_PWD dentro del contenedor, no una contraseña en argv.
Las muestras se limitan a IDs del proyecto:

```powershell
$ids = @(docker compose ps -q)
if ($ids.Count -ne 2) { throw 'Se esperan app y mysql activos.' }
docker stats --no-stream $ids
```

## Recursos y límites

| Servicio | CPU antes | Memoria antes | CPU después | Memoria después |
|---|---:|---:|---:|---:|
| app | 0.29% | 303.9 MiB | 0.44% | 339.3 MiB |
| mysql | 1.30% | 449 MiB | 1.47% | 442.5 MiB |

Son muestras históricas instantáneas de Docker Desktop, no un benchmark ni una
estimación EC2/RDS. El límite mostrado de 7.604 GiB no era reserva individual.
Se identificó en logs anteriores una excepción deliberada de `/oups`, controlador
original de demostración; no era un fallo de persistencia ni se ocultó corrigiendo
la aplicación. Persistieron avisos de CA/PID ya conocidos de MySQL.

Conclusión: persistencia verificada en el volumen, no en contenedores efímeros.
No se realizaron pruebas de carga, backup/restauración, suite completa ni AWS.
Mostrar solo datos ficticios en capturas y nunca publicar dumps o contraseñas.
