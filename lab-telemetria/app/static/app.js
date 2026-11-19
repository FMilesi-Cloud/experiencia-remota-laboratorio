"use strict";
// Cliente de telemetría. Recibe muestras por WebSocket y las grafica con uPlot.
// Regla de seguridad: todo texto que viene del servidor (nombres de campos, archivos)
// se inserta con textContent, nunca con innerHTML, para evitar XSS.

const MAX_HISTORIA_S = 300;
const COLORES = ["#1f77b4", "#d62728", "#2ca02c", "#9467bd", "#ff7f0e", "#17becf", "#8c564b", "#e377c2"];

const $ = (id) => document.getElementById(id);
const estado = {
  campos: [],        // [{nombre, unidad}]
  xs: [],            // timestamps (segundos)
  ys: [],            // ys[i] = valores del campo i
  graficos: [],
  tiles: [],
  pausado: false,
  sucio: false,
  ventana: 30,
  wsAbierto: false,
  ultimoEstado: null,
  grabacionActiva: false,
};

// ---------- Construcción de la UI según el encabezado ----------

function construir(campos) {
  estado.campos = campos;
  estado.xs = [];
  estado.ys = campos.map(() => []);
  estado.graficos.forEach((g) => g.destroy());
  estado.graficos = [];
  estado.tiles = [];
  $("valores").replaceChildren();
  $("graficos").replaceChildren();

  const css = getComputedStyle(document.documentElement);
  const colorTexto = css.getPropertyValue("--sutil").trim();
  const colorGrilla = css.getPropertyValue("--borde").trim();

  campos.forEach((c, i) => {
    const tile = document.createElement("div");
    tile.className = "tile";
    const nombre = document.createElement("div");
    nombre.className = "nombre";
    nombre.textContent = c.nombre;
    const valor = document.createElement("div");
    valor.className = "valor";
    const num = document.createElement("span");
    num.textContent = "—";
    const unidad = document.createElement("span");
    unidad.className = "unidad";
    unidad.textContent = c.unidad;
    valor.append(num, unidad);
    tile.append(nombre, valor);
    $("valores").append(tile);
    estado.tiles.push(num);

    const cont = document.createElement("div");
    cont.className = "grafico";
    $("graficos").append(cont);
    const eje = { stroke: colorTexto, grid: { stroke: colorGrilla, width: 1 }, ticks: { stroke: colorGrilla } };
    const opts = {
      width: cont.clientWidth - 16,
      height: 180,
      scales: { x: { time: true } },
      series: [
        { label: "Hora" },
        { label: c.unidad ? `${c.nombre} [${c.unidad}]` : c.nombre, stroke: COLORES[i % COLORES.length], width: 1.5 },
      ],
      axes: [eje, { ...eje, size: 60 }],
      cursor: { sync: { key: "lab" }, drag: { x: true, y: false } },
    };
    estado.graficos.push(new uPlot(opts, [[], []], cont));
  });
}

new ResizeObserver(() => {
  estado.graficos.forEach((g) => {
    const w = g.root.parentElement.clientWidth - 16;
    if (w > 0) g.setSize({ width: w, height: 180 });
  });
}).observe($("graficos"));

// ---------- Datos ----------

function agregar(m) {
  if (m.v.length !== estado.campos.length) return;
  estado.xs.push(m.ts);
  m.v.forEach((v, i) => estado.ys[i].push(v));
  const limite = m.ts - MAX_HISTORIA_S;
  let cortar = 0;
  while (cortar < estado.xs.length && estado.xs[cortar] < limite) cortar++;
  if (cortar > 0) {
    estado.xs.splice(0, cortar);
    estado.ys.forEach((y) => y.splice(0, cortar));
  }
  estado.sucio = true;
}

function formatear(v) {
  const abs = Math.abs(v);
  return v.toLocaleString("es-AR", { maximumFractionDigits: abs >= 100 ? 1 : 2 });
}

// Redibuja como máximo una vez por frame, aunque lleguen muchas muestras.
function dibujar() {
  if (estado.sucio && !estado.pausado && estado.xs.length) {
    const ultimo = estado.xs[estado.xs.length - 1];
    estado.graficos.forEach((g, i) => {
      g.setData([estado.xs, estado.ys[i]], false);
      g.setScale("x", { min: ultimo - estado.ventana, max: ultimo });
    });
    estado.ys.forEach((y, i) => { estado.tiles[i].textContent = formatear(y[y.length - 1]); });
    estado.sucio = false;
  }
  requestAnimationFrame(dibujar);
}
requestAnimationFrame(dibujar);

// ---------- Estado / indicador ----------

