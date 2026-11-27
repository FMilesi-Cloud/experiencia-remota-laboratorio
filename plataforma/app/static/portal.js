// Portal: turno (un usuario a la vez), aplicaciones vía Guacamole, tablero, cámara y telemetría.
"use strict";

const $ = (id) => document.getElementById(id);
let yo = null;
let latido = null;
let reintento = null;
const marcos = new Map(); // índice de app -> iframe ya abierto

async function api(ruta, metodo = "GET", cuerpo = undefined) {
  const r = await fetch("api/" + ruta, cuerpo === undefined ? { method: metodo }
    : { method: metodo, headers: { "Content-Type": "application/json" }, body: JSON.stringify(cuerpo) });
  if (r.status === 401) { location.href = "login.html"; throw new Error("sin sesión"); }
  const datos = await r.json().catch(() => ({}));
  if (!r.ok) throw Object.assign(new Error(datos.detail || "Error del servidor"), { status: r.status });
  return datos;
}

function mostrarTurno(t) {
  clearTimeout(reintento);
  const pill = $("estado-turno");
  $("error").textContent = "";
  Tablero.actualizar();  // quien puede operar el tablero cambia con el turno
  if (t.mio) {
    // Si empieza la reserva de otro, a esa hora se corta el turno: avisarlo desde ya.
    pill.textContent = t.corte ? `Tenés el banco hasta las ${hora(t.corte)}` : "Tenés el banco";
    pill.className = "pill pill-ok";
    $("btn-terminar").hidden = false;
    $("pestanas").hidden = false;
    $("btn-tomar").hidden = true;
    if (!latido) latido = setInterval(darLatido, Math.min(30, yo.turno_expira_s / 3) * 1000);
    if (marcos.size === 0) {
      $("mensaje").textContent = "Elegí una aplicación arriba para empezar.";
    }
    return;
  }
  cerrarApps();
  $("btn-terminar").hidden = true;
  $("pestanas").hidden = true;
  if (t.libre && t.reserva && !t.reserva.mia) {
    pill.textContent = `Reservado hasta las ${hora(t.reserva.hasta)}`;
    pill.className = "pill pill-warn";
    const docente = yo.rol === "docente";
    $("mensaje").textContent = `El banco está reservado para otro usuario hasta las ${hora(t.reserva.hasta)}.`;
    $("btn-tomar").textContent = "Tomar el banco igual";
    $("btn-tomar").hidden = !docente;
  } else if (t.libre) {
    pill.textContent = t.reserva?.mia ? "Tu reserva: banco libre" : "Banco libre";
    pill.className = "pill pill-ok";
    $("mensaje").textContent = "El banco está libre.";
    $("btn-tomar").textContent = "Tomar el banco";
    $("btn-tomar").hidden = false;
  } else {
    pill.textContent = t.ocupado_por ? `En uso por ${t.ocupado_por}` : "Banco en uso";
    pill.className = "pill pill-warn";
    const docente = yo.rol === "docente";
    $("mensaje").textContent = docente
      ? "Otro usuario está usando el banco. Podés tomar el control (se le corta la sesión)."
      : "Otro usuario está usando el banco. Esta página se actualiza sola cuando se libere.";
    $("btn-tomar").textContent = "Tomar el control";
    $("btn-tomar").hidden = !docente;
  }
  reintento = setTimeout(actualizar, 10000);
}

function cerrarApps() {
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  clearInterval(latido);
  latido = null;
  marcos.forEach((f) => f.remove());
  marcos.clear();
  $("marco").hidden = true;
  $("vacio").hidden = false;
  document.querySelectorAll("#pestanas button").forEach((b) => b.setAttribute("aria-pressed", "false"));
}

async function darLatido() {
  try {
    mostrarTurno(await api("turno/latido", "POST"));
  } catch (e) {
    if (e.status === 409) {
      cerrarApps();
      await actualizar();
      $("error").textContent = "Se terminó tu turno (inactividad, lo tomó un docente o empezó otra reserva).";
      setTimeout(() => { cargarArchivos(); cargarTurnos(); }, 1500);
    }
    // Otros errores (red cortada un momento): se reintenta en el próximo latido.
  }
}

