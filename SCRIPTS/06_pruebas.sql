-- ImprentUS | Bateria de pruebas de funciones, procedimientos y reglas de negocio (RN-01 a RN-09).
-- Orden de ejecucion: 6 de 6 (tras 01, 02, 03, 04 y 05).
-- La seccion 1 se ejecuta completa de forma limpia. La seccion 2 contiene pruebas de rechazo
-- comentadas (incluidos los casos A, B y C del Escenario 3) para lanzar individualmente.

USE imprentus;

-- ============================================================================
-- 1. PRUEBAS DE FUNCIONES Y OPERACIONES VALIDAS (EJECUTABLE DE PRINCIPIO A FIN)
-- ============================================================================

-- 1.1 Verificacion de funciones almacenadas sobre los datos iniciales (02_poblar_BD.sql).
-- - Exceso: (6000-5000)*0.02 = 20.00 y sin exceso (4000 <= 5000) = 0.00.
-- - Copias CT-2026-001 (equipo SN-HP-48213): sep = L-0002 (18000) - L-0001 (12000) = 6000;
--   oct = L-0010 (20000) - L-0002 (18000) = 2000.
-- - Coste P-0457: 1 ud de R-TAM-220 a 45.00 EUR = 45.00.
SELECT fn_calcular_importe_exceso(6000, 5000, 0.0200) AS exceso_esperado_20,
       fn_calcular_importe_exceso(4000, 5000, 0.0200) AS exceso_esperado_0,
       fn_copias_equipo_contrato_periodo('CT-2026-001', 'SN-HP-48213', '2026-09-01') AS copias_sep_esperado_6000,
       fn_copias_contrato_periodo('CT-2026-001', '2026-09-01') AS contrato_sep_esperado_6000,
       fn_copias_contrato_periodo('CT-2026-001', '2026-10-01') AS contrato_oct_esperado_2000,
       fn_coste_materiales_parte('P-0457') AS coste_parte_esperado_45;

-- 1.2 Gestion comercial (RC-01): alta de cliente, contrato, equipo y asignacion.
-- Crea un flujo comercial completo desde cero (cliente Activo, contrato vigente y equipo Disponible).
INSERT INTO clientes (id_cliente, razon_social, direccion_fiscal, telefono, correo_electronico, persona_contacto, estado)
VALUES ('C-007', 'Taller Mecanico Nervion S.L.', 'C/ Luis Montoto 10, 41018 Sevilla', '954111222', 'taller@nervion.example', 'Pablo Ruiz', 'Activo');

INSERT INTO contrato_renting (numero_contrato, fecha_firma, fecha_inicio, fecha_vencimiento, cuota_fija_mensual, copias_incluidas, precio_copia_excedida, id_cliente)
VALUES ('CT-2026-005', '2026-11-20', '2026-11-25', '2029-11-24', 120.00, 3000, 0.0300, 'C-007');

INSERT INTO equipos_impresoras (numero_serie, marca, modelo, condicion, estado_operativo)
VALUES ('SN-XR-20455', 'Xerox', 'VersaLink C7025', 'Nuevo', 'Disponible');

-- Consulta el stock disponible de equipos nuevos (debe incluir SN-BR-11045 inicial y el nuevo SN-XR-20455).
CALL sp_consultar_stock_equipos('Nuevo', NULL);

-- Asigna SN-XR-20455 al contrato CT-2026-005 validando vigencia del contrato y disponibilidad (RN-03 / RN-05).
CALL sp_asignar_equipo_contrato('AS-0006', 'CT-2026-005', 'SN-XR-20455', '2026-11-25');

-- Comprueba que el trigger paso automaticamente el equipo a 'Asignado'.
SELECT numero_serie, estado_operativo AS estado_esperado_Asignado
FROM equipos_impresoras
WHERE numero_serie = 'SN-XR-20455';