function mostrarEstado(e) {
  estado.ultimoEstado = e;
  const pill = $("estado");
  let texto, clase;
  if (!estado.wsAbierto) [texto, clase] = ["Sin conexión con el servidor", "pill-off"];
  else if (e.recibiendo_datos) [texto, clase] = ["Recibiendo datos", "pill-ok"];
  else if (e.enlace === "conectado") [texto, clase] = ["Arduino conectado, sin datos", "pill-warn"];
  else [texto, clase] = ["Arduino desconectado", "pill-off"];
  if (e.fuente === "simulador" && estado.wsAbierto) texto += " (SIMULADOR)";
  pill.textContent = texto;
  pill.className = `pill ${clase}`;

  const g = e.grabacion;
  const btn = $("btn-grabar");
  btn.classList.toggle("activa", g.activa);
  btn.textContent = g.activa ? "■ Detener" : "● Grabar";
  if (g.activa) {
    $("info-grabacion").textContent = `${g.nombre} · ${Math.floor(g.segundos)} s · ${g.filas} filas`;
  } else if (estado.grabacionActiva && g.ultimo_motivo_fin) {
    $("info-grabacion").textContent = `Grabación finalizada: ${g.ultimo_motivo_fin}`;
  }
  if (estado.grabacionActiva !== g.activa) cargarGrabaciones();
  estado.grabacionActiva = g.activa;

  $("diagnostico").textContent =
    `Líneas válidas: ${e.lineas_ok} · descartadas: ${e.lineas_invalidas} · clientes conectados: ${e.clientes}`;
}

// ---------- WebSocket con reconexión ----------

let espera = 1000;
function conectar() {
  const proto = location.protocol === "https:" ? "wss" : "ws";
  const ws = new WebSocket(`${proto}://${location.host}${location.pathname.replace(/[^/]*$/, "")}ws`);
  ws.onopen = () => { estado.wsAbierto = true; espera = 1000; };
  ws.onmessage = (ev) => {
    const m = JSON.parse(ev.data);
    if (m.tipo === "muestra") agregar(m);
    else if (m.tipo === "historial") m.muestras.forEach(agregar);
    else if (m.tipo === "encabezado") construir(m.campos);
    else if (m.tipo === "estado") mostrarEstado(m);
  };
  ws.onclose = () => {
    estado.wsAbierto = false;
    if (estado.ultimoEstado) mostrarEstado(estado.ultimoEstado);
    else { $("estado").textContent = "Sin conexión con el servidor"; $("estado").className = "pill pill-off"; }
    setTimeout(conectar, espera);
    espera = Math.min(espera * 2, 10000);
  };
}
conectar();

// ---------- Controles ----------

$("btn-pausa").onclick = () => {
  estado.pausado = !estado.pausado;
  $("btn-pausa").textContent = estado.pausado ? "Reanudar" : "Pausar";
  $("aviso-pausa").hidden = !estado.pausado;
  estado.sucio = true;
};

$("ventana").onchange = (e) => { estado.ventana = Number(e.target.value); estado.sucio = true; };

$("btn-grabar").onclick = async () => {
  const btn = $("btn-grabar");
  btn.disabled = true;
  const accion = estado.grabacionActiva ? "detener" : "iniciar";
  try {
    const r = await fetch(`api/grabacion/${accion}`, { method: "POST" });
    if (!r.ok) {
      const err = await r.json().catch(() => ({}));
      $("info-grabacion").textContent = `No se pudo ${accion}: ${err.detail || r.status}`;
    }
  } finally {
    btn.disabled = false;
  }
};

async function cargarGrabaciones() {
  const r = await fetch("api/grabaciones");
  if (!r.ok) return;
  const lista = await r.json();
  const ul = $("lista-grabaciones");
  ul.replaceChildren();
  if (!lista.length) {
    const li = document.createElement("li");
    li.className = "sutil";
    li.textContent = "Sin grabaciones todavía.";
    ul.append(li);
    return;
  }
  for (const g of lista) {
    const li = document.createElement("li");
    if (g.en_curso) {
      li.textContent = `${g.nombre} (grabando…)`;
    } else {
      const a = document.createElement("a");
      a.href = `api/grabaciones/${encodeURIComponent(g.nombre)}`;
      a.textContent = g.nombre;
      a.download = g.nombre;
      const kb = document.createElement("span");
      kb.className = "sutil";
      kb.textContent = ` · ${(g.bytes / 1024).toFixed(1)} KB`;
      li.append(a, kb);
    }
    ul.append(li);
  }
}
$("btn-refrescar").onclick = cargarGrabaciones;
cargarGrabaciones();
