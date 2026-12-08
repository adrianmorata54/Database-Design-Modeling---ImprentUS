-- ImprentUS | Funciones de calculo y procedimientos almacenados (RC-01 a RC-05).
-- Orden de ejecucion: 4 de 6.

USE imprentus;

DELIMITER //

-- ============================================================================
-- 1. FUNCIONES ALMACENADAS
-- ============================================================================

-- Calcula el importe variable por exceso de copias aplicando RN-04.
DROP FUNCTION IF EXISTS fn_calcular_importe_exceso //
CREATE FUNCTION fn_calcular_importe_exceso(
    p_copias_leidas INT,
    p_copias_incluidas INT,
    p_precio_copia_excedida DECIMAL(6,4)
) RETURNS DECIMAL(10,2)
BEGIN
    IF p_copias_leidas > p_copias_incluidas THEN
        RETURN ROUND((p_copias_leidas - p_copias_incluidas) * p_precio_copia_excedida, 2);
    ELSE
        RETURN 0.00;
    END IF;
END //

-- Devuelve las copias consumidas por un equipo en el mes de p_periodo dentro de su asignacion
-- al contrato indicado. Restringe la lectura previa a >= fecha_asignacion para no facturar
-- copias de un cliente anterior tras reasignar un equipo reacondicionado.
DROP FUNCTION IF EXISTS fn_copias_equipo_contrato_periodo //
CREATE FUNCTION fn_copias_equipo_contrato_periodo(
    p_numero_contrato VARCHAR(20),
    p_numero_serie VARCHAR(30),
    p_periodo DATE
) RETURNS INT
BEGIN
    DECLARE v_inicio_mes DATE;
    DECLARE v_fin_mes DATE;
    DECLARE v_fecha_asignacion DATE DEFAULT NULL;
    DECLARE v_fecha_desvinculacion DATE DEFAULT NULL;
    DECLARE v_lectura_actual INT DEFAULT NULL;
    DECLARE v_lectura_anterior INT DEFAULT NULL;

    SET v_inicio_mes = DATE(CONCAT(YEAR(p_periodo), '-', LPAD(MONTH(p_periodo), 2, '0'), '-01'));
    SET v_fin_mes    = DATE_SUB(DATE_ADD(v_inicio_mes, INTERVAL 1 MONTH), INTERVAL 1 DAY);

    SELECT fecha_asignacion, IFNULL(fecha_desvinculacion, '9999-12-31')
      INTO v_fecha_asignacion, v_fecha_desvinculacion
      FROM asignacion_equipo_contrato
     WHERE numero_contrato = p_numero_contrato
       AND numero_serie = p_numero_serie
       AND fecha_asignacion <= v_fin_mes
       AND IFNULL(fecha_desvinculacion, '9999-12-31') >= v_inicio_mes
     ORDER BY fecha_asignacion DESC
     LIMIT 1;

    IF v_fecha_asignacion IS NULL THEN
        RETURN 0;
    END IF;

    SELECT MAX(valor_lectura)
      INTO v_lectura_actual
      FROM lecturas_contadores
     WHERE numero_serie = p_numero_serie
       AND DATE(fecha_hora_captura) BETWEEN v_inicio_mes AND v_fin_mes
       AND DATE(fecha_hora_captura) BETWEEN v_fecha_asignacion AND v_fecha_desvinculacion;

    IF v_lectura_actual IS NULL THEN
        RETURN 0;
    END IF;

    SELECT MAX(valor_lectura)
      INTO v_lectura_anterior
      FROM lecturas_contadores
     WHERE numero_serie = p_numero_serie
       AND DATE(fecha_hora_captura) >= v_fecha_asignacion
       AND DATE(fecha_hora_captura) < v_inicio_mes;

    IF v_lectura_anterior IS NULL THEN
        SELECT MIN(valor_lectura)
          INTO v_lectura_anterior
          FROM lecturas_contadores
         WHERE numero_serie = p_numero_serie
           AND DATE(fecha_hora_captura) BETWEEN v_inicio_mes AND v_fin_mes
           AND DATE(fecha_hora_captura) BETWEEN v_fecha_asignacion AND v_fecha_desvinculacion;
    END IF;

    IF v_lectura_actual > IFNULL(v_lectura_anterior, v_lectura_actual) THEN
        RETURN v_lectura_actual - v_lectura_anterior;
    ELSE
        RETURN 0;
    END IF;