-- 1.3 Operativa SAT (RC-03): lecturas, parte, consumo acumulado, cierre y reclamacion.
-- Registra la lectura inicial del equipo nuevo (SN-XR-20455) y la lectura de noviembre de SN-CN-55402
-- (en 02_poblar_BD.sql tenia L-0007 el 2026-10-31 con 27500; subir a 34000 cumple RN-02 y prepara el punto 1.5).
INSERT INTO lecturas_contadores (codigo_lectura, fecha_hora_captura, valor_lectura, numero_serie, id_tecnico)
VALUES ('L-0101', '2026-11-25 09:00:00', 100, 'SN-XR-20455', 'T-010'),
       ('L-0102', '2026-11-28 17:30:00', 34000, 'SN-CN-55402', 'T-012');

-- Abre el parte P-0499 con tecnico Activo (T-010) y lo pasa a 'En proceso'.
INSERT INTO partes_averia (codigo_parte, fecha_apertura, fecha_cierre, tipo_intervencion, descripcion_fallo, estado, numero_serie, id_tecnico)
VALUES ('P-0499', '2026-11-26', NULL, 'Correctiva', 'Atasco en la bandeja de entrada', 'Abierto', 'SN-XR-20455', 'T-010');

UPDATE partes_averia
   SET estado = 'En proceso'
 WHERE codigo_parte = 'P-0499';

-- Imputa dos veces el mismo repuesto (R-TAM-220, stock inicial 7 en 02_poblar_BD.sql):
-- la 1a llamada inserta el consumo (1 ud) y la 2a acumula sobre la misma fila (2 uds), descontando stock por trigger (RN-09).
CALL sp_imputar_consumo_parte('P-0499', 'R-TAM-220', 1, '2026-11-26');
CALL sp_imputar_consumo_parte('P-0499', 'R-TAM-220', 1, '2026-11-26');

-- Comprueba acumulacion (cantidad_consumida = 2) y descuento automatico en stock (7 - 2 = 5).
SELECT consumo.codigo_parte, consumo.codigo_articulo, consumo.cantidad_consumida AS cantidad_esperada_2,
       articulo.cantidad_stock AS stock_esperado_5
FROM consumo_componentes consumo
JOIN consumibles_repuestos articulo ON articulo.codigo_articulo = consumo.codigo_articulo
WHERE consumo.codigo_parte = 'P-0499';

-- Cierra el parte P-0499 informando fecha_cierre (obligatoria por CHECK ck_parte_cierre_coherente).
-- A partir de aqui el parte es inmutable (RN-07) y ya admite reclamaciones (RN-08).
UPDATE partes_averia
   SET estado = 'Cerrado',
       fecha_cierre = '2026-11-27'
 WHERE codigo_parte = 'P-0499';

-- Registra una reclamacion con fecha posterior al cierre (2026-11-28 >= 2026-11-27) y recorre sus estados
-- hasta 'Resuelta' aportando resolucion_adoptada (obligatoria por CHECK ck_reclamacion_resolucion).
INSERT INTO reclamaciones_averia (id_reclamacion, fecha_reclamacion, motivo_descripcion, estado, nivel_gravedad, resolucion_adoptada, codigo_parte)
VALUES ('RC-0016', '2026-11-28', 'El atasco reaparece', 'Pendiente', 'Media', NULL, 'P-0499');

UPDATE reclamaciones_averia
   SET estado = 'En Revision'
 WHERE id_reclamacion = 'RC-0016';

UPDATE reclamaciones_averia
   SET estado = 'Resuelta',
       resolucion_adoptada = 'Sustitucion de rodillos y calibracion de la bandeja'
 WHERE id_reclamacion = 'RC-0016';

SELECT id_reclamacion, estado, nivel_gravedad, resolucion_adoptada
FROM reclamaciones_averia
WHERE id_reclamacion = 'RC-0016';

-- 1.4 Almacen y taller (RC-02): reposicion de stock, cierre del parte de taller y paso a 'Disponible'.
-- Repone 6 uds de C-TON-205 (en 02_poblar_BD.sql tenia stock 4, bajo su umbral de seguridad 5).
CALL sp_reponer_stock('C-TON-205', 6);

-- Cierra el parte de taller P-0465 (en 02_poblar_BD.sql estaba 'En proceso' desde 2026-11-22 para SN-RC-90210).
UPDATE partes_averia
   SET estado = 'Cerrado',
       fecha_cierre = '2026-11-28'
 WHERE codigo_parte = 'P-0465';

