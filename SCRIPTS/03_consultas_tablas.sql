-- ImprentUS | Vistas analiticas y listados operativos fijos (RC-05).
-- Orden de ejecucion: 3 de 6.
-- Nota: se usa '2026-11-29' como fecha de referencia reproducible; sustituir por CURDATE() en produccion.

USE imprentus;

-- 1. Consultas operativas basicas

-- Muestra los datos de contacto de los clientes activos ordenados alfabeticamente por razon social.
SELECT id_cliente, razon_social, persona_contacto, telefono, correo_electronico
FROM clientes
WHERE estado = 'Activo'
ORDER BY razon_social;

-- Muestra cuantos tecnicos activos hay por especialidad, ordenados de mayor a menor cantidad.
SELECT especialidad, COUNT(*) AS num_tecnicos
FROM tecnicos
WHERE estado = 'Activo'
GROUP BY especialidad
ORDER BY num_tecnicos DESC;

-- Muestra los contratos de renting junto con el nombre del cliente y sus condiciones economicas y de vigencia.
SELECT cliente.razon_social, contrato.numero_contrato, contrato.fecha_inicio, contrato.fecha_vencimiento,
       contrato.cuota_fija_mensual, contrato.copias_incluidas, contrato.precio_copia_excedida
FROM clientes cliente
JOIN contrato_renting contrato ON contrato.id_cliente = cliente.id_cliente
ORDER BY cliente.razon_social, contrato.fecha_inicio;

-- Muestra los equipos asignados actualmente a un contrato (sin fecha de desvinculacion) junto a su cliente y fecha de asignacion.
SELECT cliente.razon_social, contrato.numero_contrato, equipo.numero_serie, equipo.marca, equipo.modelo,
       equipo.condicion, asignacion.fecha_asignacion
FROM asignacion_equipo_contrato asignacion
JOIN contrato_renting contrato   ON contrato.numero_contrato = asignacion.numero_contrato
JOIN clientes cliente            ON cliente.id_cliente       = contrato.id_cliente
JOIN equipos_impresoras equipo   ON equipo.numero_serie      = asignacion.numero_serie
WHERE asignacion.fecha_desvinculacion IS NULL
ORDER BY cliente.razon_social, equipo.numero_serie;

-- 2. Vistas de apoyo

-- Crea o reemplaza la vista con los equipos disponibles en inventario.
CREATE OR REPLACE VIEW v_inventario_disponible AS
SELECT condicion, marca, modelo, numero_serie
FROM equipos_impresoras
WHERE estado_operativo = 'Disponible';

-- Imputa cada averia al cliente que tenia asignado el equipo en fecha_apertura.
CREATE OR REPLACE VIEW v_averias_cliente AS
SELECT cliente.id_cliente, cliente.razon_social, COUNT(parte.codigo_parte) AS num_averias
FROM partes_averia parte
JOIN asignacion_equipo_contrato asignacion
  ON asignacion.numero_serie = parte.numero_serie
 AND parte.fecha_apertura >= asignacion.fecha_asignacion
 AND (asignacion.fecha_desvinculacion IS NULL OR parte.fecha_apertura <= asignacion.fecha_desvinculacion)
JOIN contrato_renting contrato ON contrato.numero_contrato = asignacion.numero_contrato
JOIN clientes cliente          ON cliente.id_cliente       = contrato.id_cliente
GROUP BY cliente.id_cliente, cliente.razon_social;

-- 3. Listados fijos requeridos (RC-05)
-- Los informes parametrizados (L-01 detalle, L-02, L-03, L-05a y L-05b) y la previsualizacion
-- de facturacion (RC-04) se implementan como procedimientos en 04_funciones_y_procedimientos.sql.

-- L-01 (resumen): Total de unidades disponibles agrupadas por condicion, marca y modelo.
SELECT condicion, marca, modelo, COUNT(*) AS unidades_disponibles
FROM v_inventario_disponible
GROUP BY condicion, marca, modelo
ORDER BY condicion, unidades_disponibles DESC;

-- L-04: Informe mensual consolidado de facturacion.
-- Muestra por periodo el numero de facturas emitidas y los totales de cuota fija, exceso variable e importe facturado.
SELECT periodo,
       COUNT(*)              AS num_facturas,
       SUM(importe_fijo)     AS total_cuotas_fijas,
       SUM(importe_variable) AS total_variable_exceso,
       SUM(importe_total)    AS total_facturado
FROM facturas_emitidas
GROUP BY periodo
ORDER BY periodo;