END //

-- Suma mediante cursor las copias de todos los equipos asignados a un contrato en p_periodo.
DROP FUNCTION IF EXISTS fn_copias_contrato_periodo //
CREATE FUNCTION fn_copias_contrato_periodo(
    p_numero_contrato VARCHAR(20),
    p_periodo DATE
) RETURNS INT
BEGIN
    DECLARE v_fin_cursor INT DEFAULT 0;
    DECLARE v_serie_equipo VARCHAR(30);
    DECLARE v_total_copias INT DEFAULT 0;
    DECLARE v_inicio_mes DATE;
    DECLARE v_fin_mes DATE;

    DECLARE cur_equipos CURSOR FOR
        SELECT DISTINCT numero_serie
          FROM asignacion_equipo_contrato
         WHERE numero_contrato = p_numero_contrato
           AND fecha_asignacion <= v_fin_mes
           AND (fecha_desvinculacion IS NULL OR fecha_desvinculacion >= v_inicio_mes);

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_fin_cursor = 1;

    SET v_inicio_mes = DATE(CONCAT(YEAR(p_periodo), '-', LPAD(MONTH(p_periodo), 2, '0'), '-01'));
    SET v_fin_mes    = DATE_SUB(DATE_ADD(v_inicio_mes, INTERVAL 1 MONTH), INTERVAL 1 DAY);

    OPEN cur_equipos;
    bucle_equipos: LOOP
        FETCH cur_equipos INTO v_serie_equipo;
        IF v_fin_cursor = 1 THEN
            LEAVE bucle_equipos;
        END IF;
        SET v_total_copias = v_total_copias
                           + fn_copias_equipo_contrato_periodo(p_numero_contrato, v_serie_equipo, v_inicio_mes);
    END LOOP;
    CLOSE cur_equipos;

    RETURN v_total_copias;
END //

-- Calcula el coste total de repuestos y consumibles imputados a un parte de averia.
DROP FUNCTION IF EXISTS fn_coste_materiales_parte //
CREATE FUNCTION fn_coste_materiales_parte(
    p_codigo_parte VARCHAR(20)
) RETURNS DECIMAL(10,2)
BEGIN
    DECLARE v_coste_total DECIMAL(10,2) DEFAULT 0.00;

    SELECT IFNULL(SUM(consumo.cantidad_consumida * articulo.coste_unitario), 0.00)
      INTO v_coste_total
      FROM consumo_componentes consumo
      JOIN consumibles_repuestos articulo ON consumo.codigo_articulo = articulo.codigo_articulo
     WHERE consumo.codigo_parte = p_codigo_parte;

    RETURN v_coste_total;
END //

-- ============================================================================
-- 2. PROCEDIMIENTOS OPERATIVOS (RC-01 A RC-04)
-- ============================================================================

-- Asigna un equipo disponible a un contrato vigente (RC-01).
-- Los triggers de RN-03 y RN-05 validan la disponibilidad y pasan el equipo a 'Asignado'.
DROP PROCEDURE IF EXISTS sp_asignar_equipo_contrato //
CREATE PROCEDURE sp_asignar_equipo_contrato(
    IN p_id_asignacion VARCHAR(20),
    IN p_numero_contrato VARCHAR(20),
    IN p_numero_serie VARCHAR(30),
    IN p_fecha_asignacion DATE
)
BEGIN
    DECLARE v_fecha_inicio DATE DEFAULT NULL;
    DECLARE v_fecha_vencimiento DATE DEFAULT NULL;

    SELECT fecha_inicio, fecha_vencimiento
      INTO v_fecha_inicio, v_fecha_vencimiento
      FROM contrato_renting
     WHERE numero_contrato = p_numero_contrato;

    IF v_fecha_inicio IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El contrato indicado no existe.';
    END IF;

    IF p_fecha_asignacion < v_fecha_inicio OR p_fecha_asignacion > v_fecha_vencimiento THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El contrato no esta vigente en la fecha de asignacion indicada.';
    END IF;

    INSERT INTO asignacion_equipo_contrato (
        id_asignacion, fecha_asignacion, fecha_desvinculacion, numero_contrato, numero_serie
    ) VALUES (
        p_id_asignacion, p_fecha_asignacion, NULL, p_numero_contrato, p_numero_serie
    );
