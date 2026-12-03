-- ============================================================================
-- PROYECTO BACKSTAGE - GESTIÓN DEL FESTIVAL AZAHAR SOUND
-- Script 4: Triggers asociados a las reglas de negocio (MariaDB)
-- Entregable 3 - IISSI-1
-- ============================================================================
-- Se ejecuta después de los Scripts 1 y 2 (los triggers usan funciones del
-- Script 2) y antes del Script 5, cuyos datos cumplen todas las reglas. Las
-- pruebas del final se ejecutan después del Script 5.
--
-- Cada trigger implementa una regla de negocio (R.N.) que no se puede
-- comprobar con un CHECK porque necesita consultar otras filas u otras tablas.
--
--   R.N.01  trg_rn01_actuacion_bi          Actuacion        BEFORE INSERT
--   R.N.02  trg_rn02_credencial_bi         Credencial       BEFORE INSERT
--   R.N.03  trg_rn03_credencial_bi         Credencial       BEFORE INSERT
--   R.N.04  trg_rn04_credencial_bi         Credencial       BEFORE INSERT
--   R.N.05  trg_rn05_credencial_bu         Credencial       BEFORE UPDATE
--   R.N.06  trg_rn06_movimiento_saldo_bi   MovimientoSaldo  BEFORE INSERT
--   R.N.07  trg_rn07_movimiento_saldo_bi   MovimientoSaldo  BEFORE INSERT
--   R.N.08  trg_rn08_movimiento_saldo_bi   MovimientoSaldo  BEFORE INSERT
--   R.N.09  trg_rn09_credencial_bu         Credencial       BEFORE UPDATE
--   R.N.10  trg_rn10_acceso_bi             Acceso           BEFORE INSERT
--   R.N.11  trg_rn11_credencial_bu         Credencial       BEFORE UPDATE
-- ============================================================================

SET NAMES utf8mb4;

-- Limpieza previa para permitir reejecución limpia
DROP TRIGGER IF EXISTS trg_rn01_actuacion_bi;
DROP TRIGGER IF EXISTS trg_rn02_credencial_bi;
DROP TRIGGER IF EXISTS trg_rn03_credencial_bi;
DROP TRIGGER IF EXISTS trg_rn04_credencial_bi;
DROP TRIGGER IF EXISTS trg_rn05_credencial_bu;
DROP TRIGGER IF EXISTS trg_rn06_movimiento_saldo_bi;
DROP TRIGGER IF EXISTS trg_rn07_movimiento_saldo_bi;
DROP TRIGGER IF EXISTS trg_rn08_movimiento_saldo_bi;
DROP TRIGGER IF EXISTS trg_rn09_credencial_bu;
DROP TRIGGER IF EXISTS trg_rn10_acceso_bi;
DROP TRIGGER IF EXISTS trg_rn11_credencial_bu;

DELIMITER //