-- L-06: Calidad del SAT (partes atendidos, reclamaciones totales, graves y porcentaje por tecnico).
-- Muestra por tecnico el total de partes atendidos, reclamaciones recibidas, reclamaciones graves y su porcentaje.
SELECT tecnico.id_tecnico,
       tecnico.nombre_apellidos,
       COUNT(DISTINCT parte.codigo_parte) AS total_partes,
       COUNT(DISTINCT reclamacion.id_reclamacion) AS total_reclamaciones,
       SUM(CASE WHEN reclamacion.nivel_gravedad = 'Alta' THEN 1 ELSE 0 END) AS reclamaciones_graves,
       ROUND(
           CASE
               WHEN COUNT(DISTINCT parte.codigo_parte) = 0 THEN 0
               ELSE (COUNT(DISTINCT reclamacion.id_reclamacion) / COUNT(DISTINCT parte.codigo_parte)) * 100
           END, 2
       ) AS porcentaje_reclamaciones
FROM tecnicos tecnico
LEFT JOIN partes_averia parte              ON parte.id_tecnico       = tecnico.id_tecnico
LEFT JOIN reclamaciones_averia reclamacion ON reclamacion.codigo_parte = parte.codigo_parte
GROUP BY tecnico.id_tecnico, tecnico.nombre_apellidos
ORDER BY total_reclamaciones DESC, total_partes DESC;

-- L-07: Articulos en o por debajo del umbral de seguridad para reposicion de almacen.
-- Muestra los articulos con stock igual o inferior al umbral de seguridad, indicando el deficit de unidades.
SELECT codigo_articulo,
       nombre_descripcion,
       tipo,
       cantidad_stock,
       umbral_seguridad,
       (umbral_seguridad - cantidad_stock) AS deficit_unidades,
       coste_unitario
FROM consumibles_repuestos
WHERE cantidad_stock <= umbral_seguridad
ORDER BY deficit_unidades DESC, cantidad_stock ASC;

-- 4. Consultas analiticas complementarias

-- Clientes activos sin contrato vigente actualmente.
-- Muestra los clientes activos que no tienen ningun contrato vigente en la fecha de referencia.
SELECT cliente.id_cliente, cliente.razon_social, cliente.persona_contacto, cliente.telefono
FROM clientes cliente
WHERE cliente.estado = 'Activo'
  AND NOT EXISTS (
        SELECT 1
        FROM contrato_renting contrato
        WHERE contrato.id_cliente = cliente.id_cliente
          AND contrato.fecha_vencimiento >= '2026-11-29'
  );

-- Facturacion acumulada por cliente.
-- Muestra el numero de facturas y el importe total facturado acumulado de cada cliente.
SELECT cliente.razon_social,
       COUNT(factura.numero_factura)         AS num_facturas,
       IFNULL(SUM(factura.importe_total), 0) AS total_facturado
FROM clientes cliente
LEFT JOIN contrato_renting contrato ON contrato.id_cliente     = cliente.id_cliente
LEFT JOIN facturas_emitidas factura ON factura.numero_contrato = contrato.numero_contrato
GROUP BY cliente.id_cliente, cliente.razon_social
ORDER BY total_facturado DESC;

-- Cliente(s) con mayor numero historico de averias.
-- Muestra el cliente o clientes que registran el mayor numero historico de averias.
SELECT id_cliente, razon_social, num_averias
FROM v_averias_cliente
WHERE num_averias >= ALL (SELECT num_averias FROM v_averias_cliente);

-- Alertas operativas unificadas: equipos no operativos y articulos bajo umbral.
-- Muestra en un unico listado los equipos no operativos y los articulos con stock bajo o en umbral.
SELECT numero_serie AS referencia, 'Equipo no operativo' AS motivo
FROM equipos_impresoras
WHERE estado_operativo IN ('En reparacion', 'No Disponible')
UNION
SELECT codigo_articulo, 'Stock bajo'
FROM consumibles_repuestos
WHERE cantidad_stock <= umbral_seguridad
ORDER BY motivo, referencia;

-- Ultima lectura de contador registrada por cada equipo.
-- Muestra la captura mas reciente (fecha, hora y valor de contador) registrada para cada equipo.
SELECT lectura.numero_serie, lectura.fecha_hora_captura, lectura.valor_lectura
FROM lecturas_contadores lectura
WHERE lectura.fecha_hora_captura = (SELECT MAX(lectura_reciente.fecha_hora_captura)
                                    FROM lecturas_contadores lectura_reciente
                                    WHERE lectura_reciente.numero_serie = lectura.numero_serie)
ORDER BY lectura.numero_serie;