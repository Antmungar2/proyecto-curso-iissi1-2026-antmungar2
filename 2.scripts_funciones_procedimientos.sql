-- ============================================================================
-- PROYECTO BACKSTAGE - GESTIÓN DEL FESTIVAL AZAHAR SOUND
-- Script 2: Funciones y procedimientos almacenados (MariaDB)
-- Entregable 3 - IISSI-1
-- ============================================================================

SET NAMES utf8mb4;

DROP FUNCTION IF EXISTS fn_saldo_actual;
DROP FUNCTION IF EXISTS fn_saldo_disponible;
DROP FUNCTION IF EXISTS fn_ocupacion_zona;
DROP FUNCTION IF EXISTS fn_edad_usuario_en_fecha;
DROP FUNCTION IF EXISTS fn_plazas_disponibles_tipo;

DROP PROCEDURE IF EXISTS sp_recargar_credencial;
DROP PROCEDURE IF EXISTS sp_canjear_credencial;
DROP PROCEDURE IF EXISTS sp_reponer_pulsera;
DROP PROCEDURE IF EXISTS sp_registrar_consumo;
DROP PROCEDURE IF EXISTS sp_productos_a_reponer;

DELIMITER //

-- ============================================================================
-- 1. FUNCIONES
-- ============================================================================

-- R.F.07, R.F.10: Saldo actual de una credencial (recargas - consumos - devolución pagada)
CREATE FUNCTION fn_saldo_actual(p_credencialId INT)
RETURNS DECIMAL(8,2)
READS SQL DATA
BEGIN
    DECLARE v_movimientos DECIMAL(8,2) DEFAULT 0.00;
    DECLARE v_devuelto    DECIMAL(8,2) DEFAULT 0.00;

    SELECT COALESCE(SUM(CASE
        WHEN tipoMovimiento = 'recarga' THEN importe
        WHEN tipoMovimiento = 'consumo' THEN -importe
        ELSE 0.00
    END), 0.00) INTO v_movimientos
    FROM MovimientosSaldo
    WHERE credencialId = p_credencialId;

    SELECT COALESCE(SUM(importeDevolucion), 0.00) INTO v_devuelto
    FROM Credenciales
    WHERE credencialId = p_credencialId
      AND fechaHoraPagoDevolucion IS NOT NULL;

    RETURN v_movimientos - v_devuelto;
END//

-- R.F.07: Saldo disponible para consumir (0.00 si hay devolución solicitada pendiente)
CREATE FUNCTION fn_saldo_disponible(p_credencialId INT)
RETURNS DECIMAL(8,2)
READS SQL DATA
BEGIN
    DECLARE v_solicitud DATETIME;
    DECLARE v_pago      DATETIME;

    SELECT fechaHoraSolicitudDevolucion, fechaHoraPagoDevolucion
    INTO v_solicitud, v_pago
    FROM Credenciales
    WHERE credencialId = p_credencialId;

    IF v_solicitud IS NOT NULL AND v_pago IS NULL THEN
        RETURN 0.00;
    END IF;

    RETURN fn_saldo_actual(p_credencialId);
END//

