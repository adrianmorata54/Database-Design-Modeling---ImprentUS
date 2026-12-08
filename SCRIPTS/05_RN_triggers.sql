-- ImprentUS | Disparadores (triggers) de reglas de negocio (RN-01 a RN-09).
-- Orden de ejecucion: 5 de 6.


USE imprentus;

DELIMITER //

-- ============================================================================
-- RN-01: Unicidad de numero de serie -> garantizada en 01_crear_bd_y_tablas.sql (PRIMARY KEY).
-- RN-06: Coherencia temporal en asignacion -> garantizada en 01_crear_bd_y_tablas.sql (CHECK).
-- ============================================================================

-- ============================================================================
-- CONTRATO_RENTING: solo se permiten contratos asociados a clientes en estado 'Activo'.
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn03_contrato_cliente_activo_bi //
CREATE TRIGGER trg_rn03_contrato_cliente_activo_bi
BEFORE INSERT ON contrato_renting
FOR EACH ROW
BEGIN
    DECLARE v_estado_cliente VARCHAR(15);

    SELECT estado
      INTO v_estado_cliente
      FROM clientes
     WHERE id_cliente = NEW.id_cliente;

    IF v_estado_cliente IS NULL OR v_estado_cliente <> 'Activo' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-03: Solo se pueden crear contratos para clientes en estado Activo.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn03_contrato_cliente_activo_bu //
CREATE TRIGGER trg_rn03_contrato_cliente_activo_bu
BEFORE UPDATE ON contrato_renting
FOR EACH ROW
BEGIN
    DECLARE v_estado_cliente VARCHAR(15);

    IF NEW.id_cliente <> OLD.id_cliente THEN
        SELECT estado
          INTO v_estado_cliente
          FROM clientes
         WHERE id_cliente = NEW.id_cliente;

        IF v_estado_cliente IS NULL OR v_estado_cliente <> 'Activo' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-03: Solo se pueden asignar contratos a clientes en estado Activo.';
        END IF;
    END IF;
END //

-- ============================================================================
-- LECTURAS_CONTADORES: RN-03 (tecnico 'Activo') y RN-02 (monotonia creciente).
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn02_rn03_lectura_creciente_y_tecnico_activo_bi //
CREATE TRIGGER trg_rn02_rn03_lectura_creciente_y_tecnico_activo_bi
BEFORE INSERT ON lecturas_contadores
FOR EACH ROW
BEGIN
    DECLARE v_estado_tecnico VARCHAR(15);
    DECLARE v_lectura_anterior_max INT;
    DECLARE v_lectura_posterior_min INT;

    -- RN-03: tecnico activo
    SELECT estado
      INTO v_estado_tecnico
      FROM tecnicos
     WHERE id_tecnico = NEW.id_tecnico;

    IF v_estado_tecnico IS NULL OR v_estado_tecnico <> 'Activo' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-03: Solo los tecnicos en estado Activo pueden registrar lecturas.';
    END IF;

    -- RN-02: no inferior a lecturas anteriores ni superior a lecturas posteriores
    SELECT MAX(valor_lectura)
      INTO v_lectura_anterior_max
      FROM lecturas_contadores
     WHERE numero_serie = NEW.numero_serie
       AND fecha_hora_captura <= NEW.fecha_hora_captura;

    IF v_lectura_anterior_max IS NOT NULL AND NEW.valor_lectura < v_lectura_anterior_max THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-02: La lectura no puede ser inferior a una lectura anterior del equipo.';
    END IF;

    SELECT MIN(valor_lectura)
      INTO v_lectura_posterior_min
      FROM lecturas_contadores
     WHERE numero_serie = NEW.numero_serie
       AND fecha_hora_captura > NEW.fecha_hora_captura;

    IF v_lectura_posterior_min IS NOT NULL AND NEW.valor_lectura > v_lectura_posterior_min THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-02: La lectura no puede superar una lectura posterior del equipo.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn02_rn03_lectura_creciente_y_tecnico_activo_bu //
