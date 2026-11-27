"""Los scripts de Windows del proyecto se tienen que poder ejecutar tal cual.

Regresión del 2026-11-27: preparar-remoteapp.ps1 quedó con el BOM de UTF-8 duplicado. PowerShell se saltea uno y el
otro queda pegado al primer "#", que intenta ejecutar como comando ("El término '?#' no se reconoce...").
El chequeo de sintaxis de PowerShell no lo detecta (es sintaxis válida): por eso este test mira los bytes.
"""

from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
BOM = b"\xef\xbb\xbf"


def _archivos(patron):
    return [p for p in RAIZ.rglob(patron) if ".venv" not in p.parts and ".git" not in p.parts]


def test_ps1_con_un_solo_bom():
    scripts = _archivos("*.ps1")
    assert scripts, "no se encontraron scripts .ps1"
    for p in scripts:
        datos = p.read_bytes()
        # Un BOM: Windows PowerShell 5.1 lee los acentos bien. Dos: rompe la primera línea.
        assert datos.startswith(BOM), f"{p.relative_to(RAIZ)}: falta el BOM (los acentos se verían mal)"
        assert not datos[3:].startswith(BOM), f"{p.relative_to(RAIZ)}: BOM duplicado (error '?#' al ejecutarlo)"


def test_cmd_con_finales_de_linea_de_windows():
    for p in _archivos("*.cmd"):
        datos = p.read_bytes()
        sueltos = datos.replace(b"\r\n", b"").count(b"\n")
        assert sueltos == 0, f"{p.relative_to(RAIZ)}: tiene finales de línea LF (cmd puede fallar con las etiquetas)"
