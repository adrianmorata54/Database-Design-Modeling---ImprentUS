-- ImprentUS | Definicion de la base de datos, tablas y restricciones estructurales (MariaDB).
-- Orden de ejecucion: 1 de 6.

DROP DATABASE IF EXISTS imprentus;
CREATE DATABASE imprentus;
USE imprentus;

-- Tablas independientes

CREATE TABLE clientes (
    id_cliente          VARCHAR(20) PRIMARY KEY,
    razon_social        VARCHAR(100) NOT NULL,
    direccion_fiscal    VARCHAR(150) NOT NULL,
    telefono            VARCHAR(20),
    correo_electronico  VARCHAR(100) UNIQUE,
    persona_contacto    VARCHAR(100),
    estado              VARCHAR(15) NOT NULL DEFAULT 'Activo',
    CONSTRAINT ck_clientes_estado
        CHECK (estado IN ('Activo', 'Inactivo'))
);

CREATE TABLE tecnicos (
    id_tecnico          VARCHAR(20) PRIMARY KEY,
    nombre_apellidos    VARCHAR(100) NOT NULL,
    especialidad        VARCHAR(60),
    telefono            VARCHAR(20),
    correo_electronico  VARCHAR(100) UNIQUE,
    estado              VARCHAR(15) NOT NULL DEFAULT 'Activo',
    CONSTRAINT ck_tecnicos_estado
        CHECK (estado IN ('Activo', 'Inactivo'))
);

-- RN-01: numero_serie garantiza la unicidad global de cada equipo mediante PRIMARY KEY.
CREATE TABLE equipos_impresoras (
    numero_serie        VARCHAR(30) PRIMARY KEY,
    marca               VARCHAR(40) NOT NULL,
    modelo              VARCHAR(60) NOT NULL,
    condicion           VARCHAR(20) NOT NULL,
    estado_operativo    VARCHAR(20) NOT NULL DEFAULT 'Disponible',
    CONSTRAINT ck_equipos_condicion
        CHECK (condicion IN ('Nuevo', 'Reacondicionado')),
    CONSTRAINT ck_equipos_estado
        CHECK (estado_operativo IN ('Disponible', 'Asignado', 'En reparacion', 'No Disponible'))
);

CREATE TABLE consumibles_repuestos (
    codigo_articulo     VARCHAR(20) PRIMARY KEY,
    nombre_descripcion  VARCHAR(100) NOT NULL,
    tipo                VARCHAR(20) NOT NULL,
    cantidad_stock      INT NOT NULL DEFAULT 0,
    umbral_seguridad    INT NOT NULL DEFAULT 0,
    coste_unitario      DECIMAL(10,2) NOT NULL,
    CONSTRAINT ck_articulos_tipo
        CHECK (tipo IN ('Consumible', 'Repuesto')),
    CONSTRAINT ck_articulos_stock
        CHECK (cantidad_stock >= 0),
    CONSTRAINT ck_articulos_umbral
        CHECK (umbral_seguridad >= 0),
    CONSTRAINT ck_articulos_coste
        CHECK (coste_unitario >= 0)
);

-- Tablas dependientes

