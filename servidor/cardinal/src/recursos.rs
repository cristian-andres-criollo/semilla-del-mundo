//! El contenido propio de un mundo (especificacion/mundo.md, «Recursos»):
//! modelos .glb, texturas .png/.jpg y sonidos .ogg/.wav/.mp3 en la carpeta del
//! mundo. Se revisan igual que en `semilla/core/recursos.gd` y `core/glb.gd`
//! (nunca se confía en un archivo), se identifican por su huella SHA-256 y se
//! reparten por la red (protocolo.md, «Archivos»).

use crate::fisica::V3;
use serde_json::{Map, Value, json};
use sha2::{Digest, Sha256};
use std::path::Path;

const MAX_RECURSOS: usize = 64;
const MAX_TOTAL: usize = 64 * 1024 * 1024;
const MAX_LADO_TEXTURA: u32 = 2048;
const MAX_NODOS: usize = 2000;
const MAX_MALLAS: usize = 200;
const MAX_MATERIALES: usize = 200;
const MAX_IMAGENES: usize = 64;
const MAX_VERTICES: u64 = 600_000;
const MAX_LADO_IMAGEN: u32 = 4096;

fn max_bytes(tipo: &str) -> usize {
    match tipo {
        "modelo" => 16 * 1024 * 1024,
        "wasm" => crate::wasm::MAX_BYTES,
        _ => 8 * 1024 * 1024,
    }
}

fn extensiones(tipo: &str) -> &'static [&'static str] {
    match tipo {
        "modelo" => &["glb"],
        "textura" => &["png", "jpg", "jpeg"],
        "sonido" => &["ogg", "wav", "mp3"],
        "wasm" => &["wasm"],
        _ => &[],
    }
}

pub struct Recurso {
    pub tipo: String,
    pub extension: String,
    pub huella: String,
    pub bytes: Vec<u8>,
    /// Modelos: la caja que los contiene (mínimo, máximo), para los sólidos.
    pub caja: Option<(V3, V3)>,
    /// Modelos: una caja por cada nodo con malla (para `"colision": "piezas"`), hasta MAX_PIEZAS.
    pub piezas: Vec<(V3, V3)>,
}

/// Cajas como mucho por modelo con `"colision": "piezas"` (el resto se junta en la última).
pub const MAX_PIEZAS: usize = 64;

pub fn huella(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect()
}