END //

-- Desvincula un equipo activo de su contrato y fija su estado posterior en una transaccion (RC-01).
DROP PROCEDURE IF EXISTS sp_desvincular_equipo_contrato //
CREATE PROCEDURE sp_desvincular_equipo_contrato(
    IN p_id_asignacion VARCHAR(20),
    IN p_fecha_desvinculacion DATE,
    IN p_nuevo_estado VARCHAR(20)
)
BEGIN
    DECLARE v_serie_equipo VARCHAR(30) DEFAULT NULL;
    DECLARE v_fecha_cierre_previa DATE DEFAULT NULL;
    DECLARE v_existe INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_nuevo_estado NOT IN ('Disponible', 'En reparacion', 'No Disponible') THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estado operativo no valido tras la desvinculacion.';
    END IF;

    SELECT COUNT(*), MAX(numero_serie), MAX(fecha_desvinculacion)
      INTO v_existe, v_serie_equipo, v_fecha_cierre_previa
      FROM asignacion_equipo_contrato
     WHERE id_asignacion = p_id_asignacion;

    IF v_existe = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No existe la asignacion indicada.';
    END IF;

    IF v_fecha_cierre_previa IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La asignacion ya se encuentra desvinculada.';
    END IF;

    START TRANSACTION;

    UPDATE asignacion_equipo_contrato
       SET fecha_desvinculacion = p_fecha_desvinculacion
     WHERE id_asignacion = p_id_asignacion;

    UPDATE equipos_impresoras
       SET estado_operativo = p_nuevo_estado
     WHERE numero_serie = v_serie_equipo;

    COMMIT;
END //

-- Renueva el vencimiento y condiciones economicas de un contrato existente (RC-01).
DROP PROCEDURE IF EXISTS sp_renovar_contrato //
CREATE PROCEDURE sp_renovar_contrato(
    IN p_numero_contrato VARCHAR(20),
    IN p_nueva_fecha_vencimiento DATE,
    IN p_nueva_cuota_fija DECIMAL(10,2),
    IN p_nuevas_copias_incluidas INT,
    IN p_nuevo_precio_excedida DECIMAL(6,4)
)
BEGIN
    DECLARE v_fecha_vencimiento_actual DATE DEFAULT NULL;

    SELECT fecha_vencimiento
      INTO v_fecha_vencimiento_actual
      FROM contrato_renting
     WHERE numero_contrato = p_numero_contrato;

    IF v_fecha_vencimiento_actual IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El contrato indicado para renovar no existe.';
    END IF;

    IF p_nueva_fecha_vencimiento IS NULL OR p_nueva_fecha_vencimiento <= v_fecha_vencimiento_actual THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La nueva fecha de vencimiento debe ser posterior a la fecha de vencimiento actual.';
    END IF;

    UPDATE contrato_renting
       SET fecha_vencimiento     = p_nueva_fecha_vencimiento,
           cuota_fija_mensual    = p_nueva_cuota_fija,
           copias_incluidas      = p_nuevas_copias_incluidas,
           precio_copia_excedida = p_nuevo_precio_excedida
     WHERE numero_contrato = p_numero_contrato;
END //

-- Actualiza el estado operativo de un equipo siempre que no tenga asignacion activa (RC-02).
DROP PROCEDURE IF EXISTS sp_actualizar_estado_equipo //
CREATE PROCEDURE sp_actualizar_estado_equipo(
    IN p_numero_serie VARCHAR(30),
    IN p_nuevo_estado VARCHAR(20)
)
BEGIN
    DECLARE v_existe INT DEFAULT 0;
    DECLARE v_asignaciones_activas INT DEFAULT 0;

    IF p_nuevo_estado NOT IN ('Disponible', 'En reparacion', 'No Disponible') THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estado operativo no valido para actualizacion manual.';
    END IF;

    SELECT COUNT(*)
      INTO v_existe
      FROM equipos_impresoras
     WHERE numero_serie = p_numero_serie;

    IF v_existe = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El equipo indicado no existe.';
    END IF;

    SELECT COUNT(*)
      INTO v_asignaciones_activas
      FROM asignacion_equipo_contrato
     WHERE numero_serie = p_numero_serie
       AND fecha_desvinculacion IS NULL;

    IF v_asignaciones_activas > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No se puede cambiar el estado de un equipo con asignacion activa.';
    END IF;

    UPDATE equipos_impresoras
       SET estado_operativo = p_nuevo_estado
     WHERE numero_serie = p_numero_serie;
