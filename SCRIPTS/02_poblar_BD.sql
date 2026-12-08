-- ImprentUS | Carga inicial de datos de prueba (Escenarios 1 y 2 y casos para RC-05).
-- Orden de ejecucion: 2 de 6.


USE imprentus;

START TRANSACTION;

-- Tablas independientes

INSERT INTO clientes (id_cliente, razon_social, direccion_fiscal, telefono, correo_electronico, persona_contacto, estado) VALUES
    ('C-001', 'Ayuntamiento de Utrera', 'Plaza del Altozano 1, 41710 Utrera (Sevilla)', '955000111', 'contabilidad@utrera.example', 'Marta Gil', 'Activo'),
    ('C-002', 'Clinica Santa Ana S.L.', 'Avda. de la Constitucion 42, 41001 Sevilla', '954223344', 'administracion@clinicasantaana.example', 'Carlos Mendoza', 'Activo'),
    ('C-003', 'Bufete Juridico Andalucia S.L.P.', 'C/ Virgen de Lujan 18, 41011 Sevilla', '954458900', 'gestion@bufeteandalucia.example', 'Javier Dominguez', 'Activo'),
    ('C-004', 'Logistica del Sur S.A.', 'Pol. Ind. La Isla, Parcela 14, 41703 Dos Hermanas (Sevilla)', '955678912', 'compras@logisticadelsur.example', 'Rocio Benitez', 'Inactivo'),
    ('C-005', 'IES Murillo Sevilla', 'C/ Jose Recuerda Rubio 2, 41018 Sevilla', '955622810', 'secretaria@iesmurillo.example', 'Elena Navarro', 'Activo'),
    ('C-006', 'Editorial Guadalquivir S.L.', 'C/ Feria 85, 41002 Sevilla', '954331122', 'administracion@edguadalquivir.example', 'Lucia Herrera', 'Activo');

INSERT INTO tecnicos (id_tecnico, nombre_apellidos, especialidad, telefono, correo_electronico, estado) VALUES
    ('T-010', 'Luis Romero Pardo', 'Impresion laser', '654100210', 'luis.romero@imprentus.example', 'Activo'),
    ('T-011', 'Ana Belen Ortiz Vega', 'Multifuncion color y red', '654100211', 'ana.ortiz@imprentus.example', 'Activo'),
    ('T-012', 'Marcos Delgado Ruiz', 'Mantenimiento preventivo', '654100212', 'marcos.delgado@imprentus.example', 'Activo'),
    ('T-013', 'Sergio Blanco Castro', 'Impresion laser', '654100213', 'sergio.blanco@imprentus.example', 'Inactivo');

INSERT INTO equipos_impresoras (numero_serie, marca, modelo, condicion, estado_operativo) VALUES
    ('SN-HP-48213', 'HP', 'LaserJet M507', 'Reacondicionado', 'Asignado'),
    ('SN-KY-30911', 'Kyocera', 'TASKalfa 3554ci', 'Reacondicionado', 'Asignado'),
    ('SN-CN-55402', 'Canon', 'imageRUNNER ADVANCE C3826i', 'Nuevo', 'Asignado'),
    ('SN-HP-48990', 'HP', 'LaserJet Enterprise M608', 'Reacondicionado', 'Disponible'),
    ('SN-LX-77120', 'Lexmark', 'MS823dn', 'Reacondicionado', 'En reparacion'),
    ('SN-BR-11045', 'Brother', 'MFC-L8900CDW', 'Nuevo', 'Disponible'),
    ('SN-RC-90210', 'Ricoh', 'IM C3000', 'Reacondicionado', 'En reparacion');

INSERT INTO consumibles_repuestos (codigo_articulo, nombre_descripcion, tipo, cantidad_stock, umbral_seguridad, coste_unitario) VALUES
    ('R-TAM-220', 'Tambor de imagen M507', 'Repuesto', 7, 3, 45.00),
    ('C-TON-205', 'Kit Toner CMYK Kyocera TK-8365', 'Consumible', 4, 5, 145.00),
    ('C-TON-101', 'Toner Negro Canon C-EXV54', 'Consumible', 10, 4, 68.00),
    ('R-ROD-015', 'Kit Rodillos Arrastre Papel Universal', 'Repuesto', 2, 2, 18.00),
    ('R-FUS-310', 'Unidad Fusora Lexmark MS823', 'Repuesto', 6, 2, 110.00);

-- Tablas dependientes

INSERT INTO contrato_renting (numero_contrato, fecha_firma, fecha_inicio, fecha_vencimiento, cuota_fija_mensual, copias_incluidas, precio_copia_excedida, id_cliente) VALUES
    ('CT-2026-001', '2026-08-25', '2026-09-01', '2029-08-31', 150.00, 5000, 0.0200, 'C-001'),
    ('CT-2026-002', '2026-10-10', '2026-10-15', '2029-10-14', 280.00, 10000, 0.0150, 'C-002'),
    ('CT-2026-003', '2026-01-20', '2026-02-01', '2027-01-20', 185.00, 6000, 0.0200, 'C-003'),
    ('CT-2025-019', '2025-06-01', '2025-06-15', '2026-06-14', 140.00, 4000, 0.0250, 'C-004'),
    ('CT-2026-004', '2026-01-10', '2026-01-15', '2026-12-15', 310.00, 12000, 0.0180, 'C-005');

-- AS-0002 se omite intencionadamente (reservado para la prueba de rechazo Caso A en 06_pruebas.sql).
INSERT INTO asignacion_equipo_contrato (id_asignacion, fecha_asignacion, fecha_desvinculacion, numero_contrato, numero_serie) VALUES
    ('AS-0001', '2026-09-01', NULL, 'CT-2026-001', 'SN-HP-48213'),
    ('AS-0003', '2026-01-15', NULL, 'CT-2026-004', 'SN-KY-30911'),
    ('AS-0004', '2026-02-01', NULL, 'CT-2026-003', 'SN-CN-55402'),
    ('AS-0005', '2025-06-15', '2026-06-14', 'CT-2025-019', 'SN-HP-48990');