-- ----------------------------------------------------------------------------
-- R.N.01: una actuación cae entera dentro de una jornada de su edición (de
-- 12:00 a 06:00 del día siguiente) y no se solapa con otra del mismo
-- escenario, dejando al menos 30 minutos para el cambio. Las canceladas no
-- cuentan. (La duración y la hora de inicio ya las comprueban los CHECK
-- chk_actuacion_duracion y chk_actuacion_franja_horaria del Script 1.)
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn01_actuacion_bi
BEFORE INSERT ON Actuacion
FOR EACH ROW
BEGIN
    DECLARE v_jornada DATE;
    DECLARE v_inicioEdicion DATE;
    DECLARE v_finEdicion DATE;
    DECLARE n INT;

    -- Día de la jornada: como las jornadas empiezan a las 12:00, basta con
    -- restar 12 horas a la hora de inicio (la 01:00 del sábado es del viernes)
    SET v_jornada = DATE(NEW.fechaHoraInicio - INTERVAL 12 HOUR);

    SELECT fechaInicio, fechaFin INTO v_inicioEdicion, v_finEdicion
    FROM Edicion
    WHERE idEdicion = NEW.edicionId;

    IF v_jornada < v_inicioEdicion OR v_jornada > v_finEdicion
       OR NEW.fechaHoraFin > TIMESTAMP(v_jornada + INTERVAL 1 DAY, '06:00:00') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
            'Error (R.N.01): La actuación debe caer entera dentro de una jornada de su edición.';
    END IF;

    SET n = (SELECT COUNT(*)
             FROM Actuacion
             WHERE escenarioId = NEW.escenarioId
               AND estado <> 'cancelada'
               AND NEW.fechaHoraInicio < fechaHoraFin + INTERVAL 30 MINUTE
               AND fechaHoraInicio < NEW.fechaHoraFin + INTERVAL 30 MINUTE);

    IF NEW.estado <> 'cancelada' AND n > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
            'Error (R.N.01): Se solapa con otra actuación del escenario o deja menos de 30 minutos para el cambio.';
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.02: no se emiten más credenciales de un tipo cuando su cupo de
-- credenciales no anuladas está agotado. (Precio y cupo válidos ya los
-- comprueban los CHECK chk_tipo_credencial_precio y chk_tipo_credencial_cupo.)
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn02_credencial_bi
BEFORE INSERT ON Credencial
FOR EACH ROW
BEGIN
    IF NEW.estado <> 'anulada' AND fn_plazas_disponibles_tipo(NEW.tipoCredencialId) <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
            'Error (R.N.02): Cupo agotado: no se pueden emitir más credenciales de este tipo.';
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.03: un comprador no puede tener más de 4 entradas no anuladas para la
-- misma edición. Las acreditaciones no tienen comprador y no cuentan.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn03_credencial_bi
BEFORE INSERT ON Credencial
FOR EACH ROW
BEGIN
    DECLARE v_edicion INT;
    DECLARE n INT;

    IF NEW.compradorId IS NOT NULL AND NEW.estado <> 'anulada' THEN
        SELECT edicionId INTO v_edicion
        FROM TipoCredencial
        WHERE idTipoCredencial = NEW.tipoCredencialId;

        SET n = (SELECT COUNT(*)
                 FROM Credencial c
                 JOIN TipoCredencial t ON t.idTipoCredencial = c.tipoCredencialId
                 WHERE c.compradorId = NEW.compradorId
                   AND t.edicionId = v_edicion
                   AND c.estado <> 'anulada');

        IF n >= 4 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.03): Un comprador no puede tener más de 4 entradas no anuladas en la misma edición.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.04: no se emite una credencial si alguna de las jornadas que cubre ya
-- ha llegado al aforo autorizado de la edición. En cada jornada cuentan las
-- credenciales no anuladas sin fecha (abonos y acreditaciones, que valen para
-- todas) y las entradas de ese día.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn04_credencial_bi
BEFORE INSERT ON Credencial
FOR EACH ROW
BEGIN
    DECLARE v_edicion INT;
    DECLARE v_validez DATE;
    DECLARE v_aforo INT;
    DECLARE v_sinFecha INT;
    DECLARE v_deDia INT;

    IF NEW.estado <> 'anulada' THEN
        SELECT t.edicionId, t.fechaValidez, e.aforoAutorizado
        INTO v_edicion, v_validez, v_aforo
        FROM TipoCredencial t
        JOIN Edicion e ON e.idEdicion = t.edicionId
        WHERE t.idTipoCredencial = NEW.tipoCredencialId;

        -- Abonos y acreditaciones: ocupan plaza en todas las jornadas
        SET v_sinFecha = (SELECT COUNT(*)
                          FROM Credencial c
                          JOIN TipoCredencial t ON t.idTipoCredencial = c.tipoCredencialId
                          WHERE t.edicionId = v_edicion
                            AND t.fechaValidez IS NULL
                            AND c.estado <> 'anulada');

        -- Entradas de día: las de su jornada o, si la nueva credencial vale
        -- para todas las jornadas, las de la jornada con más entradas
        SET v_deDia = (SELECT COALESCE(MAX(total), 0)
                       FROM (SELECT COUNT(*) AS total
                             FROM Credencial c
                             JOIN TipoCredencial t ON t.idTipoCredencial = c.tipoCredencialId
                             WHERE t.edicionId = v_edicion
                               AND t.fechaValidez IS NOT NULL
                               AND (v_validez IS NULL OR t.fechaValidez = v_validez)
                               AND c.estado <> 'anulada'
                             GROUP BY t.fechaValidez) AS entradasPorJornada);

        IF v_sinFecha + v_deDia >= v_aforo THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.04): Aforo completo: se superaría el aforo autorizado de la jornada.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.05: en el canje, si el titular tiene menos de 16 años el primer día de
