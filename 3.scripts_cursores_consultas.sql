-- ============================================================================
-- PROYECTO BACKSTAGE - GESTIÓN DEL FESTIVAL AZAHAR SOUND
-- Script 3: Consultas SQL asociadas a requisitos funcionales (MariaDB)
-- Entregable 3 - IISSI-1
-- ============================================================================

SET NAMES utf8mb4;

-- 1. R.F.01: Cartel de una jornada (12:00 a 06:00 del día siguiente)
SELECT a.fechaHoraInicio,
       a.fechaHoraFin,
       ar.nombreArtistico,
       ar.generoMusical,
       e.nombre AS escenario,
       z.nombre AS zona,
       a.estado
FROM Actuaciones a
JOIN Escenarios e           ON e.escenarioId = a.escenarioId
JOIN Zonas z                ON z.zonaId = e.zonaId
JOIN ActuacionesArtistas aa ON aa.actuacionId = a.actuacionId
JOIN Artistas ar            ON ar.artistaId = aa.artistaId
WHERE DATE(a.fechaHoraInicio - INTERVAL 12 HOUR) = '2027-05-21'
ORDER BY a.fechaHoraInicio, e.nombre, ar.nombreArtistico;

-- 2. R.F.03: Mis credenciales (como titular o como comprador)
SELECT c.codigo,
       tc.nombre                          AS tipoCredencial,
       CONCAT(u.nombre, ' ', u.apellidos) AS titular,
       c.estado,
       c.nfcActual                        AS pulseraActual
FROM Credenciales c
JOIN TiposCredencial tc ON tc.tipoCredencialId = c.tipoCredencialId
JOIN Usuarios u         ON u.usuarioId = c.titularId
WHERE c.titularId = 1 OR c.compradorId = 1
ORDER BY c.fechaHoraEmision;

-- 3. R.F.04: Ventas por edición y tipo de credencial (entradas no anuladas)
SELECT e.anio,
       e.nombre              AS edicion,
       tc.nombre             AS tipoCredencial,
       COUNT(c.credencialId) AS entradasVendidas,
       SUM(c.precioPagado)   AS importeTotal
FROM Credenciales c
JOIN TiposCredencial tc ON tc.tipoCredencialId = c.tipoCredencialId
JOIN Ediciones e        ON e.edicionId = tc.edicionId
WHERE tc.destinatario = 'publico'
  AND c.estado <> 'anulada'
GROUP BY e.edicionId, e.anio, e.nombre, tc.tipoCredencialId, tc.nombre
ORDER BY e.anio DESC, importeTotal DESC;

-- 4. R.F.06: Menores de una jornada que requieren adulto responsable
SELECT c.codigo,
       CONCAT(ut.nombre, ' ', ut.apellidos) AS menorTitular,
       fn_edad_usuario_en_fecha(c.titularId, COALESCE(tc.fechaValidez, e.fechaInicio)) AS edadInicioValidez,
       CONCAT(ua.nombre, ' ', ua.apellidos) AS adultoResponsable,
       ua.telefono                          AS telefonoAdulto,
       (c.urlAutorizacionMenor IS NOT NULL) AS tieneAutorizacion
FROM Credenciales c
JOIN TiposCredencial tc ON tc.tipoCredencialId = c.tipoCredencialId
JOIN Ediciones e        ON e.edicionId = tc.edicionId
JOIN Usuarios ut        ON ut.usuarioId = c.titularId
LEFT JOIN Usuarios ua   ON ua.usuarioId = c.adultoResponsableId
WHERE c.estado <> 'anulada'
  AND (tc.fechaValidez = '2027-05-21'
       OR (tc.fechaValidez IS NULL AND '2027-05-21' BETWEEN e.fechaInicio AND e.fechaFin))
  AND fn_edad_usuario_en_fecha(c.titularId, COALESCE(tc.fechaValidez, e.fechaInicio)) < 16
ORDER BY menorTitular;