INSERT INTO facturas_emitidas (numero_factura, periodo, importe_fijo, copias_leidas, copias_excedidas, importe_variable, importe_total, numero_contrato) VALUES
    ('F-2026-0091', '2026-09-01', 150.00, 6000, 1000, 20.00, 170.00, 'CT-2026-001'),
    ('F-2026-0092', '2026-10-01', 310.00, 10200, 0, 0.00, 310.00, 'CT-2026-004'),
    ('F-2026-0093', '2026-10-01', 185.00, 7500, 1500, 30.00, 215.00, 'CT-2026-003'),
    ('F-2026-0054', '2026-06-01', 140.00, 3800, 0, 0.00, 140.00, 'CT-2025-019'),
    ('F-2026-0094', '2026-10-01', 150.00, 2000, 0, 0.00, 150.00, 'CT-2026-001');

INSERT INTO partes_averia (codigo_parte, fecha_apertura, fecha_cierre, tipo_intervencion, descripcion_fallo, estado, numero_serie, id_tecnico) VALUES
    ('P-0457', '2026-10-02', '2026-10-05', 'Correctiva', 'Impresion con manchas', 'Cerrado', 'SN-HP-48213', 'T-010'),
    ('P-0458', '2026-10-12', '2026-10-13', 'Preventiva', 'Revision periodica y sustitucion de toner', 'Cerrado', 'SN-KY-30911', 'T-011'),
    ('P-0459', '2026-10-15', '2026-10-16', 'Correctiva', 'Atasco recurrente en bandeja de entrada', 'Cerrado', 'SN-CN-55402', 'T-012'),
    ('P-0460', '2026-10-21', NULL, 'Correctiva', 'Desajuste en rodillos de alimentacion', 'Abierto', 'SN-CN-55402', 'T-012'),
    ('P-0461', '2026-06-16', '2026-06-18', 'Preventiva', 'Reacondicionamiento integral tras retirada de cliente', 'Cerrado', 'SN-HP-48990', 'T-010'),
    ('P-0462', '2026-11-20', NULL, 'Correctiva', 'Fallo en unidad fusora tras reacondicionamiento', 'En proceso', 'SN-LX-77120', 'T-011'),
    ('P-0463', '2026-11-02', '2026-11-04', 'Correctiva', 'Fallo en sensor de salida de papel', 'Cerrado', 'SN-CN-55402', 'T-012'),
    ('P-0464', '2026-11-10', '2026-11-11', 'Correctiva', 'Error de alimentacion en bandeja auxiliar', 'Cerrado', 'SN-CN-55402', 'T-012'),
    ('P-0465', '2026-11-22', NULL, 'Correctiva', 'Sustitucion de unidad de revelado en taller', 'En proceso', 'SN-RC-90210', 'T-010');

INSERT INTO consumo_componentes (codigo_parte, codigo_articulo, cantidad_consumida, fecha_asignacion) VALUES
    ('P-0457', 'R-TAM-220', 1, '2026-10-03'),
    ('P-0458', 'C-TON-205', 1, '2026-10-12'),
    ('P-0459', 'C-TON-101', 1, '2026-10-15'),
    ('P-0461', 'R-ROD-015', 2, '2026-06-17'),
    ('P-0464', 'R-ROD-015', 1, '2026-11-10');

-- L-0003 se omite intencionadamente (reservado para la prueba de rechazo Caso B en 06_pruebas.sql).
INSERT INTO lecturas_contadores (codigo_lectura, fecha_hora_captura, valor_lectura, numero_serie, id_tecnico) VALUES
    ('L-0001', '2026-09-01 09:00:00', 12000, 'SN-HP-48213', 'T-010'),
    ('L-0002', '2026-09-30 17:00:00', 18000, 'SN-HP-48213', 'T-010'),
    ('L-0004', '2026-10-01 08:30:00', 45000, 'SN-KY-30911', 'T-011'),
    ('L-0005', '2026-10-31 18:00:00', 55200, 'SN-KY-30911', 'T-011'),
    ('L-0006', '2026-10-01 09:15:00', 20000, 'SN-CN-55402', 'T-012'),
    ('L-0007', '2026-10-31 17:30:00', 27500, 'SN-CN-55402', 'T-012'),
    ('L-0008', '2026-05-01 10:00:00', 61000, 'SN-HP-48990', 'T-010'),
    ('L-0009', '2026-06-14 14:00:00', 64800, 'SN-HP-48990', 'T-010'),
    ('L-0010', '2026-10-31 17:00:00', 20000, 'SN-HP-48213', 'T-010');

-- RC-0013 se omite intencionadamente (reservado para la prueba de rechazo Caso C en 06_pruebas.sql).
INSERT INTO reclamaciones_averia (id_reclamacion, fecha_reclamacion, motivo_descripcion, estado, nivel_gravedad, resolucion_adoptada, codigo_parte) VALUES
    ('RC-0012', '2026-10-08', 'El fallo persiste', 'Pendiente', 'Media', NULL, 'P-0457'),
    ('RC-0014', '2026-10-19', 'Persiste ruido mecanico tras la intervencion', 'Resuelta', 'Baja', 'Sustitucion de guia lateral y calibracion en segunda visita', 'P-0459'),
    ('RC-0015', '2026-11-06', 'Parada completa del equipo tras la reparacion del sensor', 'En Revision', 'Alta', NULL, 'P-0463');

COMMIT;