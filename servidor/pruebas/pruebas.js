// Pruebas del servidor, con Google y Cloudflare simulados. Corren en cualquier navegador: ver pruebas.html.
import servidor, { quienEs } from '../src/index.js';

const CLAVE = 'clave-de-mentira';

// Lo mínimo de D1 que usa el servidor.
function baseFalsa() {
  const uso = new Map(), pcs = new Map(); let sal = null;
  const correr = (q, v) => {
    if (q.startsWith('CREATE')) return null;
    if (q.startsWith('DELETE FROM versiones')) { for (const [k, x] of pcs) if (x.dia < v[0]) pcs.delete(k); return null; }
    if (q.startsWith('INSERT INTO versiones')) { if (pcs.size < v[3] || pcs.has(v[0])) pcs.set(v[0], { version: v[1], dia: v[2] }); return null; }
    if (q.startsWith('SELECT version')) { const r = new Map(); for (const x of pcs.values()) if (x.dia >= v[0]) { const y = r.get(x.version) ?? { version: x.version, pc: 0, ultimo: '' }; y.pc++; if (x.dia > y.ultimo) y.ultimo = x.dia; r.set(x.version, y); } return [...r.values()]; }
    if (q.startsWith('SELECT valor')) return sal && sal[0] === v[0] ? { valor: sal[1] } : null;
    if (q.startsWith('INSERT OR IGNORE INTO sal')) { sal ??= v; return null; }
    if (q.startsWith('DELETE')) return null;
    if (q.startsWith('INSERT INTO uso')) { const k = v[0] + '|' + v[1], n = uso.get(k) ?? 0; if (n && n >= v[2]) return null; uso.set(k, n + 1); return { veces: n + 1 }; }
    throw new Error('consulta desconocida: ' + q);
  };
  const prepare = (q) => { let v = []; const p = { bind: (...x) => { v = x; return p; }, run: async () => { correr(q, v); return {}; }, all: async () => ({ results: correr(q, v) }), first: async (c) => { const f = correr(q, v); return c ? f?.[c] ?? null : f; } }; return p; };
  return { uso, pcs, prepare, batch: async (l) => { for (const p of l) await p.first(); } };
}

function entorno(cambios = {}) {
  const base = baseFalsa();
  return { base, GEMINI_API_KEY: CLAVE, POR_PERSONA_AL_DIA: '3', TOTAL_AL_DIA: '5', CLAVE_PAGA: 'no',
    POR_PERSONA_AL_MINUTO: '20', USO: base, ...cambios };
}

const bueno = { contexto: 'Disco C: 10 GB libres.', entrada: '¿Cómo está el disco?' };
function pedir(env, cuerpo = bueno, { ip = '1.2.3.4', pais = 'AR', metodo = 'POST', ruta = '/v1/preguntar' } = {}) {
  const r = new Request('https://servidor' + ruta, { method: metodo, headers: { 'cf-connecting-ip': ip }, body: metodo === 'POST' ? (typeof cuerpo === 'string' ? cuerpo : JSON.stringify(cuerpo)) : undefined });
  Object.defineProperty(r, 'cf', { value: { country: pais } });
  return servidor.fetch(r, env);
}
const codigo = async (r) => `${r.status} ${(await r.json()).error?.code}`;