-- 5. R.F.07: Mi saldo, estado de devolución y movimientos cashless
SELECT c.codigo,
       fn_saldo_actual(c.credencialId)     AS saldoActual,
       fn_saldo_disponible(c.credencialId) AS saldoDisponible,
       CASE
           WHEN c.fechaHoraPagoDevolucion IS NOT NULL      THEN 'pagada'
           WHEN c.fechaHoraSolicitudDevolucion IS NOT NULL THEN 'solicitada'
           ELSE 'sin_solicitar'
       END AS estadoDevolucion,
       m.fechaHora,
       m.tipoMovimiento,
       m.importe,
       m.canalRecarga,
       p.nombre  AS producto,
       m.cantidad,
       pv.nombre AS puntoVenta
FROM Credenciales c
LEFT JOIN MovimientosSaldo m ON m.credencialId = c.credencialId
LEFT JOIN Productos p        ON p.productoId = m.productoId
LEFT JOIN PuntosVenta pv     ON pv.puntoVentaId = p.puntoVentaId
WHERE c.credencialId = 1
ORDER BY m.fechaHora;

-- 6. R.F.08: Ventas de un punto de venta por producto y franja horaria en una jornada
SELECT HOUR(m.fechaHora) AS franjaHora,
       p.nombre          AS producto,
       SUM(m.cantidad)   AS unidadesVendidas,
       SUM(m.importe)    AS importeTotal
FROM MovimientosSaldo m
JOIN Productos p ON p.productoId = m.productoId
WHERE p.puntoVentaId = 1
  AND m.tipoMovimiento = 'consumo'
  AND DATE(m.fechaHora - INTERVAL 12 HOUR) = '2027-05-21'
GROUP BY HOUR(m.fechaHora), p.productoId, p.nombre
ORDER BY franjaHora, importeTotal DESC;

-- 7. R.F.10: Credenciales de una edición con saldo pendiente sin reclamar
SELECT c.codigo,
       tc.destinatario,
       CONCAT(u.nombre, ' ', u.apellidos) AS titular,
       u.email,
       fn_saldo_actual(c.credencialId)    AS saldoSinReclamar
FROM Credenciales c
JOIN TiposCredencial tc ON tc.tipoCredencialId = c.tipoCredencialId
JOIN Usuarios u         ON u.usuarioId = c.titularId
WHERE tc.edicionId = 3
  AND c.estado <> 'anulada'
  AND c.fechaHoraSolicitudDevolucion IS NULL
  AND fn_saldo_actual(c.credencialId) > 0.00
ORDER BY saldoSinReclamar DESC;

-- 8. R.F.11: Personas dentro de una zona y aforo permitido en la edición
SELECT z.zonaId,
       z.nombre                    AS zona,
       z.tipo,
       fn_ocupacion_zona(z.zonaId) AS personasDentro,
       CASE
           WHEN z.tipo = 'recinto_general' THEN LEAST(z.aforoMaximo, e.aforoAutorizado)
           ELSE z.aforoMaximo
       END AS aforoPermitido
FROM Zonas z
JOIN Ediciones e ON e.edicionId = 3
WHERE z.zonaId = 1;

-- 9. R.F.12: Historial de accesos de una credencial
SELECT ac.accesoId,
       ac.fechaHora,
       z.nombre AS zona,
       ac.tipoMovimiento,
       ac.resultado,
       ac.motivoDenegacion
FROM Accesos ac
JOIN Zonas z ON z.zonaId = ac.zonaId
WHERE ac.credencialId = 1
ORDER BY ac.fechaHora;

-- 10. R.F.13: Incidencias de una jornada agrupadas por zona, tipo y gravedad
SELECT z.nombre AS zona,
       i.tipo,
       i.gravedad,
       COUNT(*) AS totalIncidencias
FROM Incidencias i
JOIN Zonas z ON z.zonaId = i.zonaId
WHERE DATE(i.fechaHora - INTERVAL 12 HOUR) = '2027-05-21'
GROUP BY z.zonaId, z.nombre, i.tipo, i.gravedad
ORDER BY z.nombre, totalIncidencias DESC;