/// `^[a-z_][a-z0-9_]{0,29}$`
fn nombre_valido(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 30 && (b[0].is_ascii_lowercase() || b[0] == b'_')
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

/// `^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}$` y sin "..": solo un nombre, sin carpetas.
fn archivo_valido(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 64 && !s.contains("..")
        && (b[0].is_ascii_alphanumeric() || b[0] == b'_' || b[0] == b'-')
        && b.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_' || *c == b'.' || *c == b'-')
}

fn texto(v: Option<&Value>) -> String {
    match v {
        Some(Value::String(s)) => s.clone(),
        Some(otro) => otro.to_string(),
        None => String::new(),
    }
}

/// Revisa la sección "recursos" y dónde se usan (sin leer archivos).
pub fn validar_declaracion(d: &Map<String, Value>) -> Result<(), String> {
    let vacio = Map::new();
    let recursos = match d.get("recursos") {
        None => &vacio,
        Some(Value::Object(r)) if r.len() <= MAX_RECURSOS => r,
        _ => return Err(format!("'recursos' debe ser un objeto con hasta {MAX_RECURSOS} recursos")),
    };
    for (nombre, r) in recursos {
        let Value::Object(r) = r else {
            return Err(format!("el recurso '{nombre}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
        };
        if !nombre_valido(nombre) {
            return Err(format!("el recurso '{nombre}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
        }
        let tipo = texto(r.get("tipo"));
        if extensiones(&tipo).is_empty() {
            return Err(format!("el recurso '{nombre}' necesita 'tipo': uno de modelo, textura, sonido, wasm"));
        }
        let archivo = texto(r.get("archivo"));
        if !archivo_valido(&archivo) {
            return Err(format!("el recurso '{nombre}' necesita 'archivo': solo el nombre (sin carpetas), por ejemplo \"torre.glb\""));
        }
        let extension = archivo.rsplit('.').next().unwrap_or("").to_lowercase();
        if !extensiones(&tipo).contains(&extension.as_str()) {
            return Err(format!("el archivo del recurso '{nombre}' debe ser {}", extensiones(&tipo).join(" o ")));
        }
    }
    let usar = |nombre: &Value, tipo: &str, donde: &str| -> Result<(), String> {
        let nombre = texto(Some(nombre));
        match recursos.get(&nombre) {
            None => Err(format!("{donde} usa el recurso '{nombre}', que no está en 'recursos'")),
            Some(r) if texto(r.get("tipo")) != tipo => Err(format!("{donde} usa el recurso '{nombre}', que no es un {tipo}")),
            _ => Ok(()),
        }
    };
    for (i, b) in d.get("bloques").and_then(Value::as_array).into_iter().flatten().enumerate() {
        if let Some(t) = b.get("textura") {
            usar(t, "textura", &format!("el bloque {i}"))?;
        }
    }
    match d.get("modelos") {
        None => {}
        Some(Value::Array(modelos)) if modelos.len() <= 500 => {
            for (i, m) in modelos.iter().enumerate() {
                if crate::eventos::v3(m.get("pos")).is_none() {
                    return Err(format!("el modelo {i} necesita 'recurso' y 'pos' como [x, y, z]"));
                }
                usar(m.get("recurso").unwrap_or(&Value::Null), "modelo", &format!("el modelo {i}"))?;
                if m.get("colision").is_some_and(|c| !matches!(c.as_str(), Some("caja" | "piezas"))) {
                    return Err(format!("el modelo {i}: 'colision' debe ser 'caja' o 'piezas'"));
                }
                if m.get("animacion").is_some_and(|a| !a.as_str().is_some_and(|a| a.len() <= 64)) {
                    return Err(format!("el modelo {i}: 'animacion' debe ser un nombre de hasta 64 letras"));
                }
            }
        }
        _ => return Err("'modelos' debe ser una lista de hasta 500 modelos".into()),
    }
    for (t, def) in d.get("tipos_enemigo").and_then(Value::as_object).into_iter().flatten() {
        if let Some(m) = def.get("modelo") {
            usar(m, "modelo", &format!("el tipo de enemigo '{t}'"))?;
        }
    }
    for n in d.get("npcs").and_then(Value::as_array).into_iter().flatten() {
        if let Some(m) = n.get("modelo") {
            usar(m, "modelo", &format!("el NPC '{}'", texto(n.get("id"))))?;
        }
    }
    if let Some(m) = d.get("musica") {
        usar(m, "sonido", "'musica'")?;
    }
    Ok(())
}

/// Lee y revisa los archivos del mundo (carpeta con el nombre del mundo, junto a su .seed).
pub fn leer_del_mundo(ruta_seed: &Path, d: &Map<String, Value>) -> Result<Vec<(String, Recurso)>, String> {
    let carpeta = ruta_seed.with_extension("");
    let mut resultado = vec![];
    let mut total = 0;
    for (nombre, r) in d.get("recursos").and_then(Value::as_object).into_iter().flatten() {
        let archivo = texto(r.get("archivo"));
        let ruta = carpeta.join(&archivo);
        let bytes = std::fs::read(&ruta).map_err(|_| format!("falta el archivo del recurso '{nombre}': {}", ruta.display()))?;
        let tipo = texto(r.get("tipo"));
        let extension = archivo.rsplit('.').next().unwrap_or("").to_lowercase();
        let caja = validar(&tipo, &extension, &bytes).map_err(|m| format!("el recurso '{nombre}' ({archivo}): {m}"))?;
        total += bytes.len();
        if total > MAX_TOTAL {
            return Err(format!("los recursos del mundo pesan más de {} MB en total", MAX_TOTAL / 1048576));
        }
        let piezas = if tipo == "modelo" { validar_glb(&bytes, "modelo").map(|j| cajas_glb(&j)).unwrap_or_default() } else { vec![] };
        resultado.push((nombre.clone(), Recurso { tipo, extension, huella: huella(&bytes), bytes, caja, piezas }));
    }
    Ok(resultado)
}

/// Lo que se anuncia a los clientes con el mundo (`_recursos`).
pub fn anuncio(recursos: &[(String, Recurso)]) -> Value {
    let mut m = Map::new();
    // El código avanzado (tipo «wasm») es solo del servidor: no se anuncia a los jugadores.
    for (nombre, r) in recursos.iter().filter(|(_, r)| r.tipo != "wasm") {
        m.insert(nombre.clone(), json!({"tipo": r.tipo, "extension": r.extension, "huella": r.huella, "tamano": r.bytes.len()}));
    }
    Value::Object(m)
}

/// Revisa el contenido de un archivo. Para un modelo devuelve su caja.
pub fn validar(tipo: &str, extension: &str, bytes: &[u8]) -> Result<Option<(V3, V3)>, String> {
    if !extensiones(tipo).contains(&extension) {
        return Err("tipo de archivo no admitido".into());
    }
    if bytes.len() > max_bytes(tipo) {
        return Err(format!("pesa {:.1} MB (máximo {} MB para un {tipo})", bytes.len() as f64 / 1048576.0, max_bytes(tipo) / 1048576));
    }
    match tipo {
        "modelo" => {
            let json = validar_glb(bytes, "modelo")?;
            Ok(caja_glb(&json))
        }
        "wasm" => {
            // Código avanzado (especificacion/wasm.md): se carga de verdad para revisarlo.
            crate::wasm::cargar(bytes, &mut crate::wasm::Anotador::default())?;
            Ok(None)
        }
        "textura" => {
            let mime = if extension == "png" { "image/png" } else { "image/jpeg" };
            match lado_imagen(bytes, mime) {
                0 => Err(format!("no es una imagen {} válida", extension.to_uppercase())),
                lado if lado > MAX_LADO_TEXTURA => Err(format!("la imagen mide {lado} píxeles de lado (máximo {MAX_LADO_TEXTURA})")),
                _ => Ok(None),
            }
        }
        _ => {
            let bien = match extension {
                "ogg" => bytes.len() > 4 && &bytes[..4] == b"OggS",
                "wav" => bytes.len() > 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WAVE",
                _ => bytes.len() > 3 && (&bytes[..3] == b"ID3" || (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0)),
            };
            if bien { Ok(None) } else { Err(format!("no es un sonido {} válido", extension.to_uppercase())) }
        }
    }
}

fn u32_le(b: &[u8], i: usize) -> u32 {
    u32::from_le_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]])
}

fn u32_be(b: &[u8], i: usize) -> u32 {
    u32::from_be_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]])
}

