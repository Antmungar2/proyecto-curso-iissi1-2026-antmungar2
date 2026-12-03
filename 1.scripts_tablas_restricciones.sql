-- ============================================================================
-- PROYECTO BACKSTAGE - GESTIÓN DEL FESTIVAL AZAHAR SOUND
-- Script 1: Tablas y restricciones declarativas (MariaDB)
-- Entregable 3 - IISSI-1
-- ============================================================================

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

DROP TABLE IF EXISTS ActuacionesArtistas;
DROP TABLE IF EXISTS Accesos;
DROP TABLE IF EXISTS MovimientosSaldo;
DROP TABLE IF EXISTS Productos;
DROP TABLE IF EXISTS Actuaciones;
DROP TABLE IF EXISTS Credenciales;
DROP TABLE IF EXISTS Incidencias;
DROP TABLE IF EXISTS PuntosVenta;
DROP TABLE IF EXISTS Escenarios;
DROP TABLE IF EXISTS TiposCredencial;
DROP TABLE IF EXISTS Profesionales;
DROP TABLE IF EXISTS Asistentes;
DROP TABLE IF EXISTS Artistas;
DROP TABLE IF EXISTS Zonas;
DROP TABLE IF EXISTS Ediciones;
DROP TABLE IF EXISTS Usuarios;

SET FOREIGN_KEY_CHECKS = 1;

-- ----------------------------------------------------------------------------
-- 1. TABLAS BASE
-- ----------------------------------------------------------------------------