CREATE TABLE contrato_renting (
    numero_contrato       VARCHAR(20) PRIMARY KEY,
    fecha_firma           DATE NOT NULL,
    fecha_inicio          DATE NOT NULL,
    fecha_vencimiento     DATE NOT NULL,
    cuota_fija_mensual    DECIMAL(10,2) NOT NULL,
    copias_incluidas      INT NOT NULL,
    precio_copia_excedida DECIMAL(6,4) NOT NULL,
    id_cliente            VARCHAR(20) NOT NULL,
    CONSTRAINT ck_contrato_fechas
        CHECK (fecha_vencimiento > fecha_inicio),
    CONSTRAINT ck_contrato_cuota
        CHECK (cuota_fija_mensual >= 0),
    CONSTRAINT ck_contrato_copias
        CHECK (copias_incluidas >= 0),
    CONSTRAINT ck_contrato_precio_exceso
        CHECK (precio_copia_excedida >= 0),
    CONSTRAINT fk_contrato_cliente
        FOREIGN KEY (id_cliente) REFERENCES clientes(id_cliente)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

-- RN-06: la fecha de desvinculacion nunca puede ser anterior a la de asignacion.
CREATE TABLE asignacion_equipo_contrato (
    id_asignacion         VARCHAR(20) PRIMARY KEY,
    fecha_asignacion      DATE NOT NULL,
    fecha_desvinculacion  DATE NULL,
    numero_contrato       VARCHAR(20) NOT NULL,
    numero_serie          VARCHAR(30) NOT NULL,
    CONSTRAINT ck_rn06_fechas_asignacion
        CHECK (fecha_desvinculacion IS NULL OR fecha_desvinculacion >= fecha_asignacion),
    CONSTRAINT fk_asignacion_contrato
        FOREIGN KEY (numero_contrato) REFERENCES contrato_renting(numero_contrato)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_asignacion_equipo
        FOREIGN KEY (numero_serie) REFERENCES equipos_impresoras(numero_serie)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

-- Desnormalizacion controlada (RI-10): persiste los importes liquidados en el momento de emision
-- para garantizar inmutabilidad historica ante futuras renovaciones de tarifa.
-- DAY(periodo) = 1 impide emitir dos facturas del mismo mes en dias distintos para el mismo contrato.
CREATE TABLE facturas_emitidas (
    numero_factura    VARCHAR(20) PRIMARY KEY,
    periodo           DATE NOT NULL,
    importe_fijo      DECIMAL(10,2) NOT NULL,
    copias_leidas     INT NOT NULL,
    copias_excedidas  INT NOT NULL DEFAULT 0,
    importe_variable  DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    importe_total     DECIMAL(10,2) NOT NULL,
    numero_contrato   VARCHAR(20) NOT NULL,
    CONSTRAINT ck_dia_facturacion_1
    	  CHECK(DAY(periodo) = 1),
    CONSTRAINT ak_factura_contrato_periodo
        UNIQUE (numero_contrato, periodo),
    CONSTRAINT ck_factura_fijo
        CHECK (importe_fijo >= 0),
    CONSTRAINT ck_factura_copias
        CHECK (copias_leidas >= 0),
    CONSTRAINT ck_factura_total
        CHECK (importe_total >= 0),
    CONSTRAINT fk_factura_contrato
        FOREIGN KEY (numero_contrato) REFERENCES contrato_renting(numero_contrato)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

-- Solo los partes en estado 'Cerrado' deben tener fecha_cierre informada.
CREATE TABLE partes_averia (
    codigo_parte        VARCHAR(20) PRIMARY KEY,
    fecha_apertura      DATE NOT NULL,
    fecha_cierre        DATE NULL,
    tipo_intervencion   VARCHAR(50) NOT NULL,
    descripcion_fallo   TEXT NOT NULL,
    estado              VARCHAR(20) NOT NULL DEFAULT 'Abierto',
    numero_serie        VARCHAR(30) NOT NULL,
    id_tecnico          VARCHAR(20) NOT NULL,
    CONSTRAINT ck_parte_estado
        CHECK (estado IN ('Abierto', 'En proceso', 'Cerrado')),
    CONSTRAINT ck_parte_fechas
        CHECK (fecha_cierre IS NULL OR fecha_cierre >= fecha_apertura),
    CONSTRAINT ck_parte_cierre_coherente
        CHECK ((estado = 'Cerrado' AND fecha_cierre IS NOT NULL)
            OR (estado <> 'Cerrado' AND fecha_cierre IS NULL)),
    CONSTRAINT fk_parte_equipo
        FOREIGN KEY (numero_serie) REFERENCES equipos_impresoras(numero_serie)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_parte_tecnico
        FOREIGN KEY (id_tecnico) REFERENCES tecnicos(id_tecnico)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE TABLE consumo_componentes (
    codigo_parte        VARCHAR(20) NOT NULL,
    codigo_articulo     VARCHAR(20) NOT NULL,
    cantidad_consumida  INT NOT NULL,
    fecha_asignacion    DATE NOT NULL,
    PRIMARY KEY (codigo_parte, codigo_articulo),
    CONSTRAINT ck_consumo_cantidad
        CHECK (cantidad_consumida > 0),
    CONSTRAINT fk_consumo_parte
        FOREIGN KEY (codigo_parte) REFERENCES partes_averia(codigo_parte)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_consumo_articulo
        FOREIGN KEY (codigo_articulo) REFERENCES consumibles_repuestos(codigo_articulo)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE TABLE lecturas_contadores (
    codigo_lectura      VARCHAR(20) PRIMARY KEY,
    fecha_hora_captura  DATETIME NOT NULL,
    valor_lectura       INT NOT NULL,
    numero_serie        VARCHAR(30) NOT NULL,
    id_tecnico          VARCHAR(20) NOT NULL,
    CONSTRAINT ck_lectura_valor
        CHECK (valor_lectura >= 0),
    CONSTRAINT fk_lectura_equipo
        FOREIGN KEY (numero_serie) REFERENCES equipos_impresoras(numero_serie)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_lectura_tecnico
        FOREIGN KEY (id_tecnico) REFERENCES tecnicos(id_tecnico)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE TABLE reclamaciones_averia (
    id_reclamacion       VARCHAR(20) PRIMARY KEY,
    fecha_reclamacion    DATE NOT NULL,
    motivo_descripcion   TEXT NOT NULL,
    estado               VARCHAR(20) NOT NULL DEFAULT 'Pendiente',
    nivel_gravedad       VARCHAR(10) NOT NULL,
    resolucion_adoptada  TEXT NULL,
    codigo_parte         VARCHAR(20) NOT NULL,
    CONSTRAINT ck_reclamacion_estado
        CHECK (estado IN ('Pendiente', 'En Revision', 'Resuelta')),
    CONSTRAINT ck_reclamacion_gravedad
        CHECK (nivel_gravedad IN ('Baja', 'Media', 'Alta')),
    CONSTRAINT ck_reclamacion_resolucion
        CHECK (estado <> 'Resuelta' OR (resolucion_adoptada IS NOT NULL AND TRIM(resolucion_adoptada) <> '')),
    CONSTRAINT fk_reclamacion_parte
        FOREIGN KEY (codigo_parte) REFERENCES partes_averia(codigo_parte)
        ON DELETE RESTRICT ON UPDATE CASCADE
);