/// Un entero del JSON de un glTF, escrito como `12` o como `12.0` (los dos son válidos y
/// Godot los lee igual). Si no, None: así nadie esquiva un límite escribiendo `12.0`.
fn entero(v: &Value) -> Option<u64> {
    v.as_u64().or_else(|| v.as_f64().filter(|x| x.is_finite() && *x >= 0.0 && x.fract() == 0.0 && *x < 9.0e15).map(|x| x as u64))
}

fn lista<'a>(json: &'a Map<String, Value>, clave: &str) -> &'a [Value] {
    json.get(clave).and_then(Value::as_array).map(Vec::as_slice).unwrap_or(&[])
}

fn elemento<'a>(json: &'a Map<String, Value>, clave: &str, indice: Option<&Value>) -> Option<&'a Value> {
    let i = indice.and_then(Value::as_f64)?;
    if i < 0.0 {
        return None;
    }
    lista(json, clave).get(i as usize)
}

/// Revisa un glTF binario (como `core/glb.gd`). Devuelve su descripción JSON.
pub fn validar_glb(bytes: &[u8], quien: &str) -> Result<Map<String, Value>, String> {
    if bytes.len() < 20 || u32_le(bytes, 0) != 0x4654_6C67 || u32_le(bytes, 4) != 2 {
        return Err("No es un archivo glTF binario (.glb/.vrm versión 2).".into());
    }
    if u32_le(bytes, 8) as usize != bytes.len() {
        return Err("El archivo está incompleto o dañado.".into());
    }
    let largo_json = u32_le(bytes, 12) as usize;
    if u32_le(bytes, 16) != 0x4E4F_534A || 20 + largo_json > bytes.len() {
        return Err("El archivo está dañado (falta la descripción JSON).".into());
    }
    let (mut bin_inicio, mut bin_largo) = (None, 0usize);
    let desde = 20 + largo_json;
    if desde + 8 <= bytes.len() {
        bin_largo = u32_le(bytes, desde) as usize;
        if u32_le(bytes, desde + 4) != 0x004E_4942 || desde + 8 + bin_largo > bytes.len() {
            return Err("El archivo está dañado (datos binarios).".into());
        }
        bin_inicio = Some(desde + 8);
    }
    let Ok(Value::Object(json)) = serde_json::from_slice::<Value>(&bytes[20..20 + largo_json]) else {
        return Err(format!("La descripción JSON del {quien} no es válida."));
    };
    for clave in ["buffers", "images"] {
        for e in lista(&json, clave) {
            let Value::Object(e) = e else { return Err(format!("Estructura inválida en '{clave}'.")) };
            if e.contains_key("uri") {
                return Err(format!("El {quien} apunta a archivos externos (no permitido)."));
            }
        }
    }
    if lista(&json, "nodes").len() > MAX_NODOS || lista(&json, "meshes").len() > MAX_MALLAS
        || lista(&json, "materials").len() > MAX_MATERIALES || lista(&json, "images").len() > MAX_IMAGENES
    {
        return Err(format!("El {quien} tiene demasiadas piezas (nodos, mallas, materiales o imágenes)."));
    }
    let mut vertices = 0u64;
    for malla in lista(&json, "meshes") {
        for p in malla.get("primitives").and_then(Value::as_array).into_iter().flatten() {
            if let Some(a) = elemento(&json, "accessors", p.get("attributes").and_then(|a| a.get("POSITION"))) {
                vertices += a.get("count").and_then(entero).unwrap_or(0);
            }
        }
    }
    if vertices > MAX_VERTICES {
        return Err(format!("El {quien} tiene demasiados vértices ({vertices}; máximo {MAX_VERTICES})."));
    }
    for imagen in lista(&json, "images") {
        let tipo = texto(imagen.get("mimeType"));
        if tipo != "image/png" && tipo != "image/jpeg" {
            return Err(format!("Formato de imagen no admitido en el {quien} ({tipo})."));
        }
        let (Some(vista), Some(bin)) = (elemento(&json, "bufferViews", imagen.get("bufferView")), bin_inicio) else {
            return Err(format!("Imagen del {quien} sin datos."));
        };
        let inicio = bin + vista.get("byteOffset").and_then(entero).unwrap_or(0) as usize;
        let largo = vista.get("byteLength").and_then(entero).unwrap_or(0) as usize;
        if largo == 0 || inicio + largo > bin + bin_largo {
            return Err(format!("Imagen del {quien} fuera de los datos."));
        }
        let lado = lado_imagen(&bytes[inicio..inicio + largo], &tipo);
        if lado == 0 || lado > MAX_LADO_IMAGEN {
            return Err(format!(
                "Una imagen del {quien} es demasiado grande o está dañada (máximo {MAX_LADO_IMAGEN} píxeles de lado)."
            ));
        }
    }
    Ok(json)
}