-- validez de su credencial, tiene que constar un adulto responsable de al
-- menos 18 años y la autorización firmada.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn05_credencial_bu
BEFORE UPDATE ON Credencial
FOR EACH ROW
BEGIN
    DECLARE v_primerDia DATE;

    IF OLD.estado = 'emitida' AND NEW.estado = 'canjeada' THEN
        -- Primer día de validez: la fecha del tipo o, si vale para todas, la primera jornada
        SELECT COALESCE(t.fechaValidez, e.fechaInicio) INTO v_primerDia
        FROM TipoCredencial t
        JOIN Edicion e ON e.idEdicion = t.edicionId
        WHERE t.idTipoCredencial = NEW.tipoCredencialId;

        IF fn_edad_usuario_en_fecha(NEW.titularId, v_primerDia) < 16 THEN
            IF NEW.adultoResponsableId IS NULL OR NEW.urlAutorizacionMenor IS NULL THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                    'Error (R.N.05): Un menor de 16 años necesita un adulto responsable y la autorización firmada para el canje.';
            END IF;

            IF fn_edad_usuario_en_fecha(NEW.adultoResponsableId, v_primerDia) < 18 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                    'Error (R.N.05): El adulto responsable debe tener al menos 18 años.';
            END IF;
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.06: para pagar con la pulsera, la credencial tiene que estar canjeada y
-- con su pulsera activa, y el consumo no puede dejar el saldo en negativo.
-- (Las recargas de 5 a 200 € ya las comprueba el CHECK chk_movimiento_coherencia.)
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn06_movimiento_saldo_bi
BEFORE INSERT ON MovimientoSaldo
FOR EACH ROW
BEGIN
    DECLARE v_estado VARCHAR(20);
    DECLARE v_estadoPulsera VARCHAR(20);

    IF NEW.tipoMovimiento = 'consumo' THEN
        SELECT estado, estadoPulsera INTO v_estado, v_estadoPulsera
        FROM Credencial
        WHERE codigo = NEW.credencialId;

        IF v_estado <> 'canjeada' OR v_estadoPulsera <> 'activa' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.06): Para consumir, la credencial debe estar canjeada y con su pulsera activa.';
        END IF;

        IF NEW.importe > fn_saldo_disponible(NEW.credencialId) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.06): Saldo insuficiente: el consumo dejaría el saldo en negativo.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.07: no se vende alcohol a un titular que tenga menos de 18 años en la
-- fecha del consumo.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn07_movimiento_saldo_bi
BEFORE INSERT ON MovimientoSaldo
FOR EACH ROW
BEGIN
    DECLARE v_alcohol BOOLEAN;
    DECLARE v_titular VARCHAR(30);

    IF NEW.tipoMovimiento = 'consumo' THEN
        SELECT llevaAlcohol INTO v_alcohol
        FROM Producto
        WHERE idProducto = NEW.productoId;

        SELECT titularId INTO v_titular
        FROM Credencial
        WHERE codigo = NEW.credencialId;

        IF v_alcohol AND fn_edad_usuario_en_fecha(v_titular, DATE(NEW.fechaHora)) < 18 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.07): Prohibida la venta de alcohol a menores de 18 años.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.08: no se vende más cantidad de un producto que su stock disponible.
-- El trigger solo lo comprueba: el stock lo descuenta sp_registrar_consumo
-- (Script 2) al cobrar; si también lo descontara el trigger, se restaría dos
-- veces. (Cantidad positiva y stock no negativo: CHECK del Script 1.)
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn08_movimiento_saldo_bi
BEFORE INSERT ON MovimientoSaldo
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;

    IF NEW.tipoMovimiento = 'consumo' THEN
        SELECT stockDisponible INTO v_stock
        FROM Producto
        WHERE idProducto = NEW.productoId;

        IF NEW.cantidad > v_stock THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.08): No hay stock suficiente del producto para este consumo.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.09: la devolución del saldo se pide una sola vez por credencial, desde
-- que termina la última jornada de la edición (a las 06:00 del día siguiente)
-- y por todo el saldo, sin comisiones.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn09_credencial_bu
BEFORE UPDATE ON Credencial
FOR EACH ROW
BEGIN
    DECLARE v_finEdicion DATE;

    -- Una vez pedida, la solicitud no se repite ni cambia
    IF OLD.fechaHoraSolicitudDevolucion IS NOT NULL
       AND (NEW.fechaHoraSolicitudDevolucion IS NULL
            OR NEW.fechaHoraSolicitudDevolucion <> OLD.fechaHoraSolicitudDevolucion
            OR NEW.importeDevolucion <> OLD.importeDevolucion) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
            'Error (R.N.09): Solo se puede pedir una devolución por credencial.';
    END IF;

    -- Nueva solicitud
    IF OLD.fechaHoraSolicitudDevolucion IS NULL AND NEW.fechaHoraSolicitudDevolucion IS NOT NULL THEN
        SELECT e.fechaFin INTO v_finEdicion
        FROM TipoCredencial t
        JOIN Edicion e ON e.idEdicion = t.edicionId
        WHERE t.idTipoCredencial = NEW.tipoCredencialId;

        IF NEW.fechaHoraSolicitudDevolucion < TIMESTAMP(v_finEdicion + INTERVAL 1 DAY, '06:00:00') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.09): La devolución solo se puede pedir cuando ha terminado la última jornada.';
        END IF;

        IF NEW.importeDevolucion <> fn_saldo_actual(NEW.codigo) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.09): Se devuelve el saldo completo, sin comisiones ni importes parciales.';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.10: una entrada en una zona solo se permite si la credencial está