CREATE TRIGGER trg_rn02_rn03_lectura_creciente_y_tecnico_activo_bu
BEFORE UPDATE ON lecturas_contadores
FOR EACH ROW
BEGIN
    DECLARE v_estado_tecnico VARCHAR(15);
    DECLARE v_lectura_anterior_max INT;
    DECLARE v_lectura_posterior_min INT;

    -- RN-03: tecnico activo si se modifica el tecnico
    IF NEW.id_tecnico <> OLD.id_tecnico THEN
        SELECT estado
          INTO v_estado_tecnico
          FROM tecnicos
         WHERE id_tecnico = NEW.id_tecnico;

        IF v_estado_tecnico IS NULL OR v_estado_tecnico <> 'Activo' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-03: Solo los tecnicos en estado Activo pueden registrar lecturas.';
        END IF;
    END IF;

    -- RN-02: excluye la propia fila editada (OLD.codigo_lectura)
    SELECT MAX(valor_lectura)
      INTO v_lectura_anterior_max
      FROM lecturas_contadores
     WHERE numero_serie = NEW.numero_serie
       AND fecha_hora_captura <= NEW.fecha_hora_captura
       AND codigo_lectura <> OLD.codigo_lectura;

    IF v_lectura_anterior_max IS NOT NULL AND NEW.valor_lectura < v_lectura_anterior_max THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-02: La lectura no puede ser inferior a una lectura anterior del equipo.';
    END IF;

    SELECT MIN(valor_lectura)
      INTO v_lectura_posterior_min
      FROM lecturas_contadores
     WHERE numero_serie = NEW.numero_serie
       AND fecha_hora_captura > NEW.fecha_hora_captura
       AND codigo_lectura <> OLD.codigo_lectura;

    IF v_lectura_posterior_min IS NOT NULL AND NEW.valor_lectura > v_lectura_posterior_min THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-02: La lectura no puede superar una lectura posterior del equipo.';
    END IF;
END //