-- R.F.03, R.F.06
CREATE TABLE Usuarios (
    usuarioId          INT          NOT NULL AUTO_INCREMENT,
    email              VARCHAR(150) NOT NULL,
    contrasenaHash     VARCHAR(255) NOT NULL,
    nombre             VARCHAR(100) NOT NULL,
    apellidos          VARCHAR(150) NOT NULL,
    documentoIdentidad VARCHAR(20)  NOT NULL,
    fechaNacimiento    DATE         NOT NULL,
    telefono           VARCHAR(20)  NULL,
    fechaAlta          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_usuario PRIMARY KEY (usuarioId),
    -- R.F.03
    CONSTRAINT uq_usuario_email UNIQUE (email),
    -- R.F.03, R.F.06
    CONSTRAINT uq_usuario_documento UNIQUE (documentoIdentidad),
    -- R.F.03
    CONSTRAINT chk_usuario_email CHECK (email LIKE '%_@_%._%')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.03, R.F.04, R.F.05, R.F.06, R.F.07, R.F.10
CREATE TABLE Asistentes (
    usuarioId INT NOT NULL,
    CONSTRAINT pk_asistente PRIMARY KEY (usuarioId),
    CONSTRAINT fk_asistente_usuario FOREIGN KEY (usuarioId)
        REFERENCES Usuarios (usuarioId) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.02, R.F.03, R.F.05, R.F.06, R.F.08, R.F.11, R.F.13
CREATE TABLE Profesionales (
    usuarioId    INT          NOT NULL,
    empresa      VARCHAR(150) NOT NULL,
    rolOperativo VARCHAR(40)  NULL,
    CONSTRAINT pk_profesional PRIMARY KEY (usuarioId),
    CONSTRAINT fk_profesional_usuario FOREIGN KEY (usuarioId)
        REFERENCES Usuarios (usuarioId) ON DELETE CASCADE,
    -- R.F.03, R.F.05
    CONSTRAINT chk_profesional_empresa CHECK (TRIM(empresa) <> ''),
    -- R.F.02, R.F.06, R.F.08, R.F.11, R.F.13
    CONSTRAINT chk_profesional_rol CHECK (
        rolOperativo IS NULL OR rolOperativo IN (
            'director_festival', 'responsable_programacion', 'control_recinto',
            'atencion_cliente', 'personal_punto_venta'
        )
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.01, R.F.04, R.F.05, R.F.10, R.F.11, R.F.13
CREATE TABLE Ediciones (
    edicionId       INT          NOT NULL AUTO_INCREMENT,
    nombre          VARCHAR(100) NOT NULL,
    anio            SMALLINT     NOT NULL,
    fechaInicio     DATE         NOT NULL,
    fechaFin        DATE         NOT NULL,
    aforoAutorizado INT          NOT NULL,
    CONSTRAINT pk_edicion PRIMARY KEY (edicionId),
    -- R.F.04, R.F.05, R.F.10
    CONSTRAINT uq_edicion_anio UNIQUE (anio),
    -- R.F.01, R.F.05, R.F.13
    CONSTRAINT chk_edicion_fechas CHECK (
        fechaInicio <= fechaFin AND YEAR(fechaInicio) = anio AND YEAR(fechaFin) = anio
    ),
    -- R.F.05, R.F.11
    CONSTRAINT chk_edicion_aforo CHECK (aforoAutorizado > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.01, R.F.11, R.F.12, R.F.13
CREATE TABLE Zonas (
    zonaId      INT          NOT NULL AUTO_INCREMENT,
    nombre      VARCHAR(100) NOT NULL,
    tipo        VARCHAR(30)  NOT NULL,
    aforoMaximo INT          NOT NULL,
    ubicacion   VARCHAR(200) NOT NULL,
    CONSTRAINT pk_zona PRIMARY KEY (zonaId),
    -- R.F.01, R.F.11, R.F.12, R.F.13
    CONSTRAINT uq_zona_nombre UNIQUE (nombre),
    -- R.F.11, R.F.12
    CONSTRAINT chk_zona_tipo CHECK (
        tipo IN ('recinto_general', 'publica', 'VIP', 'profesional')
    ),
    -- R.F.11
    CONSTRAINT chk_zona_aforo CHECK (aforoMaximo > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.01
CREATE TABLE Artistas (
    artistaId       INT          NOT NULL AUTO_INCREMENT,
    nombreArtistico VARCHAR(120) NOT NULL,
    generoMusical   VARCHAR(80)  NOT NULL,
    paisOrigen      VARCHAR(80)  NOT NULL,
    CONSTRAINT pk_artista PRIMARY KEY (artistaId),
    -- R.F.01
    CONSTRAINT uq_artista_nombre UNIQUE (nombreArtistico)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 2. PROGRAMACIÓN Y OPERATIVA DEL RECINTO
-- ----------------------------------------------------------------------------

-- R.F.01, R.F.02
CREATE TABLE Escenarios (
    escenarioId   INT          NOT NULL AUTO_INCREMENT,
    zonaId        INT          NOT NULL,
    responsableId INT          NULL,
    nombre        VARCHAR(100) NOT NULL,
    CONSTRAINT pk_escenario PRIMARY KEY (escenarioId),
    -- R.F.01, R.F.02
    CONSTRAINT uq_escenario_nombre UNIQUE (nombre),
    CONSTRAINT fk_escenario_zona FOREIGN KEY (zonaId) REFERENCES Zonas (zonaId),
    CONSTRAINT fk_escenario_responsable FOREIGN KEY (responsableId) REFERENCES Profesionales (usuarioId)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.01, R.F.02
CREATE TABLE Actuaciones (
    actuacionId     INT         NOT NULL AUTO_INCREMENT,
    escenarioId     INT         NOT NULL,
    edicionId       INT         NOT NULL,
    fechaHoraInicio DATETIME    NOT NULL,
    fechaHoraFin    DATETIME    NOT NULL,
    esCabezaCartel  BOOLEAN     NOT NULL DEFAULT FALSE,
    estado          VARCHAR(20) NOT NULL DEFAULT 'programada',
    CONSTRAINT pk_actuacion PRIMARY KEY (actuacionId),
    CONSTRAINT fk_actuacion_escenario FOREIGN KEY (escenarioId) REFERENCES Escenarios (escenarioId),
    CONSTRAINT fk_actuacion_edicion FOREIGN KEY (edicionId) REFERENCES Ediciones (edicionId),
    -- R.F.01, R.F.02
    CONSTRAINT chk_actuacion_duracion CHECK (
        fechaHoraFin BETWEEN fechaHoraInicio + INTERVAL 30 MINUTE
                         AND fechaHoraInicio + INTERVAL 180 MINUTE
    ),
    -- R.F.01, R.F.02
    CONSTRAINT chk_actuacion_franja CHECK (
        TIME(fechaHoraInicio) >= '12:00:00' OR TIME(fechaHoraInicio) < '06:00:00'
    ),
    -- R.F.01, R.F.02
    CONSTRAINT chk_actuacion_estado CHECK (
        estado IN ('programada', 'realizada', 'cancelada')
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.01
CREATE TABLE ActuacionesArtistas (
    actuacionArtistaId INT NOT NULL AUTO_INCREMENT,
    actuacionId        INT NOT NULL,
    artistaId          INT NOT NULL,
    CONSTRAINT pk_actuacion_artista PRIMARY KEY (actuacionArtistaId),
    -- R.F.01
    CONSTRAINT uq_actuacion_artista UNIQUE (actuacionId, artistaId),
    CONSTRAINT fk_act_art_actuacion FOREIGN KEY (actuacionId)
        REFERENCES Actuaciones (actuacionId) ON DELETE CASCADE,
    CONSTRAINT fk_act_art_artista FOREIGN KEY (artistaId)
        REFERENCES Artistas (artistaId)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.13
CREATE TABLE Incidencias (
    incidenciaId  INT         NOT NULL AUTO_INCREMENT,
    edicionId     INT         NOT NULL,
    fechaHora     DATETIME    NOT NULL,
    zonaId        INT         NOT NULL,
    tipo          VARCHAR(20) NOT NULL,
    gravedad      VARCHAR(20) NOT NULL,
    descripcion   TEXT        NOT NULL,
    registradorId INT         NOT NULL,
    CONSTRAINT pk_incidencia PRIMARY KEY (incidenciaId),
    CONSTRAINT fk_incidencia_edicion FOREIGN KEY (edicionId) REFERENCES Ediciones (edicionId),
    CONSTRAINT fk_incidencia_zona FOREIGN KEY (zonaId) REFERENCES Zonas (zonaId),
    CONSTRAINT fk_incidencia_registrador FOREIGN KEY (registradorId) REFERENCES Profesionales (usuarioId),
    -- R.F.13
    CONSTRAINT chk_incidencia_tipo CHECK (tipo IN ('sanitaria', 'seguridad', 'tecnica')),
    -- R.F.13
    CONSTRAINT chk_incidencia_gravedad CHECK (gravedad IN ('leve', 'grave', 'muy_grave')),
    -- R.F.13
    CONSTRAINT chk_incidencia_descripcion CHECK (TRIM(descripcion) <> '')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 3. CREDENCIALES Y CONTROL DE ACCESOS
-- ----------------------------------------------------------------------------

-- R.F.03, R.F.04, R.F.05, R.F.10, R.F.11, R.F.12
CREATE TABLE TiposCredencial (
    tipoCredencialId INT          NOT NULL AUTO_INCREMENT,
    edicionId        INT          NOT NULL,
    nombre           VARCHAR(100) NOT NULL,
    destinatario     VARCHAR(20)  NOT NULL,
    fechaValidez     DATE         NULL,
    perfilAcceso     VARCHAR(20)  NOT NULL,
    precioActual     DECIMAL(8,2) NOT NULL,
    cupoMaximo       INT          NOT NULL,
    CONSTRAINT pk_tipo_credencial PRIMARY KEY (tipoCredencialId),
    -- R.F.03, R.F.04
    CONSTRAINT uq_tipo_credencial UNIQUE (edicionId, nombre),
    CONSTRAINT fk_tipo_edicion FOREIGN KEY (edicionId) REFERENCES Ediciones (edicionId),
    -- R.F.04, R.F.05, R.F.10
    CONSTRAINT chk_tipo_destinatario CHECK (destinatario IN ('publico', 'profesional')),
    -- R.F.11, R.F.12
    CONSTRAINT chk_tipo_perfil CHECK (perfilAcceso IN ('general', 'VIP', 'operativo', 'completo')),
    -- R.F.05, R.F.12
    CONSTRAINT chk_tipo_perfil_publico CHECK (
        destinatario = 'profesional' OR perfilAcceso IN ('general', 'VIP')
    ),
    -- R.F.04
    CONSTRAINT chk_tipo_precio CHECK (
        (destinatario = 'publico' AND precioActual > 0.00)
        OR (destinatario = 'profesional' AND precioActual = 0.00)
    ),
    -- R.F.04, R.F.05
    CONSTRAINT chk_tipo_cupo CHECK (cupoMaximo > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.03, R.F.04, R.F.05, R.F.06, R.F.07, R.F.10, R.F.12
CREATE TABLE Credenciales (
    credencialId                 INT          NOT NULL AUTO_INCREMENT,
    codigo                       VARCHAR(30)  NOT NULL,
    tipoCredencialId             INT          NOT NULL,
    titularId                    INT          NOT NULL,
    compradorId                  INT          NULL,
    fechaHoraEmision             DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    precioPagado                 DECIMAL(8,2) NOT NULL,
    estado                       VARCHAR(20)  NOT NULL DEFAULT 'emitida',
    fechaHoraPrimerCanje         DATETIME     NULL,
    adultoResponsableId          INT          NULL,
    urlAutorizacionMenor         VARCHAR(255) NULL,
    nfcActual                    VARCHAR(50)  NULL,
    estadoPulsera                VARCHAR(20)  NULL,
    fechaHoraAsignacionPulsera   DATETIME     NULL,
    fechaHoraBloqueoPulsera      DATETIME     NULL,
    fechaHoraSolicitudDevolucion DATETIME     NULL,
    importeDevolucion            DECIMAL(8,2) NULL,
    tramitadorDevolucionId       INT          NULL,
    fechaHoraPagoDevolucion      DATETIME     NULL,
    CONSTRAINT pk_credencial PRIMARY KEY (credencialId),
    -- R.F.03, R.F.07, R.F.12
    CONSTRAINT uq_credencial_codigo UNIQUE (codigo),
    -- R.F.03, R.F.12
    CONSTRAINT uq_credencial_nfc UNIQUE (nfcActual),
    CONSTRAINT fk_credencial_tipo FOREIGN KEY (tipoCredencialId) REFERENCES TiposCredencial (tipoCredencialId),
    CONSTRAINT fk_credencial_titular FOREIGN KEY (titularId) REFERENCES Usuarios (usuarioId),
    CONSTRAINT fk_credencial_comprador FOREIGN KEY (compradorId) REFERENCES Asistentes (usuarioId),
    CONSTRAINT fk_credencial_adulto FOREIGN KEY (adultoResponsableId) REFERENCES Usuarios (usuarioId),
    CONSTRAINT fk_credencial_tramitador FOREIGN KEY (tramitadorDevolucionId) REFERENCES Profesionales (usuarioId),
    -- R.F.04
    CONSTRAINT chk_credencial_precio CHECK (precioPagado >= 0.00),
    -- R.F.03, R.F.04, R.F.05, R.F.06
    CONSTRAINT chk_credencial_estado CHECK (estado IN ('emitida', 'canjeada', 'anulada')),
    -- R.F.03, R.F.07, R.F.12
    CONSTRAINT chk_credencial_estado_pulsera CHECK (
        estadoPulsera IS NULL OR estadoPulsera IN ('activa', 'bloqueada')
    ),
    -- R.F.06
    CONSTRAINT chk_credencial_adulto_distinto CHECK (
        adultoResponsableId IS NULL OR adultoResponsableId <> titularId
    ),
    -- R.F.03, R.F.12
    CONSTRAINT chk_credencial_canje CHECK (
        (estado = 'emitida'  AND fechaHoraPrimerCanje IS NULL     AND nfcActual IS NULL)
        OR (estado = 'canjeada' AND fechaHoraPrimerCanje IS NOT NULL AND nfcActual IS NOT NULL)
        OR (estado = 'anulada'  AND (nfcActual IS NULL OR estadoPulsera = 'bloqueada'))
    ),
    -- R.F.03, R.F.12
    CONSTRAINT chk_credencial_pulsera CHECK (
        (nfcActual IS NULL AND estadoPulsera IS NULL
         AND fechaHoraAsignacionPulsera IS NULL AND fechaHoraBloqueoPulsera IS NULL)
        OR (nfcActual IS NOT NULL AND estadoPulsera IS NOT NULL AND fechaHoraAsignacionPulsera IS NOT NULL
            AND ((estadoPulsera = 'activa' AND fechaHoraBloqueoPulsera IS NULL)
                 OR (estadoPulsera = 'bloqueada' AND fechaHoraBloqueoPulsera IS NOT NULL
                     AND fechaHoraBloqueoPulsera >= fechaHoraAsignacionPulsera)))
    ),
    -- R.F.07, R.F.10
    CONSTRAINT chk_credencial_devolucion CHECK (
        (fechaHoraSolicitudDevolucion IS NULL AND importeDevolucion IS NULL
         AND tramitadorDevolucionId IS NULL AND fechaHoraPagoDevolucion IS NULL)
        OR (fechaHoraSolicitudDevolucion IS NOT NULL AND importeDevolucion IS NOT NULL
            AND importeDevolucion > 0.00 AND tramitadorDevolucionId IS NOT NULL
            AND (fechaHoraPagoDevolucion IS NULL OR fechaHoraPagoDevolucion >= fechaHoraSolicitudDevolucion))
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.11, R.F.12
CREATE TABLE Accesos (
    accesoId         INT          NOT NULL AUTO_INCREMENT,
    credencialId     INT          NULL,
    zonaId           INT          NOT NULL,
    fechaHora        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tipoMovimiento   VARCHAR(20)  NOT NULL,
    validadorId      INT          NOT NULL,
    resultado        VARCHAR(20)  NOT NULL,
    motivoDenegacion VARCHAR(255) NULL,
    CONSTRAINT pk_acceso PRIMARY KEY (accesoId),
    CONSTRAINT fk_acceso_credencial FOREIGN KEY (credencialId) REFERENCES Credenciales (credencialId),
    CONSTRAINT fk_acceso_zona FOREIGN KEY (zonaId) REFERENCES Zonas (zonaId),
    CONSTRAINT fk_acceso_validador FOREIGN KEY (validadorId) REFERENCES Profesionales (usuarioId),
    -- R.F.11, R.F.12
    CONSTRAINT chk_acceso_tipo CHECK (tipoMovimiento IN ('entrada', 'salida')),
    -- R.F.11, R.F.12
    CONSTRAINT chk_acceso_resultado CHECK (resultado IN ('permitido', 'denegado')),
    -- R.F.12
    CONSTRAINT chk_acceso_motivo CHECK (
        (resultado = 'permitido' AND motivoDenegacion IS NULL)
        OR (resultado = 'denegado' AND motivoDenegacion IS NOT NULL AND TRIM(motivoDenegacion) <> '')
    ),
    -- R.F.12
    CONSTRAINT chk_acceso_desconocida CHECK (
        credencialId IS NOT NULL OR resultado = 'denegado'
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 4. PUNTOS DE VENTA Y SISTEMA CASHLESS
-- ----------------------------------------------------------------------------

-- R.F.07, R.F.08, R.F.09
CREATE TABLE PuntosVenta (
    puntoVentaId  INT          NOT NULL AUTO_INCREMENT,
    edicionId     INT          NOT NULL,
    nombre        VARCHAR(100) NOT NULL,
    tipo          VARCHAR(20)  NOT NULL,
    zonaId        INT          NOT NULL,
    responsableId INT          NOT NULL,
    CONSTRAINT pk_punto_venta PRIMARY KEY (puntoVentaId),
    -- R.F.07, R.F.08, R.F.09
    CONSTRAINT uq_punto_venta UNIQUE (edicionId, nombre),
    CONSTRAINT fk_pv_edicion FOREIGN KEY (edicionId) REFERENCES Ediciones (edicionId),
    CONSTRAINT fk_pv_zona FOREIGN KEY (zonaId) REFERENCES Zonas (zonaId),
    CONSTRAINT fk_pv_responsable FOREIGN KEY (responsableId) REFERENCES Profesionales (usuarioId),
    -- R.F.07, R.F.08, R.F.09
    CONSTRAINT chk_punto_venta_tipo CHECK (tipo IN ('barra', 'food_truck', 'tienda'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.07, R.F.08, R.F.09
CREATE TABLE Productos (
    productoId      INT          NOT NULL AUTO_INCREMENT,
    puntoVentaId    INT          NOT NULL,
    nombre          VARCHAR(100) NOT NULL,
    categoria       VARCHAR(20)  NOT NULL,
    precioActual    DECIMAL(8,2) NOT NULL,
    llevaAlcohol    BOOLEAN      NOT NULL DEFAULT FALSE,
    stockDisponible INT          NOT NULL,
    stockMinimo     INT          NOT NULL,
    CONSTRAINT pk_producto PRIMARY KEY (productoId),
    -- R.F.07, R.F.08, R.F.09
    CONSTRAINT uq_producto_pv_nombre UNIQUE (puntoVentaId, nombre),
    CONSTRAINT fk_producto_pv FOREIGN KEY (puntoVentaId) REFERENCES PuntosVenta (puntoVentaId),
    -- R.F.08, R.F.09
    CONSTRAINT chk_producto_categoria CHECK (categoria IN ('bebida', 'comida', 'merchandising')),
    -- R.F.08
    CONSTRAINT chk_producto_precio CHECK (precioActual > 0.00),
    -- R.F.09
    CONSTRAINT chk_producto_stock CHECK (stockDisponible >= 0 AND stockMinimo >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- R.F.07, R.F.08, R.F.09, R.F.10
CREATE TABLE MovimientosSaldo (
    movimientoId   INT          NOT NULL AUTO_INCREMENT,
    credencialId   INT          NOT NULL,
    fechaHora      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tipoMovimiento VARCHAR(20)  NOT NULL,
    importe        DECIMAL(8,2) NOT NULL,
    canalRecarga   VARCHAR(20)  NULL,
    productoId     INT          NULL,
    cantidad       INT          NULL,
    precioUnitario DECIMAL(8,2) NULL,
    vendedorId     INT          NULL,
    CONSTRAINT pk_movimiento PRIMARY KEY (movimientoId),
    CONSTRAINT fk_mov_credencial FOREIGN KEY (credencialId) REFERENCES Credenciales (credencialId),
    CONSTRAINT fk_mov_producto FOREIGN KEY (productoId) REFERENCES Productos (productoId),
    CONSTRAINT fk_mov_vendedor FOREIGN KEY (vendedorId) REFERENCES Profesionales (usuarioId),
    -- R.F.07, R.F.08, R.F.10
    CONSTRAINT chk_movimiento_tipo CHECK (tipoMovimiento IN ('recarga', 'consumo')),
    -- R.F.07
    CONSTRAINT chk_movimiento_canal CHECK (
        canalRecarga IS NULL OR canalRecarga IN ('web', 'punto_recarga')
    ),
    -- R.F.07, R.F.08, R.F.09
    CONSTRAINT chk_movimiento_coherencia CHECK (
        (tipoMovimiento = 'recarga' AND canalRecarga IS NOT NULL
         AND importe BETWEEN 5.00 AND 200.00
         AND productoId IS NULL AND cantidad IS NULL AND precioUnitario IS NULL AND vendedorId IS NULL)
        OR (tipoMovimiento = 'consumo' AND canalRecarga IS NULL
            AND productoId IS NOT NULL AND cantidad IS NOT NULL AND cantidad > 0
            AND precioUnitario IS NOT NULL AND precioUnitario > 0.00 AND vendedorId IS NOT NULL
            AND ROUND(importe, 2) = ROUND(cantidad * precioUnitario, 2))
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