-- canjeada con su pulsera activa, su perfil de acceso permite ese tipo de zona
-- y la zona no ha llegado a su aforo. Todas las lecturas se guardan (R.I.12),
-- así que en lugar de dar error el trigger registra la lectura como
-- 'denegado' con el motivo. Las salidas se permiten siempre.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn10_acceso_bi
BEFORE INSERT ON Acceso
FOR EACH ROW
BEGIN
    DECLARE v_estado VARCHAR(20);
    DECLARE v_estadoPulsera VARCHAR(20);
    DECLARE v_perfil VARCHAR(20);
    DECLARE v_tipoZona VARCHAR(30);
    DECLARE v_aforo INT;

    IF NEW.tipoMovimiento = 'entrada' AND NEW.resultado = 'permitido' THEN
        SELECT c.estado, c.estadoPulsera, t.perfilAcceso
        INTO v_estado, v_estadoPulsera, v_perfil
        FROM Credencial c
        JOIN TipoCredencial t ON t.idTipoCredencial = c.tipoCredencialId
        WHERE c.codigo = NEW.credencialId;

        SELECT tipo, aforoMaximo INTO v_tipoZona, v_aforo
        FROM Zona
        WHERE idZona = NEW.zonaId;

        IF v_estado <> 'canjeada' OR v_estadoPulsera <> 'activa' THEN
            SET NEW.resultado = 'denegado';
            SET NEW.motivoDenegacion = 'R.N.10: credencial no canjeada o pulsera no activa';
        ELSEIF (v_tipoZona = 'VIP' AND v_perfil NOT IN ('VIP', 'completo'))
            OR (v_tipoZona = 'profesional' AND v_perfil NOT IN ('operativo', 'completo')) THEN
            SET NEW.resultado = 'denegado';
            SET NEW.motivoDenegacion = 'R.N.10: el perfil de acceso no permite entrar en esta zona';
        ELSEIF fn_ocupacion_zona(NEW.zonaId) >= v_aforo THEN
            SET NEW.resultado = 'denegado';
            SET NEW.motivoDenegacion = 'R.N.10: aforo completo';
        END IF;
    END IF;
END//

-- ----------------------------------------------------------------------------
-- R.N.11: una credencial anulada no se puede reactivar, y el titular solo se
-- puede cambiar mientras la credencial está emitida y sin movimientos de
-- saldo. (Que el código de la pulsera no lo tenga otra credencial lo
-- garantiza la restricción uq_credencial_nfc del Script 1.)
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_rn11_credencial_bu
BEFORE UPDATE ON Credencial
FOR EACH ROW
BEGIN
    DECLARE n INT;

    IF OLD.estado = 'anulada' AND NEW.estado <> 'anulada' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
            'Error (R.N.11): Una credencial anulada no se puede reactivar.';
    END IF;

    IF NEW.titularId <> OLD.titularId THEN
        SET n = (SELECT COUNT(*) FROM MovimientoSaldo WHERE credencialId = OLD.codigo);

        IF OLD.estado <> 'emitida' OR n > 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT =
                'Error (R.N.11): No se puede cambiar el titular tras el canje o tras registrar movimientos.';
        END IF;
    END IF;
END//

DELIMITER ;