-- ============================================================================
-- ASIGNACION_EQUIPO_CONTRATO: RN-05 (asignacion unica y sin solapamientos en <=),
-- RN-03 (equipo 'Disponible') y sincronizacion automatica de estado_operativo.
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn03_rn05_asignacion_disponible_y_sin_solape_bi //
CREATE TRIGGER trg_rn03_rn05_asignacion_disponible_y_sin_solape_bi
BEFORE INSERT ON asignacion_equipo_contrato
FOR EACH ROW
BEGIN
    DECLARE v_asignaciones_activas INT;
    DECLARE v_solapamientos INT;
    DECLARE v_estado_equipo VARCHAR(20);

    -- RN-05: impide mas de una asignacion activa simultanea
    IF NEW.fecha_desvinculacion IS NULL THEN
        SELECT COUNT(*)
          INTO v_asignaciones_activas
          FROM asignacion_equipo_contrato
         WHERE numero_serie = NEW.numero_serie
           AND fecha_desvinculacion IS NULL;

        IF v_asignaciones_activas > 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-05: El equipo ya tiene una asignacion activa en otro contrato.';
        END IF;
    END IF;

    -- RN-05: intervalos cerrados estrictamente disjuntos (<=) para evitar doble imputacion el mismo dia
    SELECT COUNT(*)
      INTO v_solapamientos
      FROM asignacion_equipo_contrato
     WHERE numero_serie = NEW.numero_serie
       AND fecha_asignacion <= IFNULL(NEW.fecha_desvinculacion, '9999-12-31')
       AND NEW.fecha_asignacion <= IFNULL(fecha_desvinculacion, '9999-12-31');

    IF v_solapamientos > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-05: Las fechas de asignacion se solapan con otro contrato del equipo.';
    END IF;

    -- RN-03: solo se permite asignar un equipo en estado 'Disponible' cuando la asignacion nace activa
    IF NEW.fecha_desvinculacion IS NULL THEN
        SELECT estado_operativo
          INTO v_estado_equipo
          FROM equipos_impresoras
         WHERE numero_serie = NEW.numero_serie;

        IF v_estado_equipo IS NULL OR v_estado_equipo <> 'Disponible' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-03: Solo se puede asignar un equipo en estado Disponible.';
        END IF;
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn03_rn05_asignacion_disponible_y_sin_solape_bu //
CREATE TRIGGER trg_rn03_rn05_asignacion_disponible_y_sin_solape_bu
BEFORE UPDATE ON asignacion_equipo_contrato
FOR EACH ROW
BEGIN
    DECLARE v_asignaciones_activas INT;
    DECLARE v_solapamientos INT;
    DECLARE v_estado_equipo VARCHAR(20);

    -- Integridad historica: el equipo de una asignacion no se sustituye; se cierra y se crea otra
    IF NEW.numero_serie <> OLD.numero_serie THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No se permite cambiar el equipo de una asignacion; cierre la actual y cree una nueva.';
    END IF;

    -- RN-05: sin asignacion activa duplicada ni solapamiento (excluyendo la propia fila)
    IF NEW.fecha_desvinculacion IS NULL THEN
        SELECT COUNT(*)
          INTO v_asignaciones_activas
          FROM asignacion_equipo_contrato
         WHERE numero_serie = NEW.numero_serie
           AND fecha_desvinculacion IS NULL
           AND id_asignacion <> OLD.id_asignacion;

        IF v_asignaciones_activas > 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-05: El equipo ya tiene una asignacion activa en otro contrato.';
        END IF;
    END IF;

    SELECT COUNT(*)
      INTO v_solapamientos
      FROM asignacion_equipo_contrato
     WHERE numero_serie = NEW.numero_serie
       AND id_asignacion <> OLD.id_asignacion
       AND fecha_asignacion <= IFNULL(NEW.fecha_desvinculacion, '9999-12-31')
       AND NEW.fecha_asignacion <= IFNULL(fecha_desvinculacion, '9999-12-31');

    IF v_solapamientos > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-05: Las fechas de asignacion se solapan con otro contrato del equipo.';
    END IF;

    -- RN-03: si se reactiva la asignacion cerrada, el equipo debe volver a estar 'Disponible'
    IF NEW.fecha_desvinculacion IS NULL AND OLD.fecha_desvinculacion IS NOT NULL THEN
        SELECT estado_operativo
          INTO v_estado_equipo
          FROM equipos_impresoras
         WHERE numero_serie = NEW.numero_serie;

        IF v_estado_equipo IS NULL OR v_estado_equipo <> 'Disponible' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-03: Solo se puede asignar un equipo en estado Disponible.';
        END IF;
    END IF;
END //

DROP TRIGGER IF EXISTS trg_asignacion_marcar_equipo_asignado_ai //
CREATE TRIGGER trg_asignacion_marcar_equipo_asignado_ai
AFTER INSERT ON asignacion_equipo_contrato
FOR EACH ROW
BEGIN
    IF NEW.fecha_desvinculacion IS NULL THEN
        UPDATE equipos_impresoras
           SET estado_operativo = 'Asignado'
         WHERE numero_serie = NEW.numero_serie;
    END IF;
END //

-- Mantiene sincronizado estado_operativo al cerrar, reactivar o cambiar de equipo una asignacion.
DROP TRIGGER IF EXISTS trg_asignacion_sincronizar_estado_equipo_au //
CREATE TRIGGER trg_asignacion_sincronizar_estado_equipo_au
AFTER UPDATE ON asignacion_equipo_contrato
FOR EACH ROW
BEGIN
    IF OLD.fecha_desvinculacion IS NULL AND NEW.fecha_desvinculacion IS NOT NULL THEN
        UPDATE equipos_impresoras
           SET estado_operativo = 'Disponible'
         WHERE numero_serie = OLD.numero_serie;
    ELSEIF NEW.fecha_desvinculacion IS NULL AND OLD.fecha_desvinculacion IS NOT NULL THEN
        UPDATE equipos_impresoras
           SET estado_operativo = 'Asignado'
         WHERE numero_serie = NEW.numero_serie;
    END IF;