END //

-- Registra una reposicion de stock en almacen (RC-02 / RN-09).
DROP PROCEDURE IF EXISTS sp_reponer_stock //
CREATE PROCEDURE sp_reponer_stock(
    IN p_codigo_articulo VARCHAR(20),
    IN p_cantidad_entrante INT
)
BEGIN
    DECLARE v_existe INT DEFAULT 0;

    IF p_cantidad_entrante IS NULL OR p_cantidad_entrante <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La cantidad de reposicion debe ser mayor que cero.';
    END IF;

    SELECT COUNT(*)
      INTO v_existe
      FROM consumibles_repuestos
     WHERE codigo_articulo = p_codigo_articulo;

    IF v_existe = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El articulo indicado no existe.';
    END IF;

    UPDATE consumibles_repuestos
       SET cantidad_stock = cantidad_stock + p_cantidad_entrante
     WHERE codigo_articulo = p_codigo_articulo;
END //

-- Imputa repuestos o consumibles a un parte; si ya existia ese articulo en el parte, acumula unidades (RC-03).
-- Los triggers de RN-07 y RN-09 bloquean partes cerrados, validan stock y descuentan existencias.
DROP PROCEDURE IF EXISTS sp_imputar_consumo_parte //
CREATE PROCEDURE sp_imputar_consumo_parte(
    IN p_codigo_parte VARCHAR(20),
    IN p_codigo_articulo VARCHAR(20),
    IN p_cantidad_consumida INT,
    IN p_fecha_asignacion DATE
)
BEGIN
    DECLARE v_ya_imputado INT DEFAULT 0;

    IF p_cantidad_consumida IS NULL OR p_cantidad_consumida <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La cantidad consumida debe ser mayor que cero.';
    END IF;

    SELECT COUNT(*)
      INTO v_ya_imputado
      FROM consumo_componentes
     WHERE codigo_parte = p_codigo_parte
       AND codigo_articulo = p_codigo_articulo;

    IF v_ya_imputado > 0 THEN
        UPDATE consumo_componentes
           SET cantidad_consumida = cantidad_consumida + p_cantidad_consumida,
               fecha_asignacion   = p_fecha_asignacion
         WHERE codigo_parte = p_codigo_parte
           AND codigo_articulo = p_codigo_articulo;
    ELSE
        INSERT INTO consumo_componentes (
            codigo_parte, codigo_articulo, cantidad_consumida, fecha_asignacion
        ) VALUES (
            p_codigo_parte, p_codigo_articulo, p_cantidad_consumida, p_fecha_asignacion
        );
    END IF;
END //