/// Lado mayor de una imagen PNG o JPEG, leyendo solo su cabecera (0 si no se entiende).
pub fn lado_imagen(b: &[u8], tipo: &str) -> u32 {
    if tipo == "image/png" {
        if b.len() < 24 || &b[..4] != b"\x89PNG" {
            return 0;
        }
        return u32_be(b, 16).max(u32_be(b, 20));
    }
    if b.len() < 4 || b[0] != 0xFF || b[1] != 0xD8 {
        return 0;
    }
    let mut i = 2;
    while i + 9 < b.len() {
        if b[i] != 0xFF {
            return 0;
        }
        let marcador = b[i + 1];
        let tramo = ((b[i + 2] as usize) << 8) | b[i + 3] as usize;
        if (0xC0..=0xCF).contains(&marcador) && ![0xC4, 0xC8, 0xCC].contains(&marcador) {
            let alto = ((b[i + 5] as u32) << 8) | b[i + 6] as u32;
            let ancho = ((b[i + 7] as u32) << 8) | b[i + 8] as u32;
            return alto.max(ancho);
        }
        if tramo < 2 {
            return 0;
        }
        i += 2 + tramo;
    }
    0
}

// --- Avatares VRM (como semilla/core/avatar.gd) ------------------------------------

pub const MAX_BYTES_AVATAR: usize = 32 * 1024 * 1024;
const HUESOS_NECESARIOS: &[&str] = &[
    "hips", "spine", "head", "leftUpperArm", "leftLowerArm", "rightUpperArm", "rightLowerArm",
    "leftUpperLeg", "leftLowerLeg", "rightUpperLeg", "rightLowerLeg",
];