async function abrirApp(i) {
  document.querySelectorAll("#pestanas button").forEach((b, j) => b.setAttribute("aria-pressed", String(i === j)));
  $("vacio").hidden = true;
  $("marco").hidden = false;
  marcos.forEach((f, j) => { f.hidden = j !== i; });
  if (marcos.has(i)) return;
  try {
    const { url } = await api(`apps/${i}/abrir`, "POST");
    const f = document.createElement("iframe");
    f.title = yo.apps[i];
    f.src = url;
    f.allow = "clipboard-read; clipboard-write";
    $("marco").append(f);
    marcos.set(i, f);
  } catch (e) {
    $("marco").hidden = true;
    $("vacio").hidden = false;
    $("error").textContent = e.message;
  }
}

async function actualizar() {
  try {
    yo = await api("yo");
    mostrarTurno(yo.turno);
  } catch (e) {
    if (e.message !== "sin sesión") $("error").textContent = "Sin conexión con el servidor. Reintentando…";
    reintento = setTimeout(actualizar, 5000);
  }
}

async function iniciar() {
  await actualizar();
  if (!yo) return;
  $("usuario").textContent = `${yo.usuario} (${yo.rol})`;
  yo.apps.forEach((nombre, i) => {
    const b = document.createElement("button");
    b.type = "button";
    b.textContent = nombre; // textContent: nada de HTML que venga del servidor
    b.setAttribute("aria-pressed", "false");
    b.addEventListener("click", () => abrirApp(i));
    $("pestanas").append(b);
  });
  if (yo.camara_url) {
    $("camara").src = yo.camara_url;
    $("camara").hidden = false;
    $("sin-camara").hidden = true;
  }
  if (yo.telemetria_url) {
    $("telemetria").src = yo.telemetria_url;
    $("telemetria").hidden = false;
    $("sin-telemetria").hidden = true;
  }
  Tablero.iniciar($("tablero"), avisar, Boolean(yo.telemetria_url));
  cargarArchivos();
  cargarTurnos();
}

// ---------- Turnos: reservas e historial ----------

const hora = (ts) => new Date(ts * 1000).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const fecha = (ts) => new Date(ts * 1000).toLocaleDateString("es-AR", { day: "2-digit", month: "2-digit" });
const item = (...partes) => {
  const li = document.createElement("li");
  li.append(...partes);  // append trata los textos como texto, nunca como HTML
  return li;
};
const sutil = (texto) => Object.assign(document.createElement("span"), { className: "sutil", textContent: texto });

