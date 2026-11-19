"use strict";
const form = document.getElementById("form");
form.addEventListener("submit", async (e) => {
  e.preventDefault();
  const boton = form.querySelector("button");
  boton.disabled = true;
  document.getElementById("error").textContent = "";
  try {
    const r = await fetch("api/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ usuario: form.usuario.value.trim(), password: form.password.value }),
    });
    if (r.ok) { location.href = "./"; return; }
    document.getElementById("error").textContent = (await r.json()).detail || "No se pudo ingresar.";
  } catch {
    document.getElementById("error").textContent = "Sin conexión con el servidor.";
  }
  boton.disabled = false;
});