-- Liquida y emite la factura mensual de un contrato normalizando el periodo al dia 1 (RC-04 / RN-04).
DROP PROCEDURE IF EXISTS sp_generar_factura_mensual //
CREATE PROCEDURE sp_generar_factura_mensual(
    IN p_numero_factura VARCHAR(20),
    IN p_numero_contrato VARCHAR(20),
    IN p_periodo DATE
)
BEGIN
    DECLARE v_periodo_normalizado DATE;
    DECLARE v_fin_mes DATE;
    DECLARE v_fecha_inicio DATE;
    DECLARE v_fecha_vencimiento DATE;
    DECLARE v_cuota_fija DECIMAL(10,2);
    DECLARE v_copias_incluidas INT;
    DECLARE v_precio_excedida DECIMAL(6,4);
    DECLARE v_copias_leidas INT;
    DECLARE v_copias_excedidas INT;
    DECLARE v_importe_variable DECIMAL(10,2);
    DECLARE v_importe_total DECIMAL(10,2);
    DECLARE v_contrato_existe INT DEFAULT 0;

    SET v_periodo_normalizado = DATE(CONCAT(YEAR(p_periodo), '-', LPAD(MONTH(p_periodo), 2, '0'), '-01'));
    SET v_fin_mes             = DATE_SUB(DATE_ADD(v_periodo_normalizado, INTERVAL 1 MONTH), INTERVAL 1 DAY);

    SELECT COUNT(*), MAX(fecha_inicio), MAX(fecha_vencimiento),
           MAX(cuota_fija_mensual), MAX(copias_incluidas), MAX(precio_copia_excedida)
      INTO v_contrato_existe, v_fecha_inicio, v_fecha_vencimiento,
           v_cuota_fija, v_copias_incluidas, v_precio_excedida
      FROM contrato_renting
     WHERE numero_contrato = p_numero_contrato;

    IF v_contrato_existe = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El contrato indicado para facturar no existe.';
    END IF;

    IF v_periodo_normalizado > v_fecha_vencimiento OR v_fin_mes < v_fecha_inicio THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El periodo indicado queda fuera de la vigencia del contrato.';
    END IF;

    SET v_copias_leidas = fn_copias_contrato_periodo(p_numero_contrato, v_periodo_normalizado);

    IF v_copias_leidas > v_copias_incluidas THEN
        SET v_copias_excedidas = v_copias_leidas - v_copias_incluidas;
    ELSE
        SET v_copias_excedidas = 0;
    END IF;

    SET v_importe_variable = fn_calcular_importe_exceso(v_copias_leidas, v_copias_incluidas, v_precio_excedida);
    SET v_importe_total    = ROUND(v_cuota_fija + v_importe_variable, 2);

    INSERT INTO facturas_emitidas (
        numero_factura, periodo, importe_fijo, copias_leidas,
        copias_excedidas, importe_variable, importe_total, numero_contrato
    ) VALUES (
        p_numero_factura, v_periodo_normalizado, v_cuota_fija, v_copias_leidas,
        v_copias_excedidas, v_importe_variable, v_importe_total, p_numero_contrato
    );
END //

-- ============================================================================
-- 3. INFORMES PARAMETRIZADOS (RC-05)
-- Los listados fijos sin parametros (L-01 resumen, L-04, L-06 y L-07) viven en 03_consultas_tablas.sql.
-- ============================================================================

-- L-01 parametrizado: equipos disponibles filtrados por condicion y/o modelo.
DROP PROCEDURE IF EXISTS sp_consultar_stock_equipos //
CREATE PROCEDURE sp_consultar_stock_equipos(
    IN p_condicion VARCHAR(20),
    IN p_modelo VARCHAR(60)
)
BEGIN
    SELECT numero_serie, marca, modelo, condicion, estado_operativo
      FROM equipos_impresoras
     WHERE estado_operativo = 'Disponible'
       AND (p_condicion IS NULL OR p_condicion = '' OR condicion = p_condicion)
       AND (p_modelo IS NULL OR p_modelo = '' OR modelo LIKE CONCAT('%', p_modelo, '%'))
     ORDER BY marca, modelo, numero_serie;
END //

-- L-02: contratos proximos a vencer dentro del horizonte de dias indicado.
DROP PROCEDURE IF EXISTS sp_informe_vencimientos_contratos //
CREATE PROCEDURE sp_informe_vencimientos_contratos(
    IN p_dias_horizonte INT,
    IN p_fecha_referencia DATE
)
BEGIN
    DECLARE v_fecha_ref DATE;
    SET v_fecha_ref = IFNULL(p_fecha_referencia, CURDATE());

    SELECT contrato.numero_contrato,
           cliente.razon_social,
           cliente.persona_contacto,
           cliente.telefono,
           contrato.fecha_vencimiento,
           DATEDIFF(contrato.fecha_vencimiento, v_fecha_ref) AS dias_restantes,
           CASE
               WHEN DATEDIFF(contrato.fecha_vencimiento, v_fecha_ref) <= 30 THEN '30 dias'
               WHEN DATEDIFF(contrato.fecha_vencimiento, v_fecha_ref) <= 60 THEN '60 dias'
               WHEN DATEDIFF(contrato.fecha_vencimiento, v_fecha_ref) <= 90 THEN '90 dias'
               ELSE 'Mas de 90 dias'
           END AS tramo_alerta,
           contrato.cuota_fija_mensual
      FROM contrato_renting contrato
      JOIN clientes cliente ON contrato.id_cliente = cliente.id_cliente
     WHERE DATEDIFF(contrato.fecha_vencimiento, v_fecha_ref) BETWEEN 0 AND p_dias_horizonte
     ORDER BY dias_restantes ASC;
