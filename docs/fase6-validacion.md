# Fase 6 — Documentación y validación

La documentación reúne procedencia, Apache 2.0, arquitectura, requisitos,
Dockerfiles, tamaños, variables, operación, persistencia, parada segura,
contenedores/VM, limitaciones, APE 10 y uso de IA. No se atribuye a la IA ni al
estudiante la aplicación original de Spring Projects y contribuidores.

## Validación realizada

- Se contrastaron instrucciones con Dockerfiles, Compose y `.env.example`.
- Se verificó la configuración en clon limpio con `config --quiet`, sin iniciar
  otra instancia sobre el volumen existente.
- Se analizaron sintaxis PowerShell y enlaces locales; no se instaló ni ejecutó
  un renderizador Mermaid. No se afirmó CI verde.
- El diagnóstico inicial identificó el commit upstream y requisitos resumidos en
  el README. No se inventó un informe histórico separado.
- Los builds, HTTP, SQL y persistencia descritos proceden de fases reales, no
  simulaciones. La posterior [validación aislada](validacion-final.md) cerró el
  pendiente de compilación real y arranque desde una copia limpia.

La fase documental no repitió la suite ni modificó la lógica de negocio. Los
datos crudos del equipo, commits de trabajo y evidencias permanecen en respaldo
privado; no se publican rutas, usuarios del sistema o dumps.

## CI y publicación

Maven/Gradle heredados incluyen una prueba que requiere el servicio PostgreSQL,
ausente del Compose académico. Kind utiliza sus propios manifiestos y otra imagen.
**En la rama pública los tres workflows tienen únicamente `workflow_dispatch`:**
no hay ejecución automática por push/PR y no forman parte de la validación APE 09.
Se mantienen sus jobs y el historial upstream; no se ejecutaron ni se añadieron
servicios adicionales. Requieren adaptación antes de cualquier uso manual.

La rama preparada para publicación se explica en [publicacion.md](publicacion.md).
No se cambian remotos ni se hace push durante la preparación. El informe PDF con
capturas reales y su revisión académica siguen pendientes si aún no se han entregado.

## Correspondencia con la rúbrica APE 09

Se describen evidencias técnicas, **no se asigna una nota docente**:

| Criterio | Peso | Cobertura |
|---|---:|---|
| Imagen multi-stage funcional y optimizada | 4 | Dos etapas, JRE sin herramientas/fuentes, no root y reducción observada del 70,17 %. |
| Compose, red y volumen | 3 | App/MySQL, healthcheck, puertos restringidos y persistencia ID 11 verificada. |
| Reproducibilidad | 2 | README, ejemplo de entorno, bases fijadas, scripts y build/arranque aislados; sin suite completa. |
| Contenedores/VM | 1 | Teoría diferenciada de resultados locales, sin inventar benchmark VM. |

No se publicaron imágenes ni se realizaron acciones AWS. La revisión cloud,
presupuesto, permisos y conexión RDS pertenecen al APE 10.