-- ============================================================================
-- PRUEBAS (ejecutar después del Script 5)
-- ----------------------------------------------------------------------------
-- Van dentro de un comentario para que no se lancen al ejecutar el script:
-- para usarlas, se selecciona el texto entre /* y */ y se ejecuta.
--   * Cada trigger tiene al menos una prueba positiva y una negativa, con el
--     resultado esperado comentado.
--   * Las pruebas se ejecutan en orden dentro de una transacción, y el
--     ROLLBACK final deja los datos del Script 5 como estaban.
--   * Las negativas dan error a propósito: si el cliente se detiene en el
--     primer error, se pueden ejecutar una a una. Si la ejecución se queda a
--     medias, hay que terminar con ROLLBACK.
--
-- Datos del Script 5 que se usan (edición 2027):
--   CRD-2027-0101  Laura, Abono General, canjeada, 43,00 € de saldo
--   CRD-2027-0452  Javier, Abono VIP, canjeada, 103,00 € de saldo
--   CRD-2027-0889  Marta, Entrada Viernes, emitida (todavía sin canjear)
--   CRD-2027-0990  Martín (15 años), Abono General, canjeada, 23,00 € de saldo
--   CRD-2027-9004  Carlos, Acreditación Staff Completo, canjeada
--   Productos: 1 Cerveza 3,50 € (con alcohol), 2 Agua 2,00 € (stock 40), 4 Hamburguesa 9,00 €
--   Zonas: 1 Recinto general, 2 Carpa Alameda (pública), 3 Patio VIP
-- ============================================================================
/*
START TRANSACTION;

-- Usuarios de prueba (asistentes). Hugo tiene 15 años el 21/05/2027.
INSERT INTO Usuario (idUsuario, email, passwordHash, nombre, apellidos, documentoIdentidad,
                     fechaNacimiento, telefono, esAsistente, esProfesional) VALUES
('USR-T-01', 'lucia.torres@mail.com', '$2y$10$hashprueba000000000001', 'Lucía', 'Torres Gil',  '70000001A', '1998-02-10', '+34650000001', TRUE, FALSE),
('USR-T-02', 'pedro.alonso@mail.com', '$2y$10$hashprueba000000000002', 'Pedro', 'Alonso Ruiz', '70000002B', '1999-07-21', NULL,           TRUE, FALSE),
('USR-T-03', 'hugo.marin@mail.com',   '$2y$10$hashprueba000000000003', 'Hugo',  'Marín Peña',  '70000003C', '2011-05-22', NULL,           TRUE, FALSE),
('USR-T-04', 'ana.romero@mail.com',   '$2y$10$hashprueba000000000004', 'Ana',   'Romero León', '70000004D', '2000-11-05', NULL,           TRUE, FALSE);

-- ---------------------------------------------------------------------------
-- R.N.01 - trg_rn01_actuacion_bi
-- ---------------------------------------------------------------------------
-- P01.1 [positiva] En el Escenario Guadalquivir la actuación del viernes 21 acaba a las 21:30;
--       se programa otra de 22:00 a 23:00, justo 30 minutos después.
-- Esperado: OK.
INSERT INTO Actuacion (idActuacion, escenarioId, edicionId, fechaHoraInicio, fechaHoraFin, esCabezaCartel, estado)
VALUES (101, 2, 3, '2027-05-21 22:00:00', '2027-05-21 23:00:00', FALSE, 'programada');

-- P01.2 [negativa] Otra en el mismo escenario de 21:40 a 22:40: solo quedarían 10 minutos de cambio.
-- Esperado: ERROR «Error (R.N.01): Se solapa con otra actuación del escenario o deja menos de 30 minutos para el cambio.»
INSERT INTO Actuacion (idActuacion, escenarioId, edicionId, fechaHoraInicio, fechaHoraFin, esCabezaCartel, estado)
VALUES (102, 2, 3, '2027-05-21 21:40:00', '2027-05-21 22:40:00', FALSE, 'programada');

-- P01.3 [negativa] Sábado 22 de 05:00 a 06:30 en el Escenario Patio: se sale de la jornada del
--       viernes, que termina a las 06:00.
-- Esperado: ERROR «Error (R.N.01): La actuación debe caer entera dentro de una jornada de su edición.»
INSERT INTO Actuacion (idActuacion, escenarioId, edicionId, fechaHoraInicio, fechaHoraFin, esCabezaCartel, estado)
VALUES (103, 4, 3, '2027-05-22 05:00:00', '2027-05-22 06:30:00', FALSE, 'programada');

-- ---------------------------------------------------------------------------
-- R.N.02 - trg_rn02_credencial_bi
-- ---------------------------------------------------------------------------
-- Preparación: el cupo de «Entrada Viernes 2027», que tiene 1 entrada vendida, se baja a 2.
-- Esperado: OK.
UPDATE TipoCredencial SET cupoMaximo = 2 WHERE idTipoCredencial = 3;

-- P02.1 [positiva] Se vende la 2.ª entrada de viernes a Lucía.
-- Esperado: OK.
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado)
VALUES ('CRD-T-0201', 3, 'USR-T-01', 'USR-T-01', 45.00);

-- P02.2 [negativa] Se intenta vender otra a Pedro: el cupo está agotado.
-- Esperado: ERROR «Error (R.N.02): Cupo agotado: no se pueden emitir más credenciales de este tipo.»
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado)
VALUES ('CRD-T-0202', 3, 'USR-T-02', 'USR-T-02', 45.00);

-- Preparación: se restablece el cupo para las demás pruebas.
-- Esperado: OK.
UPDATE TipoCredencial SET cupoMaximo = 3000 WHERE idTipoCredencial = 3;

-- ---------------------------------------------------------------------------
-- R.N.03 - trg_rn03_credencial_bi
-- ---------------------------------------------------------------------------
-- P03.1 [positiva] Laura ya ha comprado 2 entradas de 2027 (la suya y la de Martín) y compra 2
--       abonos más, para Pedro y para Hugo: llega a 4.
-- Esperado: OK (se insertan las 2 filas).
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado) VALUES
('CRD-T-0301', 1, 'USR-T-02', 'USR-ASI-01', 75.00),
('CRD-T-0302', 1, 'USR-T-03', 'USR-ASI-01', 75.00);

-- P03.2 [negativa] Laura intenta comprar una 5.ª entrada de 2027, para Lucía.
-- Esperado: ERROR «Error (R.N.03): Un comprador no puede tener más de 4 entradas no anuladas en la misma edición.»
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado)
VALUES ('CRD-T-0303', 1, 'USR-T-01', 'USR-ASI-01', 75.00);

-- ---------------------------------------------------------------------------
-- R.N.04 - trg_rn04_credencial_bi
-- ---------------------------------------------------------------------------
-- Preparación: el aforo autorizado de 2027 se baja a 9 personas por jornada. El viernes, la
-- jornada más llena, ya tiene 8 plazas ocupadas (6 abonos y acreditaciones y 2 entradas de viernes).
-- Esperado: OK.
UPDATE Edicion SET aforoAutorizado = 9 WHERE idEdicion = 3;

-- P04.1 [positiva] Con 8 de las 9 plazas del viernes ocupadas, se vende una entrada de viernes a Ana.
-- Esperado: OK.
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado)
VALUES ('CRD-T-0401', 3, 'USR-T-04', 'USR-T-04', 45.00);

-- P04.2 [negativa] Con el viernes completo (9 de 9), se intenta vender a Lucía un abono general,
--       que incluye el viernes.
-- Esperado: ERROR «Error (R.N.04): Aforo completo: se superaría el aforo autorizado de la jornada.»
INSERT INTO Credencial (codigo, tipoCredencialId, titularId, compradorId, precioPagado)
VALUES ('CRD-T-0402', 1, 'USR-T-01', 'USR-T-01', 75.00);

-- Preparación: se restablece el aforo autorizado.
-- Esperado: OK.
UPDATE Edicion SET aforoAutorizado = 15000 WHERE idEdicion = 3;

-- ---------------------------------------------------------------------------
-- R.N.05 - trg_rn05_credencial_bu
-- ---------------------------------------------------------------------------
-- P05.1 [negativa] Se canjea el abono de Hugo (15 años, comprado en P03.1) sin adulto
--       responsable ni autorización.
-- Esperado: ERROR «Error (R.N.05): Un menor de 16 años necesita un adulto responsable y la autorización firmada para el canje.»
CALL sp_canjear_credencial('CRD-T-0302', 'NFC-T-0302');

-- P05.2 [negativa] Se registra como adulto responsable a Martín, que tiene 15 años, y se
--       vuelve a intentar el canje.
-- Esperado: OK.
UPDATE Credencial
SET adultoResponsableId = 'USR-MEN-01',
    urlAutorizacionMenor = 'https://azaharsound.es/docs/autorizacion_hugo_2027.pdf'
WHERE codigo = 'CRD-T-0302';
-- Esperado: ERROR «Error (R.N.05): El adulto responsable debe tener al menos 18 años.»
CALL sp_canjear_credencial('CRD-T-0302', 'NFC-T-0302');

-- P05.3 [positiva] Con Laura (28 años) como adulta responsable se permite el canje.
-- Esperado: OK.
UPDATE Credencial SET adultoResponsableId = 'USR-ASI-01' WHERE codigo = 'CRD-T-0302';
-- Esperado: OK.
CALL sp_canjear_credencial('CRD-T-0302', 'NFC-T-0302');

-- ---------------------------------------------------------------------------
-- R.N.06 - trg_rn06_movimiento_saldo_bi
-- ---------------------------------------------------------------------------
-- P06.1 [positiva] Martín tiene 23 € y se le cobran 2 hamburguesas (18 €): le quedan 5 €.
-- Esperado: OK.
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0601', 'CRD-2027-0990', '2027-05-21 22:00:00', 'consumo', 18.00, 4, 2, 9.00, 'USR-PV-01');

-- P06.2 [negativa] Otra hamburguesa (9 €) con solo 5 € de saldo.
-- Esperado: ERROR «Error (R.N.06): Saldo insuficiente: el consumo dejaría el saldo en negativo.»
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0602', 'CRD-2027-0990', '2027-05-21 22:10:00', 'consumo', 9.00, 4, 1, 9.00, 'USR-PV-01');

-- P06.3 [negativa] Marta intenta pagar un agua con su entrada, que todavía no ha canjeado.
-- Esperado: ERROR «Error (R.N.06): Para consumir, la credencial debe estar canjeada y con su pulsera activa.»
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0603', 'CRD-2027-0889', '2027-05-21 22:15:00', 'consumo', 2.00, 2, 1, 2.00, 'USR-PV-01');

-- ---------------------------------------------------------------------------
-- R.N.07 - trg_rn07_movimiento_saldo_bi
-- ---------------------------------------------------------------------------
-- P07.1 [negativa] Martín (15 años) pide una cerveza; tiene saldo suficiente (5 €).
-- Esperado: ERROR «Error (R.N.07): Prohibida la venta de alcohol a menores de 18 años.»
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0701', 'CRD-2027-0990', '2027-05-22 20:00:00', 'consumo', 3.50, 1, 1, 3.50, 'USR-PV-01');

-- P07.2 [positiva] Laura (28 años) pide la misma cerveza.
-- Esperado: OK.
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0702', 'CRD-2027-0101', '2027-05-22 20:00:00', 'consumo', 3.50, 1, 1, 3.50, 'USR-PV-01');

-- ---------------------------------------------------------------------------
-- R.N.08 - trg_rn08_movimiento_saldo_bi
-- ---------------------------------------------------------------------------
-- P08.1 [negativa] Javier (103 € de saldo) pide 41 aguas en la Barra Azahar, que solo tiene 40.
-- Esperado: ERROR «Error (R.N.08): No hay stock suficiente del producto para este consumo.»
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0801', 'CRD-2027-0452', '2027-05-21 23:00:00', 'consumo', 82.00, 2, 41, 2.00, 'USR-PV-01');

-- P08.2 [positiva] Javier compra las 40 aguas que quedan. (El trigger solo comprueba que haya
--       stock; el descuento lo hace sp_registrar_consumo.)
-- Esperado: OK.
INSERT INTO MovimientoSaldo (idMovimiento, credencialId, fechaHora, tipoMovimiento, importe,
                             productoId, cantidad, precioUnitario, vendedorId)
VALUES ('MOV-T-0802', 'CRD-2027-0452', '2027-05-21 23:00:00', 'consumo', 80.00, 2, 40, 2.00, 'USR-PV-01');

-- ---------------------------------------------------------------------------
-- R.N.09 - trg_rn09_credencial_bu
-- A Javier le quedan 23 € (103 € menos las 40 aguas de P08.2).
-- ---------------------------------------------------------------------------
-- P09.1 [negativa] Pide la devolución el 24/05/2027 a las 05:59, antes de que termine la última jornada.
-- Esperado: ERROR «Error (R.N.09): La devolución solo se puede pedir cuando ha terminado la última jornada.»
UPDATE Credencial
SET fechaHoraSolicitudDevolucion = '2027-05-24 05:59:00', importeDevolucion = 23.00,
    tramitadorDevolucionId = 'USR-ATC-01'
WHERE codigo = 'CRD-2027-0452';

-- P09.2 [negativa] La pide a las 06:00, pero solo por 20 €.
-- Esperado: ERROR «Error (R.N.09): Se devuelve el saldo completo, sin comisiones ni importes parciales.»
UPDATE Credencial
SET fechaHoraSolicitudDevolucion = '2027-05-24 06:00:00', importeDevolucion = 20.00,
    tramitadorDevolucionId = 'USR-ATC-01'
WHERE codigo = 'CRD-2027-0452';

-- P09.3 [positiva] La pide a las 06:00 por los 23 €.
-- Esperado: OK.
UPDATE Credencial
SET fechaHoraSolicitudDevolucion = '2027-05-24 06:00:00', importeDevolucion = 23.00,
    tramitadorDevolucionId = 'USR-ATC-01'
WHERE codigo = 'CRD-2027-0452';

-- P09.4 [negativa] Se intenta registrar una segunda solicitud el 26/05/2027.
-- Esperado: ERROR «Error (R.N.09): Solo se puede pedir una devolución por credencial.»
UPDATE Credencial SET fechaHoraSolicitudDevolucion = '2027-05-26 10:00:00' WHERE codigo = 'CRD-2027-0452';

-- ---------------------------------------------------------------------------
-- R.N.10 - trg_rn10_acceso_bi
-- El trigger no da error: guarda la lectura como «denegado» con el motivo. El resultado de
-- todas las lecturas se comprueba al final del grupo.
-- ---------------------------------------------------------------------------
-- P10.1 [negativa] Laura (abono general) intenta entrar en el Patio VIP.
-- Esperado: OK; la lectura queda «denegado» (perfil).
INSERT INTO Acceso (idAcceso, credencialId, zonaId, fechaHora, tipoMovimiento, validadorId, resultado)
VALUES ('ACC-T-1001', 'CRD-2027-0101', 3, '2027-05-21 21:00:00', 'entrada', 'USR-CTR-01', 'permitido');

-- P10.2 [positiva] Carlos (acreditación de staff con perfil completo) entra en el Patio VIP.
-- Esperado: OK; la lectura queda «permitido».
INSERT INTO Acceso (idAcceso, credencialId, zonaId, fechaHora, tipoMovimiento, validadorId, resultado)
VALUES ('ACC-T-1002', 'CRD-2027-9004', 3, '2027-05-21 21:05:00', 'entrada', 'USR-CTR-01', 'permitido');

-- P10.3 [negativa] Marta intenta entrar en el recinto con su entrada, que todavía no ha canjeado.
-- Esperado: OK; la lectura queda «denegado» (credencial no canjeada).
INSERT INTO Acceso (idAcceso, credencialId, zonaId, fechaHora, tipoMovimiento, validadorId, resultado)
VALUES ('ACC-T-1003', 'CRD-2027-0889', 1, '2027-05-21 21:10:00', 'entrada', 'USR-CTR-01', 'permitido');

-- Preparación: el aforo de la Carpa Alameda, vacía, se baja a 1 para probar el aforo completo.
-- Esperado: OK.
UPDATE Zona SET aforoMaximo = 1 WHERE idZona = 2;

-- P10.4 [positiva] Laura entra en la Carpa (0 de 1).
-- Esperado: OK; la lectura queda «permitido».
INSERT INTO Acceso (idAcceso, credencialId, zonaId, fechaHora, tipoMovimiento, validadorId, resultado)
VALUES ('ACC-T-1004', 'CRD-2027-0101', 2, '2027-05-21 21:30:00', 'entrada', 'USR-CTR-01', 'permitido');

-- P10.5 [negativa] Javier intenta entrar en la Carpa, que ya está llena (1 de 1).
-- Esperado: OK; la lectura queda «denegado» (aforo completo).
INSERT INTO Acceso (idAcceso, credencialId, zonaId, fechaHora, tipoMovimiento, validadorId, resultado)
VALUES ('ACC-T-1005', 'CRD-2027-0452', 2, '2027-05-21 21:35:00', 'entrada', 'USR-CTR-01', 'permitido');

-- Comprobación. Esperado: 1001 denegado (perfil), 1002 permitido, 1003 denegado (credencial no
-- canjeada o pulsera no activa), 1004 permitido y 1005 denegado (aforo completo).
SELECT idAcceso, credencialId, zonaId, resultado, motivoDenegacion
FROM Acceso
WHERE idAcceso LIKE 'ACC-T-%'
ORDER BY idAcceso;

-- ---------------------------------------------------------------------------
-- R.N.11 - trg_rn11_credencial_bu
-- ---------------------------------------------------------------------------
-- P11.1 [negativa] Se intenta cambiar el titular de la entrada de Laura, que ya está canjeada.
-- Esperado: ERROR «Error (R.N.11): No se puede cambiar el titular tras el canje o tras registrar movimientos.»
UPDATE Credencial SET titularId = 'USR-T-01' WHERE codigo = 'CRD-2027-0101';

-- P11.2 [positiva] La entrada de viernes de Ana (emitida y sin movimientos) pasa a Álvaro.
-- Esperado: OK.
UPDATE Credencial SET titularId = 'USR-PV-01' WHERE codigo = 'CRD-T-0401';

-- P11.3 [negativa] Se anula la entrada de viernes de Lucía y después se intenta reactivar.
-- Esperado: OK.
UPDATE Credencial SET estado = 'anulada' WHERE codigo = 'CRD-T-0201';
-- Esperado: ERROR «Error (R.N.11): Una credencial anulada no se puede reactivar.»
UPDATE Credencial SET estado = 'emitida' WHERE codigo = 'CRD-T-0201';

-- Fin de las pruebas: se deshacen todos los cambios, también los usuarios de prueba.
ROLLBACK;
*/
