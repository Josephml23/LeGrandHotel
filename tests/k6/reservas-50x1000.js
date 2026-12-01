/*
 * Prueba enfocada: 50 usuarios (recepcionistas) crean 1000 reservas.
 *
 * Ejecutor shared-iterations: 50 VUs se reparten 1000 iteraciones; cada iteración crea una reserva
 * (busca una habitación disponible en una fecha futura y la registra a nombre de un cliente).
 * 201 = reserva creada; 409 = otro VU tomó la misma habitación/fecha primero (comportamiento correcto).
 *
 *   k6 run -e BASE_URL=https://<api>/api/v1 tests/k6/reservas-50x1000.js
 *   (variables: USERS=50, RES_TOTAL=1000, K6_PASSWORD=CargaK6-2026)
 *
 * El entorno debe tener sembrados los 50 recepcionistas (LoadTestUsersSeeder K6_USERS=50),
 * clientes y suficientes habitaciones (MassiveDataSeeder, p. ej. MASSIVE_ROOMS=200), y los rate
 * limits subidos (RATE_LIMIT_LOGIN / RATE_LIMIT_API) para que los 429 no cuenten como error.
 */
import http from 'k6/http'
import { check } from 'k6'
import { Counter, Trend } from 'k6/metrics'
import { BASE_URL, JSON_HEADERS, PASSWORD, auth, createUsers, isoDate } from './lib/config.js'

const USERS = Number(__ENV.USERS || 50)
const RES_TOTAL = Number(__ENV.RES_TOTAL || 1000)
const DURACION = __ENV.DURACION || '' // p. ej. '2m' o '120s'; vacío = lo más rápido posible
const segundosDuracion = (() => {
  const m = String(DURACION).match(/^(\d+)(s|m)$/)
  if (!m) return 0
  return m[2] === 'm' ? Number(m[1]) * 60 : Number(m[1])
})()

export const options = {
  // Con DURACION (p. ej. "2m") reparte las RES_TOTAL reservas a ritmo fijo en ese tiempo
  // (constant-arrival-rate); sin DURACION, las crea lo más rápido posible (shared-iterations).
  scenarios: segundosDuracion > 0
    ? {
        reservas: {
          executor: 'constant-arrival-rate',
          rate: Math.max(1, Math.ceil(RES_TOTAL / segundosDuracion)), // reservas por segundo
          timeUnit: '1s',
          duration: DURACION,
          preAllocatedVUs: USERS,
          maxVUs: USERS,
        },
      }
    : {
        reservas: { executor: 'shared-iterations', vus: USERS, iterations: RES_TOTAL, maxDuration: '20m' },
      },
  // setup() inicia sesión con USERS recepcionistas en serie; con muchos usuarios y latencia de red 60 s no
  // alcanzan. Súbelo con SETUP_TIMEOUT (p. ej. 300s para 200 usuarios).
  setupTimeout: __ENV.SETUP_TIMEOUT || '60s',
  thresholds: {
    http_req_failed: ['rate<0.05'],
    'checks': ['rate>0.95'],
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
}

const creadas = new Counter('reservas_creadas')
const conflictos = new Counter('reservas_conflicto')
const reservaMs = new Trend('reserva_creada_ms', true)

export function setup() {
  const health = http.get(`${BASE_URL}/health`)
  if (health.status !== 200) throw new Error(`La API no está sana antes de la prueba: ${health.status}`)
  const tokens = createUsers(USERS)
  const clients = http.get(`${BASE_URL}/clients?per_page=50`, auth(tokens[0])).json('data') || []
  if (clients.length === 0) throw new Error('No hay clientes: corre MassiveDataSeeder antes de la prueba.')
  return { tokens, clientIds: clients.map((c) => c.id) }
}

export default function ({ tokens, clientIds }) {
  const token = tokens[(__VU - 1) % tokens.length]
  const offset = 100 + Math.floor(Math.random() * 300)
  const from = isoDate(offset)
  const to = isoDate(offset + 1)

  const rooms = http.get(`${BASE_URL}/rooms/available?from=${from}&to=${to}&per_page=50`, { ...auth(token), tags: { name: 'rooms/available' } })
  const list = rooms.json('data') || []
  if (list.length === 0) return
  const room = list[Math.floor(Math.random() * list.length)]

  const res = http.post(`${BASE_URL}/reservations`, JSON.stringify({
    client_id: clientIds[Math.floor(Math.random() * clientIds.length)],
    room_id: room.id,
    check_in: from,
    check_out: to,
  }), {
    ...auth(token),
    tags: { name: 'reservations:create' },
    responseCallback: http.expectedStatuses(201, 409),
  })

  reservaMs.add(res.timings.duration)
  if (res.status === 201) creadas.add(1)
  else if (res.status === 409) conflictos.add(1)
  check(res, { 'reserva 201 o 409': (r) => r.status === 201 || r.status === 409 })
}