END //

-- Devuelve el equipo a 'Disponible' si se elimina una asignacion activa.
DROP TRIGGER IF EXISTS trg_asignacion_liberar_equipo_disponible_ad //
CREATE TRIGGER trg_asignacion_liberar_equipo_disponible_ad
AFTER DELETE ON asignacion_equipo_contrato
FOR EACH ROW
BEGIN
    IF OLD.fecha_desvinculacion IS NULL THEN
        UPDATE equipos_impresoras
           SET estado_operativo = 'Disponible'
         WHERE numero_serie = OLD.numero_serie;
    END IF;
END //

-- ============================================================================
-- FACTURAS_EMITIDAS: RN-04 (validacion completa en emision e inmutabilidad historica RI-10).
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn04_factura_validar_importes_bi //
CREATE TRIGGER trg_rn04_factura_validar_importes_bi
BEFORE INSERT ON facturas_emitidas
FOR EACH ROW
BEGIN
    DECLARE v_cuota_fija DECIMAL(10,2);
    DECLARE v_copias_incluidas INT;
    DECLARE v_precio_excedida DECIMAL(6,4);
    DECLARE v_exceso_esperado INT;
    DECLARE v_variable_esperado DECIMAL(10,2);

    SELECT cuota_fija_mensual, copias_incluidas, precio_copia_excedida
      INTO v_cuota_fija, v_copias_incluidas, v_precio_excedida
      FROM contrato_renting
     WHERE numero_contrato = NEW.numero_contrato;

    IF NEW.copias_leidas > v_copias_incluidas THEN
        SET v_exceso_esperado = NEW.copias_leidas - v_copias_incluidas;
    ELSE
        SET v_exceso_esperado = 0;
    END IF;

    SET v_variable_esperado = ROUND(v_exceso_esperado * v_precio_excedida, 2);

    IF ABS(NEW.importe_fijo - v_cuota_fija) > 0.001
       OR NEW.copias_excedidas <> v_exceso_esperado
       OR ABS(NEW.importe_variable - v_variable_esperado) > 0.001
       OR ABS(NEW.importe_total - ROUND(NEW.importe_fijo + NEW.importe_variable, 2)) > 0.001 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-04: Los importes o copias excedidas no coinciden con las tarifas del contrato.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn04_factura_inmutable_no_editar_bu //
CREATE TRIGGER trg_rn04_factura_inmutable_no_editar_bu
BEFORE UPDATE ON facturas_emitidas
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'RN-04: Una factura emitida es historica e inmutable y no se puede modificar.';
END //

DROP TRIGGER IF EXISTS trg_rn04_factura_inmutable_no_borrar_bd //
CREATE TRIGGER trg_rn04_factura_inmutable_no_borrar_bd
BEFORE DELETE ON facturas_emitidas
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'RN-04: Una factura emitida es historica e inmutable y no se puede eliminar.';
END //

-- ============================================================================
-- PARTES_AVERIA: RN-03 (tecnico 'Activo') y RN-07 (inmutabilidad de partes 'Cerrado').
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn03_parte_tecnico_activo_bi //
CREATE TRIGGER trg_rn03_parte_tecnico_activo_bi
BEFORE INSERT ON partes_averia
FOR EACH ROW
BEGIN
    DECLARE v_estado_tecnico VARCHAR(15);

    SELECT estado
      INTO v_estado_tecnico
      FROM tecnicos
     WHERE id_tecnico = NEW.id_tecnico;

    IF v_estado_tecnico IS NULL OR v_estado_tecnico <> 'Activo' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-03: Solo se pueden asignar tecnicos en estado Activo al parte.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn03_rn07_parte_tecnico_activo_y_cerrado_inmutable_bu //
