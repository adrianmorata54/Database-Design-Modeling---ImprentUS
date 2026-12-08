# Base de Datos ImprentUS (MariaDB)

Implementación tecnológica del sistema integrado **CRM/ERP para ImprentUS** (Servicios Gestionados de Impresión y Reacondicionamiento basado en una empresa real) en **MariaDB**. Se inventó un nombre para mantener el anonimato de la empresa, pero todo está basado en requisitos reales. El proyecto cubre desde el análisis de requisitos, el modelo conceptual y el modelo relacional en Tercera Forma Normal (3FN) hasta la implementación completa en SQL, incluyendo vistas analíticas, funciones de cálculo, procedimientos almacenados, disparadores (*triggers*) de reglas de negocio y una batería de pruebas funcionales y de rechazo.

---

## Estructura del entregable

El proyecto se organiza de la siguiente manera:

```text
IMPRENTUS/
├── Entregable ImprentUS.pdf
├── README.md
└── SCRIPTS/
    ├── 01_crear_bd_y_tablas.sql
    ├── 02_poblar_BD.sql
    ├── 03_consultas_tablas.sql
    ├── 04_funciones_y_procedimientos.sql
    ├── 05_RN_triggers.sql
    └── 06_pruebas.sql
```

### Ubicación y descripción de cada archivo

* **`IMPRENTUS/Entregable ImprentUS.pdf`**: Memoria completa del proyecto. Recoge los entregables previos mejorados (catálogo de requisitos `RI`, `RC`, `RN`, modelo conceptual y escenarios de prueba y el modelo relacional normalizado en 3FN con su justificación.
* **`IMPRENTUS/README.md`**: Guía de estructura y orden de ejecución del sistema.
* **`IMPRENTUS/SCRIPTS/`**: Carpeta que contiene los seis scripts SQL numerados secuencialmente según su orden obligatorio de ejecución:

| Orden | Script | Función principal |
| :---: | :--- | :--- |
| **1** | `SCRIPTS/01_crear_bd_y_tablas.sql` | Crea (o reinicia) la base de datos `imprentus` y define las **11 tablas** del modelo relacional, sus claves primarias (`PRIMARY KEY`), claves alternativas (`UNIQUE`), claves foráneas (`FOREIGN KEY`) con políticas de integridad referencial y restricciones estructurales (`CHECK`), garantizando de forma nativa **RN-01**, **RN-06** y la coherencia de estados y fechas. |
| **2** | `SCRIPTS/02_poblar_BD.sql` | Realiza la **carga inicial de datos de prueba** en una transacción controlada (`START TRANSACTION` / `COMMIT`), respetando el orden de dependencia entre tablas. Incluye los datos base de los escenarios válidos, clientes y técnicos activos/inactivos, equipos en distintos estados operativos, contratos, asignaciones, facturas emitidas, lecturas, partes de avería, consumos y reclamaciones. |
| **3** | `SCRIPTS/03_consultas_tablas.sql` | Implementa las consultas operativas básicas, las **vistas de apoyo**, los **listados fijos requeridos** (`L-01` resumen, `L-04`, `L-06` y `L-07` de `RC-05`) y las consultas analíticas complementarias (clientes sin contrato vigente, facturación acumulada, históricos de averías, alertas operativas y última lectura por equipo). |
| **4** | `SCRIPTS/04_funciones_y_procedimientos.sql` | Define las **4 funciones almacenadas** y los **12 procedimientos almacenados** que cubren las operaciones de gestión comercial (`RC-01`), almacén y taller (`RC-02`), operativa técnica SAT (`RC-03`), facturación mensual (`RC-04`) e informes parametrizados (`RC-05`: `L-01` detalle, `L-02`, `L-03`, `L-05a` y `L-05b`). |
| **5** | `SCRIPTS/05_RN_triggers.sql` | Crea los **disparadores (`TRIGGER`)** que automatizan cambios de estado y hacen cumplir las reglas de negocio que requieren validación cruzada o histórica (`RN-02`, `RN-03`, `RN-04`, `RN-05`, `RN-07`, `RN-08` y `RN-09`), además de proteger la inmutabilidad histórica de facturas emitidas, partes cerrados y asignaciones/consumos ya registrados. |
| **6** | `SCRIPTS/06_pruebas.sql` | Contiene la **batería completa de pruebas** dividida en dos bloques: **Sección 1** (ejecutable de principio a fin, verifica todas las funciones, procedimientos operativos, informes y automatismos de triggers) y **Sección 2** (pruebas de rechazo comentadas, incluidos los casos A, B y C del Escenario 3 y todas las reglas `RN-01` a `RN-09`). |

---


## Orden obligatorio de ejecución

> **Advertencia importante:** Respete estrictamente el orden numerado del `01` al `06`. En particular, **`02_poblar_BD.sql` debe ejecutarse siempre antes que `05_RN_triggers.sql`**, ya que la carga inicial inserta datos históricos ya consolidados (equipos en estado `'Asignado'`, partes en estado `'Cerrado'` con sus consumos ya imputados y el stock previamente ajustado) que serían bloqueados o descontados por duplicado si los triggers estuvieran activos durante la carga inicial.


---

## Verificación de pruebas de rechazo

Para comprobar los casos de rechazo (**Sección 2** de `SCRIPTS/06_pruebas.sql`), abra dicho archivo, descomente una prueba cada vez y ejecútela para verificar que MariaDB lanza el mensaje de error esperado (`SQLSTATE '45000'` o violación de restricción `CHECK`/`PRIMARY KEY`).