-- Tras terminar la reparacion, devuelve manualmente SN-RC-90210 de 'En reparacion' a 'Disponible'
-- (valido porque el equipo no tiene ninguna asignacion activa).
CALL sp_actualizar_estado_equipo('SN-RC-90210', 'Disponible');

-- Verifica que el stock de C-TON-205 paso de 4 a 10 unidades.
SELECT codigo_articulo, cantidad_stock AS stock_esperado_10
FROM consumibles_repuestos
WHERE codigo_articulo = 'C-TON-205';

-- 1.5 Facturacion (RC-04 / RN-04):
-- CT-2026-003 (cuota 185.00, 6000 copias incluidas, 0.0200/exceso) tiene asignado SN-CN-55402.
-- Normaliza '2026-11-15' a '2026-11-01' y calcula 34000 (L-0102) - 27500 (L-0007) = 6500 copias
-- (500 exceso -> importe_variable 10.00, importe_total 195.00).
CALL sp_generar_factura_mensual('F-2026-0095', 'CT-2026-003', '2026-11-15');

SELECT numero_factura, periodo, importe_fijo, copias_leidas, copias_excedidas, importe_variable, importe_total
FROM facturas_emitidas
WHERE numero_factura = 'F-2026-0095';

-- 1.6 Informes parametrizados (RC-05) usando '2026-11-29' como fecha de referencia reproducible.
-- L-02: contratos que vencen en los proximos 90 dias (CT-2026-004 en 16 dias y CT-2026-003 en 52 dias).
CALL sp_informe_vencimientos_contratos(90, '2026-11-29');

-- L-03: historial de los 4 partes de averia de SN-CN-55402 (P-0459, P-0460, P-0463 y P-0464) y coste de materiales.
CALL sp_historial_averias_equipo('SN-CN-55402');

-- L-05a: contratos vigentes con alguna factura por debajo del 70% de su media (ej. CT-2026-001 en oct: 2000 vs media 4000).
CALL sp_informe_churn_consumo(0.70, '2026-11-29');

-- L-05b: clientes con 3 o mas averias en los ultimos 90 dias (ej. C-003, Bufete Juridico Andalucia, con 4 partes).
CALL sp_informe_churn_averias(90, 3, '2026-11-29');

-- 1.7 Renovacion de contrato y desvinculacion de equipo (RC-01).
-- Renueva CT-2026-004 (vencia el 2026-12-15 con cuota 310.00) ampliandolo a 2027-12-15 y cuota 320.00,
-- sin alterar sus facturas historicas ya emitidas (RI-10).
CALL sp_renovar_contrato('CT-2026-004', '2027-12-15', 320.00, 12000, 0.0180);

-- Desvincula SN-XR-20455 de AS-0006 el 2026-11-28 y lo deja 'Disponible' (tambien prepara la prueba de solape en seccion 2).
CALL sp_desvincular_equipo_contrato('AS-0006', '2026-11-28', 'Disponible');

SELECT asignacion.id_asignacion, asignacion.fecha_desvinculacion, equipo.estado_operativo AS estado_esperado_Disponible
FROM asignacion_equipo_contrato asignacion
JOIN equipos_impresoras equipo ON equipo.numero_serie = asignacion.numero_serie
WHERE asignacion.id_asignacion = 'AS-0006';

-- ============================================================================
-- 2. PRUEBAS DE RECHAZO (DESCOMENTAR Y EJECUTAR UNA A UNA PARA VALIDAR ERRORES)
-- ============================================================================

-- Caso A (Escenario 3 - RN-03): asignar equipo en estado 'En reparacion'.
-- Error esperado: RN-03: Solo se puede asignar un equipo en estado Disponible.
-- CALL sp_asignar_equipo_contrato('AS-0002', 'CT-2026-002', 'SN-LX-77120', '2026-10-15');

-- Caso B (Escenario 3 - RN-02): lectura inferior a la anterior (17500 < 18000).
-- Error esperado: RN-02: La lectura no puede ser inferior a una lectura anterior del equipo.
-- INSERT INTO lecturas_contadores (codigo_lectura, fecha_hora_captura, valor_lectura, numero_serie, id_tecnico)
-- VALUES ('L-0003', '2026-10-20 10:00:00', 17500, 'SN-HP-48213', 'T-010');