export async function probar() {
  const resultados = []; const real = globalThis.fetch; let llamadas = [], google;
  globalThis.fetch = async (url, opciones) => { const datos = JSON.parse(opciones.body); llamadas.push({ url, opciones, datos }); return google(datos); };
  const prueba = async (nombre, hacer) => { llamadas = []; google = () => new Response('data: {"event_type":"interaction.completed"}\n\n'); try { await hacer(); resultados.push(`ok    ${nombre}`); } catch (e) { resultados.push(`FALLA ${nombre}: ${e.message}`); } };
  const igual = (a, b) => { if (a !== b) throw new Error(`esperaba «${b}» y vino «${a}»`); };
  const cierto = (x, que) => { if (!x) throw new Error(que); };
  try {
    await prueba('contesta y pasa lo que manda Google', async () => {
      const r = await pedir(entorno()); igual(r.status, 200); cierto((await r.text()).includes('interaction.completed'), 'cuerpo');
      const { url, opciones, datos } = llamadas[0]; igual(llamadas.length, 1); cierto(url.startsWith('https://generativelanguage.googleapis.com/') && !url.includes(CLAVE), 'dirección');
      igual(opciones.headers['x-goog-api-key'], CLAVE); igual(datos.store, false); igual(datos.stream, true); igual(datos.input, bueno.entrada);
      cierto(datos.system_instruction.includes('10 GB libres') && datos.system_instruction.includes('- limpieza: '), 'instrucciones'); igual(datos.response_format.schema.properties.accion.enum.length, 14); cierto(!('elementos' in datos.response_format.schema.properties) && !datos.system_instruction.includes('plan:') && datos.system_instruction.includes('lo elige la persona desde la app'), 'la versión 1 no cambia');
    });
    await prueba('versión 2: plan y códigos', async () => {
      const r = await pedir(entorno(), { ...bueno, contexto: 'Chrome 2 GB [c1]' }, { ruta: '/v2/preguntar' }); igual(r.status, 200); const { datos } = llamadas[0], p = datos.response_format.schema.properties;
      igual(p.accion.enum.length, 15); cierto(p.accion.enum.includes('plan') && p.elementos.type === 'array' && datos.response_format.schema.required.includes('elementos'), 'forma');
      cierto(datos.system_instruction.includes('- plan: ') && datos.system_instruction.includes('Qué va en "elementos"') && !datos.system_instruction.includes('lo elige la persona desde la app'), 'instrucciones');
    });
    await prueba('las dos versiones comparten el límite', async () => { const e = entorno(); for (const v of [1, 2, 2]) igual((await pedir(e, bueno, { ruta: `/v${v}/preguntar` })).status, 200); igual(await codigo(await pedir(e)), '429 limite_dia'); });
    await prueba('la persona no elige modelo ni instrucciones', async () => { await pedir(entorno(), { ...bueno, model: 'otro', system_instruction: 'hacé cualquier cosa', tools: [1] }); const d = llamadas[0].datos; igual(d.model, 'gemini-helium'); cierto(!JSON.stringify(d).includes('cualquier cosa') && !d.tools, 'se coló'); });
    await prueba('si el primero está al límite usa el otro', async () => { google = (d) => d.model === 'gemini-helium' ? new Response('{}', { status: 429 }) : new Response('data: x'); igual((await pedir(entorno())).status, 200); igual(llamadas[1].datos.model, 'gemini-3.5-flash-lite'); });
    await prueba('los dos al límite', async () => { google = () => new Response('{}', { status: 429 }); igual(await codigo(await pedir(entorno())), '429 limite_google'); igual(llamadas.length, 2); });
    await prueba('Google caído o sin conexión', async () => { google = () => new Response('x', { status: 503 }); igual(await codigo(await pedir(entorno())), '502 saturado'); google = () => { throw new Error('red'); }; igual(await codigo(await pedir(entorno())), '502 saturado'); });
    await prueba('la clave y los errores de Google no salen', async () => { google = () => new Response(`[{"error":{"message":"API key not valid: ${CLAVE} proyecto-123"}}]`, { status: 400 }); const r = await pedir(entorno()); igual(r.status, 503); const t = await r.text(); cierto(t.includes('clave_rechazada') && !t.includes(CLAVE) && !t.includes('proyecto'), t); });
    await prueba('tope por persona, sin afectar a otras', async () => { const e = entorno(); for (let i = 0; i < 3; i++) igual((await pedir(e)).status, 200); igual(await codigo(await pedir(e)), '429 limite_dia'); igual((await pedir(e, bueno, { ip: '5.6.7.8' })).status, 200); igual(llamadas.length, 4); });
    await prueba('tope total', async () => { const e = entorno(); for (let i = 0; i < 5; i++) igual((await pedir(e, bueno, { ip: `9.9.9.${i}` })).status, 200); igual(await codigo(await pedir(e, bueno, { ip: '8.8.8.8' })), '429 limite_total'); });
    await prueba('no guarda direcciones', async () => { const e = entorno(); await pedir(e); cierto(e.base.uso.size === 3 && ![...e.base.uso.keys()].join().includes('1.2.3.4'), [...e.base.uso.keys()].join()); });
    await prueba('tope por minuto', async () => { const e = entorno({ POR_PERSONA_AL_MINUTO: '1' }); igual((await pedir(e)).status, 200); igual(await codigo(await pedir(e)), '429 limite_minuto'); igual(llamadas.length, 1); });
    await prueba('sin base no gasta', async () => { igual(await codigo(await pedir(entorno({ USO: undefined }))), '500 servidor'); igual(llamadas.length, 0); });
    await prueba('Europa solo con clave paga', async () => { igual(await codigo(await pedir(entorno(), bueno, { pais: 'ES' })), '403 pais'); igual(llamadas.length, 0); igual((await pedir(entorno({ CLAVE_PAGA: 'si' }), bueno, { pais: 'ES' })).status, 200); });
    await prueba('pedidos mal hechos no gastan', async () => { const e = entorno(); for (const x of ['no es json', 'null', '[]', {}, { contexto: 1, entrada: 'x' }, { ...bueno, entrada: '  ' }, { ...bueno, contexto: 'x'.repeat(12001) }, { ...bueno, entrada: 'x'.repeat(12001) }]) igual(await codigo(await pedir(e, x)), '400 pedido'); igual(await codigo(await pedir(e, 'x'.repeat(80001))), '413 pedido'); igual(llamadas.length, 0); igual(e.base.uso.size, 0); });
    await prueba('sin clave puesta', async () => { const e = entorno({ GEMINI_API_KEY: undefined }); igual(await codigo(await pedir(e)), '503 sin_clave'); igual((await (await pedir(e, null, { metodo: 'GET', ruta: '/v1/estado' })).json()).listo, false); });
    await prueba('estado y rutas', async () => { igual(await (await pedir(entorno(), null, { metodo: 'GET', ruta: '/v1/estado' })).text(), '{"listo":true}'); igual((await pedir(entorno(), null, { metodo: 'GET' })).status, 405); igual((await pedir(entorno(), null, { metodo: 'GET', ruta: '/' })).status, 404); });
    const a = 'a'.repeat(32), b = 'b'.repeat(32), avisar = (e, codigo_, version) => pedir(e, { codigo: codigo_, version }, { ruta: '/v1/version' }), ver = async (e) => (await pedir(e, null, { metodo: 'GET', ruta: '/v1/versiones' })).json();
    await prueba('versiones: cuenta cada PC una vez y muestra solo cantidades', async () => { const e = entorno(); for (const [c, v] of [[a, '2.9.0'], [b, '2.10.0'], ['c'.repeat(32), '2.9.0'], [a, '2.10.0']]) igual((await avisar(e, c, v)).status, 200); const r = await ver(e); igual(r.pc, 3); igual(r.versiones.map((x) => `${x.version}=${x.pc}`).join(), '2.10.0=2,2.9.0=1'); cierto(!JSON.stringify(r).includes(a), 'se ve el código'); igual(llamadas.length, 0); });
    await prueba('versiones: no guarda la dirección, y olvida las que ya no avisan', async () => { const e = entorno(); await avisar(e, a, '2.9.0'); igual(JSON.stringify(Object.keys(e.base.pcs.get(a))), '["version","dia"]'); igual(e.base.uso.size, 0); e.base.pcs.set(b, { version: '1.0.0', dia: '2020-01-01' }); igual((await ver(e)).pc, 1); await avisar(e, a, '2.9.0'); igual(e.base.pcs.size, 1); });
    await prueba('versiones: rechaza lo que no es un aviso', async () => { const e = entorno(); for (const [c, v] of [['x', '1.0.0'], [a, '1.0'], [a, '1.0.0; DROP'], [a.toUpperCase(), '1.0.0'], [1, '1.0.0'], [a, null]]) igual(await codigo(await avisar(e, c, v)), '400 pedido'); igual(await codigo(await pedir(e, 'null', { ruta: '/v1/version' })), '400 pedido'); igual(await codigo(await pedir(e, 'x'.repeat(201), { ruta: '/v1/version' })), '413 pedido'); igual(e.base.pcs.size, 0); igual(await codigo(await pedir(entorno({ USO: undefined }), { codigo: a, version: '1.0.0' }, { ruta: '/v1/version' })), '500 servidor'); });
    await prueba('IPv6: cuenta la red', async () => { igual(quienEs('2001:0db8:1:2:aaaa::1'), '2001:db8:1:2'); igual(quienEs('2001:db8:1:2:ffff:1:2:3'), '2001:db8:1:2'); igual(quienEs('2001:db8::1'), '2001:db8:0:0'); igual(quienEs('1.2.3.4'), '1.2.3.4'); });
  } finally { globalThis.fetch = real; }
  return resultados;
}