CREATE TRIGGER trg_rn03_rn07_parte_tecnico_activo_y_cerrado_inmutable_bu
BEFORE UPDATE ON partes_averia
FOR EACH ROW
BEGIN
    DECLARE v_estado_tecnico VARCHAR(15);

    -- RN-07: inmutabilidad del parte cerrado
    IF OLD.estado = 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-07: Un parte de averia Cerrado es inmutable y no se puede modificar.';
    END IF;

    -- RN-03: tecnico activo si cambia el tecnico
    IF NEW.id_tecnico <> OLD.id_tecnico THEN
        SELECT estado
          INTO v_estado_tecnico
          FROM tecnicos
         WHERE id_tecnico = NEW.id_tecnico;

        IF v_estado_tecnico IS NULL OR v_estado_tecnico <> 'Activo' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'RN-03: Solo se pueden asignar tecnicos en estado Activo al parte.';
        END IF;
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn07_parte_cerrado_no_borrar_bd //
CREATE TRIGGER trg_rn07_parte_cerrado_no_borrar_bd
BEFORE DELETE ON partes_averia
FOR EACH ROW
BEGIN
    IF OLD.estado = 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-07: Un parte de averia Cerrado es inmutable y no se puede eliminar.';
    END IF;
END //

-- ============================================================================
-- CONSUMO_COMPONENTES: RN-07 (bloqueo sobre partes 'Cerrado') y RN-09 (stock y descuento automatico).
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn07_rn09_consumo_parte_abierto_y_stock_bi //
CREATE TRIGGER trg_rn07_rn09_consumo_parte_abierto_y_stock_bi
BEFORE INSERT ON consumo_componentes
FOR EACH ROW
BEGIN
    DECLARE v_estado_parte VARCHAR(20);
    DECLARE v_stock_disponible INT;

    -- RN-07
    SELECT estado
      INTO v_estado_parte
      FROM partes_averia
     WHERE codigo_parte = NEW.codigo_parte;

    IF v_estado_parte = 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-07: No se pueden anadir consumos a un parte de averia Cerrado.';
    END IF;

    -- RN-09
    SELECT cantidad_stock
      INTO v_stock_disponible
      FROM consumibles_repuestos
     WHERE codigo_articulo = NEW.codigo_articulo;

    IF v_stock_disponible IS NULL OR v_stock_disponible < NEW.cantidad_consumida THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-09: Stock insuficiente para consumir la cantidad indicada.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn07_rn09_consumo_parte_abierto_y_stock_bu //
CREATE TRIGGER trg_rn07_rn09_consumo_parte_abierto_y_stock_bu
BEFORE UPDATE ON consumo_componentes
FOR EACH ROW
BEGIN
    DECLARE v_estado_parte VARCHAR(20);
    DECLARE v_stock_disponible INT;

    -- El consumo pertenece a su parte y articulo; si cambia alguno, se crea otro registro
    IF NEW.codigo_parte <> OLD.codigo_parte THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No se puede cambiar el codigo_parte de un consumo; registre un consumo nuevo en el otro parte.';
    END IF;

    IF NEW.codigo_articulo <> OLD.codigo_articulo THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No se puede cambiar el codigo_articulo de un consumo; registre un consumo nuevo con el otro articulo.';
    END IF;

    -- RN-07: no se pueden modificar consumos de un parte cerrado
    SELECT estado
      INTO v_estado_parte
      FROM partes_averia
     WHERE codigo_parte = OLD.codigo_parte;

    IF v_estado_parte = 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-07: No se pueden modificar consumos de un parte de averia Cerrado.';
    END IF;

    -- RN-09: valida diferencial si se incrementa la cantidad consumida
    SELECT cantidad_stock
      INTO v_stock_disponible
      FROM consumibles_repuestos
     WHERE codigo_articulo = NEW.codigo_articulo;

    IF NEW.cantidad_consumida > OLD.cantidad_consumida
       AND (v_stock_disponible IS NULL OR v_stock_disponible < (NEW.cantidad_consumida - OLD.cantidad_consumida)) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-09: Stock insuficiente para incrementar el consumo del componente.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn07_consumo_parte_cerrado_no_borrar_bd //