-- Caso C (Escenario 3 - RN-08): reclamacion sobre parte 'Abierto' (P-0460).
-- Error esperado: RN-08: Solo se admiten reclamaciones sobre partes en estado Cerrado.
-- INSERT INTO reclamaciones_averia (id_reclamacion, fecha_reclamacion, motivo_descripcion, estado, nivel_gravedad, resolucion_adoptada, codigo_parte)
-- VALUES ('RC-0013', '2026-10-22', 'El fallo persiste', 'Pendiente', 'Media', NULL, 'P-0460');

-- RN-01: numero de serie duplicado (PRIMARY KEY).
-- Error esperado: clave primaria duplicada (codigo 1062).
-- INSERT INTO equipos_impresoras (numero_serie, marca, modelo, condicion, estado_operativo)
-- VALUES ('SN-HP-48213', 'HP', 'LaserJet M507', 'Nuevo', 'Disponible');

-- RN-03: crear o reasignar un contrato para un cliente 'Inactivo' (C-004).
-- Error esperado: RN-03: Solo se pueden crear/asignar contratos para clientes en estado Activo.
-- INSERT INTO contrato_renting (numero_contrato, fecha_firma, fecha_inicio, fecha_vencimiento, cuota_fija_mensual, copias_incluidas, precio_copia_excedida, id_cliente)
-- VALUES ('CT-2026-999', '2026-11-28', '2026-12-01', '2027-11-30', 100.00, 2000, 0.0200, 'C-004');
-- UPDATE contrato_renting SET id_cliente = 'C-004' WHERE numero_contrato = 'CT-2026-002';

-- RN-03: tecnico 'Inactivo' (T-013) abre un parte o registra una lectura.
-- Error esperado: RN-03: Solo se pueden asignar tecnicos en estado Activo al parte / Solo los tecnicos en estado Activo pueden registrar lecturas.
-- INSERT INTO partes_averia (codigo_parte, fecha_apertura, fecha_cierre, tipo_intervencion, descripcion_fallo, estado, numero_serie, id_tecnico)
-- VALUES ('P-0900', '2026-11-28', NULL, 'Preventiva', 'Revision periodica', 'Abierto', 'SN-BR-11045', 'T-013');
-- INSERT INTO lecturas_contadores (codigo_lectura, fecha_hora_captura, valor_lectura, numero_serie, id_tecnico)
-- VALUES ('L-0900', '2026-11-28 12:00:00', 21000, 'SN-HP-48213', 'T-013');

-- RN-04: factura con cuota fija o exceso manipulados.
-- Error esperado: RN-04: Los importes o copias excedidas no coinciden con las tarifas del contrato.
-- INSERT INTO facturas_emitidas (numero_factura, periodo, importe_fijo, copias_leidas, copias_excedidas, importe_variable, importe_total, numero_contrato)
-- VALUES ('F-2026-0999', '2026-12-01', 185.00, 7000, 0, 0.00, 185.00, 'CT-2026-003');

-- RN-04 / RI-10: factura con periodo distinto del dia 1 del mes (CHECK ck_dia_facturacion_1).
-- Error esperado: violacion de restriccion ck_dia_facturacion_1.
-- INSERT INTO facturas_emitidas (numero_factura, periodo, importe_fijo, copias_leidas, copias_excedidas, importe_variable, importe_total, numero_contrato)
-- VALUES ('F-2026-0998', '2026-12-15', 185.00, 6000, 0, 0.00, 185.00, 'CT-2026-003');

-- RN-04 / RI-10: inmutabilidad historica de facturas emitidas (UPDATE y DELETE bloqueados).
-- Error esperado: RN-04: Una factura emitida es historica e inmutable y no se puede modificar/eliminar.
-- UPDATE facturas_emitidas SET importe_total = 1.00 WHERE numero_factura = 'F-2026-0091';
-- DELETE FROM facturas_emitidas WHERE numero_factura = 'F-2026-0091';

