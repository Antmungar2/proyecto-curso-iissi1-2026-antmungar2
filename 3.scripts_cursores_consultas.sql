-- ============================================================================
-- PROYECTO BACKSTAGE - GESTIÓN DEL FESTIVAL AZAHAR SOUND
-- Script 3: Consultas SQL asociadas a requisitos funcionales (MariaDB)
-- Entregable 3 - IISSI-1
-- ============================================================================

SET NAMES utf8mb4;

-- R.F.01: Cartel de una jornada
SELECT a.fechaHoraInicio, a.fechaHoraFin, e.nombre AS escenario, ar.nombreArtistico, a.esCabezaCartel, a.estado
FROM Actuacion a
JOIN Escenario e ON e.idEscenario = a.escenarioId
JOIN ActuacionArtista aa ON aa.actuacionId = a.idActuacion
JOIN Artista ar ON ar.idArtista = aa.artistaId
WHERE DATE(a.fechaHoraInicio) = '2027-05-21'
ORDER BY a.fechaHoraInicio, e.nombre, ar.nombreArtistico;

-- R.F.03: Mis credenciales
SELECT c.codigo, tc.nombre AS tipoCredencial, c.estado, c.nfcActual, c.fechaHoraPrimerCanje
FROM Credencial c
JOIN TipoCredencial tc ON tc.idTipoCredencial = c.tipoCredencialId
WHERE c.titularId = 'USR-ASI-01'
ORDER BY c.fechaHoraEmision;

-- R.F.07: Mi saldo y movimientos
SELECT m.idMovimiento, m.fechaHora, m.tipoMovimiento, m.importe, m.canalRecarga, m.productoId, m.cantidad
FROM MovimientoSaldo m
WHERE m.credencialId = 'CRD-2027-0101'
ORDER BY m.fechaHora;

-- R.F.11: Ocupación actual de una zona
SELECT z.idZona, z.nombre, z.aforoMaximo,
       COALESCE(SUM(CASE WHEN ac.tipoMovimiento = 'entrada' THEN 1 WHEN ac.tipoMovimiento = 'salida' THEN -1 END), 0) AS ocupacionActual
FROM Zona z
LEFT JOIN Acceso ac ON ac.zonaId = z.idZona AND ac.resultado = 'permitido'
WHERE z.idZona = 1
GROUP BY z.idZona, z.nombre, z.aforoMaximo;

-- R.F.12: Historial de accesos de una credencial
SELECT ac.idAcceso, ac.fechaHora, z.nombre AS zona, ac.tipoMovimiento, ac.resultado, ac.motivoDenegacion
FROM Acceso ac
JOIN Zona z ON z.idZona = ac.zonaId
WHERE ac.credencialId = 'CRD-2027-0101'
ORDER BY ac.fechaHora;