function duracion(seg) {
  const min = Math.round(seg / 60);
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${min % 60} min`;
}

async function cargarTurnos() {
  let res, his;
  try {
    [res, his] = await Promise.all([api("reservas"), api("historial")]);
  } catch (e) {
    $("lista-reservas").textContent = e.message;
    return;
  }
  const docente = yo.rol === "docente";
  if (docente) {
    const sel = $("reserva-usuario"), actual = sel.value;
    sel.replaceChildren(...res.usuarios.map((u) => new Option(u, u, false, u === actual)));
    $("form-reserva").hidden = false;
  }
  $("lista-reservas").replaceChildren(...(res.reservas.length ? res.reservas.map((r) => {
    const quien = r.mia ? "Tu reserva" : r.usuario || "Reservado";
    const li = item(`${fecha(r.desde)} ${hora(r.desde)}–${hora(r.hasta)} `, sutil(quien));
    if (docente) {
      const b = Object.assign(document.createElement("button"), { type: "button", className: "chico", textContent: "Quitar" });
      b.addEventListener("click", async () => {
        try { await api(`reservas/${r.id}`, "DELETE"); cargarTurnos(); actualizar(); } catch (e) { avisar(e.message); }
      });
      li.append(b);
    }
    return li;
  }) : [item(sutil("No hay reservas: el banco es del primero que lo toma."))]));
  $("lista-historial").replaceChildren(...(his.turnos.length ? his.turnos.map((t) => item(
    `${fecha(t.inicio)} ${hora(t.inicio)} · ${duracion(t.fin - t.inicio)} `,
    sutil([docente ? t.usuario : "", t.motivo, t.grabaciones.length ? `${t.grabaciones.length} grabación(es)` : ""]
      .filter(Boolean).join(" · ")),
  )) : [item(sutil("Todavía no hay turnos terminados."))]));
}

$("btn-turnos").addEventListener("click", cargarTurnos);
$("form-reserva").addEventListener("submit", async (e) => {
  e.preventDefault();
  // datetime-local es la hora local del navegador; se manda como segundos epoch.
  const seg = (id) => new Date($(id).value).getTime() / 1000;
  try {
    await api("reservas", "POST", { usuario: $("reserva-usuario").value, desde: seg("reserva-desde"), hasta: seg("reserva-hasta") });
    cargarTurnos();
    actualizar();
  } catch (err) {
    avisar(err.message);
  }
});

// ---------- Mis archivos ----------

function tamano(bytes) {
  return bytes < 1024 ? `${bytes} B` : bytes < 1048576 ? `${(bytes / 1024).toFixed(1)} KB` : `${(bytes / 1048576).toFixed(1)} MB`;
}

function nombreTurno(carpeta) {
  const m = /^(\d{4})-(\d{2})-(\d{2})_(\d{2})(\d{2})$/.exec(carpeta);
  return m ? `Turno del ${m[3]}/${m[2]}/${m[1]} a las ${m[4]}:${m[5]}` : carpeta;
}

async function cargarArchivos() {
  const sel = $("archivos-usuario");
  const de = sel.value && sel.value !== yo.usuario ? sel.value : "";
  let datos;
  try {
    datos = await api("archivos" + (de ? `?usuario=${encodeURIComponent(de)}` : ""));
  } catch (e) {
    $("lista-archivos").textContent = e.message;
    return;
  }
  if (datos.usuarios) {  // docente: elige de quién ver
    const actual = sel.value || yo.usuario;
    sel.replaceChildren(...[...new Set([yo.usuario, ...datos.usuarios])].filter((u) => !u.startsWith("_") || u === "_sin_asignar")
      .map((u) => new Option(u === yo.usuario ? `${u} (yo)` : u, u, false, u === actual)));
    sel.hidden = false;
  }
  const lista = $("lista-archivos");
  lista.replaceChildren();
  if (!datos.archivos.length) {
    lista.append(Object.assign(document.createElement("p"), { className: "sutil", textContent: "Todavía no hay archivos." }));
    return;
  }
  let ul = null, turno = null;
  for (const a of datos.archivos) {
    const [carpeta, ...resto] = a.ruta.split("/");
    if (carpeta !== turno) {
      turno = carpeta;
      lista.append(Object.assign(document.createElement("h3"), { textContent: nombreTurno(carpeta) }));
      ul = lista.appendChild(document.createElement("ul"));
    }
    const li = ul.appendChild(document.createElement("li"));
    const link = li.appendChild(document.createElement("a"));
    link.href = "api/archivos/" + a.ruta.split("/").map(encodeURIComponent).join("/") + (de ? `?usuario=${encodeURIComponent(de)}` : "");
    link.download = "";
    link.textContent = resto.join("/");  // textContent: el nombre lo eligió el alumno, no se interpreta como HTML
    li.append(Object.assign(document.createElement("span"), { className: "sutil", textContent: tamano(a.bytes) }));
  }
}

$("btn-archivos").addEventListener("click", cargarArchivos);
$("archivos-usuario").addEventListener("change", cargarArchivos);

let avisoTimer = null;
function avisar(texto) {
  $("aviso").textContent = texto;
  clearTimeout(avisoTimer);
  avisoTimer = setTimeout(() => { $("aviso").textContent = ""; }, 5000);
}

// ---------- Layout: el usuario acomoda las ventanas a su gusto (se recuerda en este navegador) ----------

const CLAVE_LAYOUT = "lab-layout-v1";
const layout = { lateral: null, minimizados: [] };

function leerLayout() {
  try { Object.assign(layout, JSON.parse(localStorage.getItem(CLAVE_LAYOUT)) || {}); } catch { /* sin storage */ }
}
function guardarLayout() {
  try { localStorage.setItem(CLAVE_LAYOUT, JSON.stringify(layout)); } catch { /* sin storage */ }
}
function aplicarLayout() {
  $("cuerpo").style.setProperty("--lateral", layout.lateral ? `${layout.lateral}px` : "");
  document.querySelectorAll(".lateral .panel").forEach((p) => {
    const min = layout.minimizados.includes(p.dataset.panel);
    p.classList.toggle("minimizado", min);
    const b = p.querySelector('[data-accion="minimizar"]');
    b.textContent = min ? "+" : "–";
    b.title = b.ariaLabel = min ? "Mostrar" : "Minimizar";
  });
}

function maximizar(panel) {
  const ya = panel.classList.contains("maximizado");
  document.querySelectorAll(".panel.maximizado").forEach((p) => p.classList.remove("maximizado"));
  panel.classList.toggle("maximizado", !ya);
  $("cuerpo").classList.toggle("con-maximizado", !ya);
  if (!ya) panel.classList.remove("minimizado");
  else aplicarLayout();
  document.querySelectorAll('[data-accion="maximizar"]').forEach((b) => {
    const activo = b.closest(".panel").classList.contains("maximizado");
    b.textContent = activo ? "❐" : "▢";
    b.title = b.ariaLabel = activo ? "Restaurar" : "Maximizar";
  });
}

document.querySelectorAll(".panel-cab [data-accion]").forEach((b) => b.addEventListener("click", () => {
  const panel = b.closest(".panel");
  if (b.dataset.accion === "maximizar") maximizar(panel);
  else if (b.dataset.accion === "minimizar") {
    if (panel.classList.contains("maximizado")) maximizar(panel);
    const id = panel.dataset.panel;
    layout.minimizados = layout.minimizados.includes(id)
      ? layout.minimizados.filter((x) => x !== id) : [...layout.minimizados, id];
    aplicarLayout();
    guardarLayout();
  } else if (b.dataset.accion === "completa") {
    // Pantalla completa del escritorio remoto (Esc para salir).
    const marco = $("marco");
    if (marco.hidden) { avisar("Primero abrí una aplicación."); return; }
    (marco.requestFullscreen?.() || Promise.reject()).catch(() => avisar("El navegador no permitió la pantalla completa."));
  }
}));

// Divisor entre la app y la columna derecha: arrastrar, flechas del teclado o doble clic para restablecer.
function anchoLateral(px) {
  const total = $("cuerpo").clientWidth;
  layout.lateral = Math.round(Math.max(260, Math.min(total * 0.7, px)));
  aplicarLayout();
}
$("divisor").addEventListener("pointerdown", (e) => {
  const d = $("divisor");
  d.setPointerCapture(e.pointerId);
  d.classList.add("arrastrando");
  // Mientras se arrastra, los iframes no deben "comerse" el mouse.
  document.querySelectorAll("iframe").forEach((f) => { f.style.pointerEvents = "none"; });
  const mover = (ev) => anchoLateral($("cuerpo").getBoundingClientRect().right - 12 - ev.clientX);
  const soltar = () => {
    d.classList.remove("arrastrando");
    document.querySelectorAll("iframe").forEach((f) => { f.style.pointerEvents = ""; });
    d.removeEventListener("pointermove", mover);
    guardarLayout();
  };
  d.addEventListener("pointermove", mover);
  d.addEventListener("pointerup", soltar, { once: true });
});
$("divisor").addEventListener("keydown", (e) => {
  const paso = { ArrowLeft: 40, ArrowRight: -40 }[e.key];
  if (!paso) return;
  e.preventDefault();
  anchoLateral(document.querySelector(".lateral").clientWidth + paso);
  guardarLayout();
});
function restablecerLayout() {
  layout.lateral = null;
  layout.minimizados = [];
  document.querySelectorAll(".panel.maximizado").forEach((p) => maximizar(p));
  aplicarLayout();
  guardarLayout();
}
$("divisor").addEventListener("dblclick", restablecerLayout);
$("btn-layout").addEventListener("click", restablecerLayout);

leerLayout();
aplicarLayout();

$("btn-tomar").addEventListener("click", async () => {
  try {
    mostrarTurno(await api(`turno/tomar${yo.rol === "docente" ? "?forzar=true" : ""}`, "POST"));
  } catch (e) {
    $("error").textContent = e.message;
  }
});
$("btn-terminar").addEventListener("click", async () => {
  if (!confirm("¿Terminar el turno? Se cierran las aplicaciones y el banco queda libre.")) return;
  cerrarApps();
  mostrarTurno(await api("turno/liberar", "POST"));
  cargarArchivos();  // lo que guardó en el turno ya está en sus archivos
  cargarTurnos();
});
$("btn-salir").addEventListener("click", async () => {
  await api("logout", "POST").catch(() => {});
  location.href = "login.html";
});

iniciar();