pub fn huella_valida(h: &str) -> bool {
    h.len() == 64 && h.bytes().all(|c| c.is_ascii_hexdigit())
}

/// Revisa un .vrm (VRM 0.x o 1.0) sin abrirlo. Devuelve (título, versión: 0 o 1).
pub fn validar_vrm(bytes: &[u8]) -> Result<(String, u8), String> {
    if bytes.len() > MAX_BYTES_AVATAR {
        return Err(format!("El avatar pesa {:.1} MB (máximo {} MB).", bytes.len() as f64 / 1048576.0, MAX_BYTES_AVATAR / 1048576));
    }
    let json = validar_glb(bytes, "avatar")?;
    let Some(Value::Object(ext)) = json.get("extensions") else {
        return Err("No es un avatar VRM (sin extensiones).".into());
    };
    let mut huesos: Vec<(String, i64)> = vec![];
    let (version, titulo) = if let Some(Value::Object(vrm)) = ext.get("VRMC_vrm") {
        for (nombre, h) in vrm.get("humanoid").and_then(|h| h.get("humanBones")).and_then(Value::as_object).into_iter().flatten() {
            if let Some(n) = h.get("node").and_then(Value::as_f64) {
                huesos.push((nombre.clone(), n as i64));
            }
        }
        (1, texto(vrm.get("meta").and_then(|m| m.get("name"))))
    } else if let Some(Value::Object(vrm)) = ext.get("VRM") {
        for h in vrm.get("humanoid").and_then(|h| h.get("humanBones")).and_then(Value::as_array).into_iter().flatten() {
            if let Some(n) = h.get("node").and_then(Value::as_f64) {
                huesos.push((texto(h.get("bone")), n as i64));
            }
        }
        (0, texto(vrm.get("meta").and_then(|m| m.get("title"))))
    } else {
        return Err("No es un avatar VRM (falta la extensión VRM o VRMC_vrm).".into());
    };
    let nodos = lista(&json, "nodes").len() as i64;
    for nombre in HUESOS_NECESARIOS {
        match huesos.iter().find(|(n, _)| n == nombre) {
            Some((_, i)) if *i >= 0 && *i < nodos => {}
            _ => return Err(format!("Al avatar le falta el hueso '{nombre}'.")),
        }
    }
    Ok((titulo.chars().take(80).collect(), version))
}