-- RN-05: segunda asignacion activa simultanea sobre SN-HP-48213.
-- Error esperado: RN-05: El equipo ya tiene una asignacion activa en otro contrato.
-- CALL sp_asignar_equipo_contrato('AS-0900', 'CT-2026-003', 'SN-HP-48213', '2026-11-28');

-- RN-05: solapamiento en el mismo dia de desvinculacion (AS-0006 se desvinculo el 2026-11-28).
-- Error esperado: RN-05: Las fechas de asignacion se solapan con otro contrato del equipo.
-- CALL sp_asignar_equipo_contrato('AS-0901', 'CT-2026-003', 'SN-XR-20455', '2026-11-28');

-- RN-06: fecha de desvinculacion anterior a la fecha de asignacion (CHECK ck_rn06_fechas_asignacion).
-- Error esperado: violacion de restriccion ck_rn06_fechas_asignacion.
-- UPDATE asignacion_equipo_contrato SET fecha_desvinculacion = '2026-08-01' WHERE id_asignacion = 'AS-0001';

-- RN-07: inmutabilidad de parte 'Cerrado' (modificar, borrar o imputar consumo a P-0457).
-- Error esperado: RN-07.
-- CALL sp_imputar_consumo_parte('P-0457', 'R-TAM-220', 1, '2026-11-01');
-- UPDATE partes_averia SET id_tecnico = 'T-011' WHERE codigo_parte = 'P-0457';
-- DELETE FROM partes_averia WHERE codigo_parte = 'P-0457';

-- RN-08: reclamacion con fecha anterior al cierre del parte (P-0463 cerro el 2026-11-04).
-- Error esperado: RN-08: La fecha de reclamacion no puede ser anterior al cierre del parte.
-- INSERT INTO reclamaciones_averia (id_reclamacion, fecha_reclamacion, motivo_descripcion, estado, nivel_gravedad, resolucion_adoptada, codigo_parte)
-- VALUES ('RC-0901', '2026-11-03', 'Reclamacion anticipada', 'Pendiente', 'Baja', NULL, 'P-0463');

-- RN-09: consumo superior al stock disponible (R-ROD-015 tiene 2 unidades).
-- Error esperado: RN-09: Stock insuficiente para consumir la cantidad indicada.
-- CALL sp_imputar_consumo_parte('P-0462', 'R-ROD-015', 5, '2026-11-25');

-- Validaciones adicionales de integridad historica en triggers:
-- Error esperado: No se permite cambiar el equipo de una asignacion; cierre la actual y cree una nueva.
-- UPDATE asignacion_equipo_contrato SET numero_serie = 'SN-BR-11045' WHERE id_asignacion = 'AS-0001';

-- Error esperado: No se puede cambiar el codigo_parte de un consumo; registre un consumo nuevo en el otro parte.
-- UPDATE consumo_componentes SET codigo_parte = 'P-0460' WHERE codigo_parte = 'P-0457' AND codigo_articulo = 'R-TAM-220';

-- Error esperado: No se puede cambiar el codigo_articulo de un consumo; registre un consumo nuevo con el otro articulo.
-- UPDATE consumo_componentes SET codigo_articulo = 'C-TON-101' WHERE codigo_parte = 'P-0457' AND codigo_articulo = 'R-TAM-220';

-- Validaciones adicionales de procedimientos y tabla:
-- Error esperado: El contrato no esta vigente en la fecha de asignacion indicada.
-- CALL sp_asignar_equipo_contrato('AS-0902', 'CT-2025-019', 'SN-BR-11045', '2026-11-28');

-- Error esperado: El periodo indicado queda fuera de la vigencia del contrato.
-- CALL sp_generar_factura_mensual('F-2026-0997', 'CT-2025-019', '2026-12-01');

-- Error esperado: No se puede cambiar el estado de un equipo con asignacion activa.
-- CALL sp_actualizar_estado_equipo('SN-HP-48213', 'Disponible');

-- Error esperado: violacion de restriccion ck_reclamacion_resolucion.
-- UPDATE reclamaciones_averia SET estado = 'Resuelta', resolucion_adoptada = NULL WHERE id_reclamacion = 'RC-0012';