CREATE TRIGGER trg_rn07_consumo_parte_cerrado_no_borrar_bd
BEFORE DELETE ON consumo_componentes
FOR EACH ROW
BEGIN
    DECLARE v_estado_parte VARCHAR(20);

    SELECT estado
      INTO v_estado_parte
      FROM partes_averia
     WHERE codigo_parte = OLD.codigo_parte;

    IF v_estado_parte = 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-07: No se pueden eliminar consumos de un parte de averia Cerrado.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn09_consumo_descontar_stock_ai //
CREATE TRIGGER trg_rn09_consumo_descontar_stock_ai
AFTER INSERT ON consumo_componentes
FOR EACH ROW
BEGIN
    UPDATE consumibles_repuestos
       SET cantidad_stock = cantidad_stock - NEW.cantidad_consumida
     WHERE codigo_articulo = NEW.codigo_articulo;
END //

DROP TRIGGER IF EXISTS trg_rn09_consumo_ajustar_stock_au //
CREATE TRIGGER trg_rn09_consumo_ajustar_stock_au
AFTER UPDATE ON consumo_componentes
FOR EACH ROW
BEGIN
    UPDATE consumibles_repuestos
       SET cantidad_stock = cantidad_stock + OLD.cantidad_consumida - NEW.cantidad_consumida
     WHERE codigo_articulo = NEW.codigo_articulo;
END //

DROP TRIGGER IF EXISTS trg_rn09_consumo_devolver_stock_ad //
CREATE TRIGGER trg_rn09_consumo_devolver_stock_ad
AFTER DELETE ON consumo_componentes
FOR EACH ROW
BEGIN
    UPDATE consumibles_repuestos
       SET cantidad_stock = cantidad_stock + OLD.cantidad_consumida
     WHERE codigo_articulo = OLD.codigo_articulo;
END //

-- ============================================================================
-- RECLAMACIONES_AVERIA: RN-08 (solo sobre partes 'Cerrado' y fecha >= fecha_cierre).
-- ============================================================================

DROP TRIGGER IF EXISTS trg_rn08_reclamacion_parte_cerrado_y_fecha_bi //
CREATE TRIGGER trg_rn08_reclamacion_parte_cerrado_y_fecha_bi
BEFORE INSERT ON reclamaciones_averia
FOR EACH ROW
BEGIN
    DECLARE v_estado_parte VARCHAR(20);
    DECLARE v_fecha_cierre DATE;

    SELECT estado, fecha_cierre
      INTO v_estado_parte, v_fecha_cierre
      FROM partes_averia
     WHERE codigo_parte = NEW.codigo_parte;

    IF v_estado_parte IS NULL OR v_estado_parte <> 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-08: Solo se admiten reclamaciones sobre partes en estado Cerrado.';
    END IF;

    IF v_fecha_cierre IS NULL OR NEW.fecha_reclamacion < v_fecha_cierre THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-08: La fecha de reclamacion no puede ser anterior al cierre del parte.';
    END IF;
END //

DROP TRIGGER IF EXISTS trg_rn08_reclamacion_parte_cerrado_y_fecha_bu //
CREATE TRIGGER trg_rn08_reclamacion_parte_cerrado_y_fecha_bu
BEFORE UPDATE ON reclamaciones_averia
FOR EACH ROW
BEGIN
    DECLARE v_estado_parte VARCHAR(20);
    DECLARE v_fecha_cierre DATE;

    SELECT estado, fecha_cierre
      INTO v_estado_parte, v_fecha_cierre
      FROM partes_averia
     WHERE codigo_parte = NEW.codigo_parte;

    IF v_estado_parte IS NULL OR v_estado_parte <> 'Cerrado' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-08: Solo se admiten reclamaciones sobre partes en estado Cerrado.';
    END IF;

    IF v_fecha_cierre IS NULL OR NEW.fecha_reclamacion < v_fecha_cierre THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'RN-08: La fecha de reclamacion no puede ser anterior al cierre del parte.';
    END IF;
END //

DELIMITER ;