-- R.F.11: Ocupación actual en tiempo real de una zona (entradas - salidas permitidas)
CREATE FUNCTION fn_ocupacion_zona(p_zonaId INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_ocupacion INT DEFAULT 0;

    SELECT COALESCE(SUM(CASE WHEN tipoMovimiento = 'entrada' THEN 1 ELSE -1 END), 0)
    INTO v_ocupacion
    FROM Accesos
    WHERE zonaId = p_zonaId AND resultado = 'permitido';

    RETURN v_ocupacion;
END//

-- R.F.06: Edad cumplida en años de un usuario en una fecha concreta
CREATE FUNCTION fn_edad_usuario_en_fecha(p_usuarioId INT, p_fecha DATE)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_fechaNac DATE;

    SELECT fechaNacimiento INTO v_fechaNac
    FROM Usuarios
    WHERE usuarioId = p_usuarioId;

    RETURN TIMESTAMPDIFF(YEAR, v_fechaNac, p_fecha);
END//

-- R.F.04, R.F.05: Plazas libres de un tipo de credencial según su cupo máximo
CREATE FUNCTION fn_plazas_disponibles_tipo(p_tipoCredencialId INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_cupo     INT DEFAULT 0;
    DECLARE v_emitidas INT DEFAULT 0;

    SELECT cupoMaximo INTO v_cupo
    FROM TiposCredencial
    WHERE tipoCredencialId = p_tipoCredencialId;

    SELECT COUNT(*) INTO v_emitidas
    FROM Credenciales
    WHERE tipoCredencialId = p_tipoCredencialId AND estado <> 'anulada';

    RETURN v_cupo - v_emitidas;
END//

-- ============================================================================
-- 2. PROCEDIMIENTOS ALMACENADOS
-- ============================================================================

-- R.F.07, R.F.10: Registra una recarga de saldo (5 € - 200 €) en una credencial válida
CREATE PROCEDURE sp_recargar_credencial(
    IN p_credencialId INT,
    IN p_importe      DECIMAL(8,2),
    IN p_canal        VARCHAR(20)
)
BEGIN
    DECLARE v_estado     VARCHAR(20);
    DECLARE v_devolucion DATETIME;

    SELECT estado, fechaHoraSolicitudDevolucion
    INTO v_estado, v_devolucion
    FROM Credenciales
    WHERE credencialId = p_credencialId;

    IF v_estado IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: La credencial no existe.';
    ELSEIF v_estado = 'anulada' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: No se puede recargar una credencial anulada.';
    ELSEIF v_devolucion IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: No se permiten recargas tras solicitar la devolución.';
    ELSEIF p_importe IS NULL OR p_importe < 5.00 OR p_importe > 200.00 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: El importe de recarga debe estar entre 5.00 y 200.00 euros.';
    END IF;

    INSERT INTO MovimientosSaldo (credencialId, fechaHora, tipoMovimiento, importe, canalRecarga)
    VALUES (p_credencialId, NOW(), 'recarga', p_importe, p_canal);
END//

-- R.F.03, R.F.06, R.F.12: Primer canje de una credencial emitida asignándole su pulsera NFC
CREATE PROCEDURE sp_canjear_credencial(
    IN p_credencialId INT,
    IN p_nfc          VARCHAR(50)
)
BEGIN
    DECLARE v_estado VARCHAR(20);

    SELECT estado INTO v_estado
    FROM Credenciales
    WHERE credencialId = p_credencialId;

    IF v_estado IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: La credencial no existe.';
    ELSEIF v_estado <> 'emitida' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Solo se pueden canjear credenciales en estado emitida.';
    END IF;

    UPDATE Credenciales
    SET estado = 'canjeada',
        fechaHoraPrimerCanje = NOW(),
        nfcActual = p_nfc,
        estadoPulsera = 'activa',
        fechaHoraAsignacionPulsera = NOW(),
        fechaHoraBloqueoPulsera = NULL
    WHERE credencialId = p_credencialId;
END//

-- R.F.03, R.F.12: Repone la pulsera NFC de una credencial canjeada conservando saldo y accesos
CREATE PROCEDURE sp_reponer_pulsera(
    IN p_credencialId INT,
    IN p_nuevoNfc     VARCHAR(50)
)
BEGIN
    DECLARE v_estado VARCHAR(20);

    SELECT estado INTO v_estado
    FROM Credenciales
    WHERE credencialId = p_credencialId;

    IF v_estado IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: La credencial no existe.';
    ELSEIF v_estado <> 'canjeada' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Solo se puede reponer la pulsera de una credencial canjeada.';
    END IF;

    UPDATE Credenciales
    SET nfcActual = p_nuevoNfc,
        estadoPulsera = 'activa',
        fechaHoraAsignacionPulsera = NOW(),
        fechaHoraBloqueoPulsera = NULL
    WHERE credencialId = p_credencialId;
END//

-- R.F.07, R.F.08, R.F.09: Registra un consumo cashless y descuenta stock de forma atómica
CREATE PROCEDURE sp_registrar_consumo(
    IN p_credencialId INT,
    IN p_productoId   INT,
    IN p_cantidad     INT,
    IN p_vendedorId   INT
)
BEGIN
    DECLARE v_titularId     INT;
    DECLARE v_estado        VARCHAR(20);
    DECLARE v_estadoPulsera VARCHAR(20);
    DECLARE v_precio        DECIMAL(8,2);
    DECLARE v_alcohol       BOOLEAN;
    DECLARE v_stock         INT;
    DECLARE v_importe       DECIMAL(8,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_cantidad IS NULL OR p_cantidad <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: La cantidad debe ser un entero positivo.';
    END IF;

    SELECT titularId, estado, estadoPulsera
    INTO v_titularId, v_estado, v_estadoPulsera
    FROM Credenciales
    WHERE credencialId = p_credencialId;

    IF v_titularId IS NULL OR v_estado <> 'canjeada'
       OR v_estadoPulsera IS NULL OR v_estadoPulsera <> 'activa' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: La credencial debe estar canjeada y con pulsera activa.';
    END IF;

    SELECT precioActual, llevaAlcohol, stockDisponible
    INTO v_precio, v_alcohol, v_stock
    FROM Productos
    WHERE productoId = p_productoId;

    IF v_precio IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: El producto indicado no existe.';
    ELSEIF v_alcohol AND fn_edad_usuario_en_fecha(v_titularId, CURDATE()) < 18 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Prohibida la venta de alcohol a menores de 18 años.';
    ELSEIF v_stock < p_cantidad THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Stock insuficiente para realizar el consumo.';
    END IF;

    SET v_importe = ROUND(p_cantidad * v_precio, 2);

    IF fn_saldo_disponible(p_credencialId) < v_importe THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Saldo disponible insuficiente.';
    END IF;

    START TRANSACTION;
        INSERT INTO MovimientosSaldo (
            credencialId, fechaHora, tipoMovimiento, importe,
            productoId, cantidad, precioUnitario, vendedorId
        ) VALUES (
            p_credencialId, NOW(), 'consumo', v_importe,
            p_productoId, p_cantidad, v_precio, p_vendedorId
        );

        UPDATE Productos
        SET stockDisponible = stockDisponible - p_cantidad
        WHERE productoId = p_productoId;
    COMMIT;
END//

-- R.F.09: Productos bajo stock mínimo con unidades vendidas en la jornada y unidades faltantes
CREATE PROCEDURE sp_productos_a_reponer(
    IN p_puntoVentaId INT,
    IN p_jornada      DATE
)
BEGIN
    SELECT p.productoId,
           p.nombre,
           p.categoria,
           p.stockDisponible,
           p.stockMinimo,
           COALESCE(SUM(m.cantidad), 0)        AS unidadesVendidasJornada,
           (p.stockMinimo - p.stockDisponible) AS unidadesFaltantes
    FROM Productos p
    LEFT JOIN MovimientosSaldo m
           ON m.productoId = p.productoId
          AND m.tipoMovimiento = 'consumo'
          AND DATE(m.fechaHora - INTERVAL 12 HOUR) = p_jornada
    WHERE p.puntoVentaId = p_puntoVentaId
      AND p.stockDisponible < p.stockMinimo
    GROUP BY p.productoId, p.nombre, p.categoria, p.stockDisponible, p.stockMinimo
    ORDER BY unidadesFaltantes DESC;
END//

DELIMITER ;

-- ============================================================================
-- 3. PRUEBAS (ejecutar tras Script 1 y Script 5)
-- ============================================================================
/*
SELECT fn_saldo_actual(1)                 AS saldo_actual;
SELECT fn_saldo_disponible(1)             AS saldo_disponible;
SELECT fn_ocupacion_zona(1)               AS ocupacion_recinto;
SELECT fn_edad_usuario_en_fecha(4, '2027-05-21') AS edad_en_festival;
SELECT fn_plazas_disponibles_tipo(1)      AS plazas_libres;

CALL sp_productos_a_reponer(1, '2027-05-21');
-- CALL sp_recargar_credencial(1, 20.00, 'web');
-- CALL sp_canjear_credencial(3, 'NFC-3302');
-- CALL sp_reponer_pulsera(1, 'NFC-4410-NEW');
-- CALL sp_registrar_consumo(1, 2, 1, 7);
*/