END //

-- L-03: historial completo de averias y coste de materiales de un equipo.
DROP PROCEDURE IF EXISTS sp_historial_averias_equipo //
CREATE PROCEDURE sp_historial_averias_equipo(
    IN p_numero_serie VARCHAR(30)
)
BEGIN
    SELECT parte.codigo_parte,
           parte.fecha_apertura,
           parte.fecha_cierre,
           parte.tipo_intervencion,
           parte.descripcion_fallo,
           parte.estado,
           tecnico.nombre_apellidos AS tecnico,
           fn_coste_materiales_parte(parte.codigo_parte) AS coste_materiales
      FROM partes_averia parte
      JOIN tecnicos tecnico ON tecnico.id_tecnico = parte.id_tecnico
     WHERE parte.numero_serie = p_numero_serie
     ORDER BY parte.fecha_apertura DESC;
END //

-- L-05a: deteccion de riesgo de churn por caida de consumo respecto a la media del contrato.
DROP PROCEDURE IF EXISTS sp_informe_churn_consumo //
CREATE PROCEDURE sp_informe_churn_consumo(
    IN p_umbral_caida DECIMAL(4,2),
    IN p_fecha_referencia DATE
)
BEGIN
    DECLARE v_fecha_ref DATE;
    SET v_fecha_ref = IFNULL(p_fecha_referencia, CURDATE());

    SELECT factura.numero_contrato,
           cliente.razon_social,
           factura.periodo,
           factura.copias_leidas,
           ROUND(medias.media_copias, 2) AS media_copias_contrato
      FROM facturas_emitidas factura
      JOIN contrato_renting contrato ON contrato.numero_contrato = factura.numero_contrato
      JOIN clientes cliente          ON cliente.id_cliente       = contrato.id_cliente
      JOIN (SELECT numero_contrato, AVG(copias_leidas) AS media_copias
              FROM facturas_emitidas
             GROUP BY numero_contrato) medias
        ON medias.numero_contrato = factura.numero_contrato
     WHERE contrato.fecha_vencimiento >= v_fecha_ref
       AND factura.copias_leidas < p_umbral_caida * medias.media_copias
     ORDER BY factura.numero_contrato, factura.periodo;
END //

-- L-05b: deteccion de riesgo de churn por concentracion de averias recientes.
DROP PROCEDURE IF EXISTS sp_informe_churn_averias //
CREATE PROCEDURE sp_informe_churn_averias(
    IN p_dias_ventana INT,
    IN p_min_averias INT,
    IN p_fecha_referencia DATE
)
BEGIN
    DECLARE v_fecha_ref DATE;
    SET v_fecha_ref = IFNULL(p_fecha_referencia, CURDATE());

    SELECT cliente.id_cliente,
           cliente.razon_social,
           COUNT(parte.codigo_parte) AS averias_en_ventana
      FROM partes_averia parte
      JOIN asignacion_equipo_contrato asignacion
        ON asignacion.numero_serie = parte.numero_serie
       AND parte.fecha_apertura >= asignacion.fecha_asignacion
       AND (asignacion.fecha_desvinculacion IS NULL OR parte.fecha_apertura <= asignacion.fecha_desvinculacion)
      JOIN contrato_renting contrato ON contrato.numero_contrato = asignacion.numero_contrato
      JOIN clientes cliente          ON cliente.id_cliente       = contrato.id_cliente
     WHERE parte.fecha_apertura BETWEEN DATE_SUB(v_fecha_ref, INTERVAL p_dias_ventana DAY) AND v_fecha_ref
     GROUP BY cliente.id_cliente, cliente.razon_social
    HAVING COUNT(parte.codigo_parte) >= p_min_averias
     ORDER BY averias_en_ventana DESC;
END //

DELIMITER ;