// --- La caja de un modelo (para los sólidos) -------------------------------------

type Matriz = [[f64; 4]; 4];

fn identidad() -> Matriz {
    let mut m = [[0.0; 4]; 4];
    for (i, fila) in m.iter_mut().enumerate() {
        fila[i] = 1.0;
    }
    m
}

fn multiplicar(a: &Matriz, b: &Matriz) -> Matriz {
    let mut r = [[0.0; 4]; 4];
    for i in 0..4 {
        for j in 0..4 {
            r[i][j] = (0..4).map(|k| a[i][k] * b[k][j]).sum();
        }
    }
    r
}

fn numeros(v: Option<&Value>, n: usize) -> Option<Vec<f64>> {
    let a = v?.as_array()?;
    (a.len() == n).then(|| a.iter().map(|x| x.as_f64().unwrap_or(0.0)).collect())
}

/// Transformación local de un nodo glTF (matriz, o traslación, rotación y escala).
fn local(nodo: &Value) -> Matriz {
    if let Some(m) = numeros(nodo.get("matrix"), 16) {
        let mut r = [[0.0; 4]; 4];
        for (c, columna) in m.chunks(4).enumerate() {
            for (f, x) in columna.iter().enumerate() {
                r[f][c] = *x; // glTF guarda las matrices por columnas
            }
        }
        return r;
    }
    let t = numeros(nodo.get("translation"), 3).unwrap_or(vec![0.0; 3]);
    let q = numeros(nodo.get("rotation"), 4).unwrap_or(vec![0.0, 0.0, 0.0, 1.0]);
    let s = numeros(nodo.get("scale"), 3).unwrap_or(vec![1.0; 3]);
    let (x, y, z, w) = (q[0], q[1], q[2], q[3]);
    let rot = [
        [1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - z * w), 2.0 * (x * z + y * w)],
        [2.0 * (x * y + z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - x * w)],
        [2.0 * (x * z - y * w), 2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)],
    ];
    let mut m = identidad();
    for f in 0..3 {
        for c in 0..3 {
            m[f][c] = rot[f][c] * s[c];
        }
        m[f][3] = t[f];
    }
    m
}

/// La caja (mínimo, máximo) de todas las mallas del modelo, con sus transformaciones.
fn caja_glb(json: &Map<String, Value>) -> Option<(V3, V3)> {
    cajas_glb(json).into_iter().reduce(|(a, b), (c, d)| {
        (V3::new(a.x.min(c.x), a.y.min(c.y), a.z.min(c.z)), V3::new(b.x.max(d.x), b.y.max(d.y), b.z.max(d.z)))
    })
}

/// Una caja (mínimo, máximo) por cada nodo con malla, en el espacio del modelo (como cada
/// MeshInstance3D en `core/mundo.gd`). Si hay más de MAX_PIEZAS, las sobrantes se juntan en la última.
pub fn cajas_glb(json: &Map<String, Value>) -> Vec<(V3, V3)> {
    let mut cajas: Vec<(V3, V3)> = Vec::new();
    let nodos = lista(json, "nodes");
    let mut hijos_de_alguien = vec![false; nodos.len()];
    for n in nodos {
        for h in n.get("children").and_then(Value::as_array).into_iter().flatten() {
            if let Some(i) = entero(h).map(|i| i as usize).filter(|i| *i < nodos.len()) {
                hijos_de_alguien[i] = true;
            }
        }
    }
    let escena = json.get("scene").and_then(entero).unwrap_or(0) as usize;
    let raices: Vec<usize> = match lista(json, "scenes").get(escena).and_then(|e| e.get("nodes")).and_then(Value::as_array) {
        Some(r) => r.iter().filter_map(|i| entero(i).map(|i| i as usize)).filter(|i| *i < nodos.len()).collect(),
        None => (0..nodos.len()).filter(|i| !hijos_de_alguien[*i]).collect(),
    };
    // En preorden, como find_children en Godot: la pila recibe los hermanos al revés.
    let mut pila: Vec<(usize, Matriz, usize)> = raices.into_iter().rev().map(|i| (i, identidad(), 0)).collect();
    while let Some((i, padre, profundidad)) = pila.pop() {
        if profundidad > 64 {
            continue;
        }
        let nodo = &nodos[i];
        let m = multiplicar(&padre, &local(nodo));
        if let Some(malla) = elemento(json, "meshes", nodo.get("mesh")) {
            let (mut min, mut max) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
            for p in malla.get("primitives").and_then(Value::as_array).into_iter().flatten() {
                let Some(a) = elemento(json, "accessors", p.get("attributes").and_then(|a| a.get("POSITION"))) else { continue };
                let (Some(lo), Some(hi)) = (numeros(a.get("min"), 3), numeros(a.get("max"), 3)) else { continue };
                for esquina in 0..8 {
                    let v = [
                        if esquina & 1 == 0 { lo[0] } else { hi[0] },
                        if esquina & 2 == 0 { lo[1] } else { hi[1] },
                        if esquina & 4 == 0 { lo[2] } else { hi[2] },
                    ];
                    for f in 0..3 {
                        let x = m[f][0] * v[0] + m[f][1] * v[1] + m[f][2] * v[2] + m[f][3];
                        min[f] = min[f].min(x);
                        max[f] = max[f].max(x);
                    }
                }
            }
            if min[0].is_finite() {
                let caja = (V3::new(min[0], min[1], min[2]), V3::new(max[0], max[1], max[2]));
                if cajas.len() < MAX_PIEZAS {
                    cajas.push(caja);
                } else if let Some(u) = cajas.last_mut() {
                    *u = (V3::new(u.0.x.min(caja.0.x), u.0.y.min(caja.0.y), u.0.z.min(caja.0.z)),
                          V3::new(u.1.x.max(caja.1.x), u.1.y.max(caja.1.y), u.1.z.max(caja.1.z)));
                }
            }
        }
        for h in nodo.get("children").and_then(Value::as_array).into_iter().flatten().rev() {
            if let Some(h) = entero(h).map(|h| h as usize).filter(|h| *h < nodos.len()) {
                pila.push((h, m, profundidad + 1));
            }
        }
    }
    cajas
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn enteros_escritos_con_decimales() {
        // Un glTF puede escribir 1234 como 1234.0 (Godot lo hace): se lee igual, y no sirve para
        // saltarse un límite.
        assert_eq!(entero(&serde_json::json!(1234)), Some(1234));
        assert_eq!(entero(&serde_json::json!(1234.0)), Some(1234));
        assert_eq!(entero(&serde_json::json!(12.5)), None);
        assert_eq!(entero(&serde_json::json!(-3.0)), None);
        assert_eq!(entero(&serde_json::json!("7")), None);
    }

    /// Un .glb mínimo: un cubo de 2×4×2 movido 1 m hacia arriba.
    fn cubo() -> Vec<u8> {
        let json = json!({
            "asset": {"version": "2.0"},
            "scenes": [{"nodes": [0]}],
            "nodes": [{"mesh": 0, "translation": [0, 1, 0]}],
            "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
            "accessors": [{"count": 8, "type": "VEC3", "componentType": 5126, "min": [-1, -2, -1], "max": [1, 2, 1]}],
        })
        .to_string();
        let mut j = json.into_bytes();
        while j.len() % 4 != 0 {
            j.push(b' ');
        }
        let mut b = vec![];
        b.extend_from_slice(&0x4654_6C67u32.to_le_bytes());
        b.extend_from_slice(&2u32.to_le_bytes());
        b.extend_from_slice(&((20 + j.len()) as u32).to_le_bytes());
        b.extend_from_slice(&(j.len() as u32).to_le_bytes());
        b.extend_from_slice(&0x4E4F_534Au32.to_le_bytes());
        b.extend_from_slice(&j);
        b
    }

    #[test]
    fn modelo_y_su_caja() {
        let caja = validar("modelo", "glb", &cubo()).unwrap().unwrap();
        assert_eq!(caja, (V3::new(-1.0, -1.0, -1.0), V3::new(1.0, 3.0, 1.0)));
        let mut dañado = cubo();
        dañado[8] = 0;
        assert!(validar("modelo", "glb", &dañado).unwrap_err().contains("incompleto"));
    }

    #[test]
    fn piezas_de_un_arco() {
        // Dos pilares y un dintel (hijo de un nodo vacío movido 3 m arriba).
        let j = json!({
            "scenes": [{"nodes": [0, 1, 2]}],
            "nodes": [{"mesh": 0, "translation": [-2, 1, 0]}, {"mesh": 0, "translation": [2, 1, 0]},
                      {"translation": [0, 3, 0], "children": [3]}, {"mesh": 1}],
            "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}, {"primitives": [{"attributes": {"POSITION": 1}}]}],
            "accessors": [{"min": [-0.5, -1, -0.5], "max": [0.5, 1, 0.5]}, {"min": [-2.5, -0.5, -0.5], "max": [2.5, 0.5, 0.5]}],
        });
        let piezas = cajas_glb(j.as_object().unwrap());
        assert_eq!(piezas.len(), 3);
        assert_eq!(piezas[0], (V3::new(-2.5, 0.0, -0.5), V3::new(-1.5, 2.0, 0.5)));
        assert_eq!(piezas[2], (V3::new(-2.5, 2.5, -0.5), V3::new(2.5, 3.5, 0.5)));
        // Por el hueco del medio (x = 0, y = 1) no pasa ninguna pieza; la caja entera sí lo tapa.
        let tapa = |(a, b): &(V3, V3)| a.x <= 0.0 && 0.0 <= b.x && a.y <= 1.0 && 1.0 <= b.y;
        assert!(!piezas.iter().any(tapa));
        assert!(tapa(&caja_glb(j.as_object().unwrap()).unwrap()));
    }

    #[test]
    fn imagenes_y_sonidos() {
        let mut png = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR".to_vec();
        png.extend_from_slice(&64u32.to_be_bytes());
        png.extend_from_slice(&5000u32.to_be_bytes());
        assert!(validar("textura", "png", &png).unwrap_err().contains("5000 píxeles"));
        assert!(validar("textura", "png", b"no es una imagen").is_err());
        assert!(validar("sonido", "wav", b"RIFF\0\0\0\0WAVEfmt ").is_ok());
        assert!(validar("sonido", "ogg", b"RIFF....").is_err());
        assert!(validar("textura", "glb", &png).is_err());
    }

    #[test]
    fn declaracion() {
        let d = |v: Value| v.as_object().unwrap().clone();
        assert!(validar_declaracion(&d(json!({"recursos": {"torre": {"tipo": "modelo", "archivo": "../x.glb"}}}))).is_err());
        assert!(validar_declaracion(&d(json!({"recursos": {"torre": {"tipo": "modelo", "archivo": "torre.png"}}}))).is_err());
        let error = validar_declaracion(&d(json!({"recursos": {}, "musica": "tema"}))).unwrap_err();
        assert!(error.contains("'tema', que no está en 'recursos'"), "{error}");
        assert!(validar_declaracion(&d(json!({"recursos": {"tema": {"tipo": "sonido", "archivo": "tema.ogg"}}, "musica": "tema"}))).is_ok());
    }
}
