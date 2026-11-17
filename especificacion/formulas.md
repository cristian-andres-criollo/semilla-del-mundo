# Fórmulas (versión 1)

Las fórmulas son **texto que escriben los creadores** en un `.seed` (reglas, condiciones y valores de los
eventos). Son una calculadora: no pueden llamar a nada fuera de esta especificación. Toda implementación de la
Semilla debe evaluarlas igual.

## Gramática

```
expresion    = o
o            = y { "o" y }
y            = no { "y" no }
no           = "no" no | comparacion
comparacion  = suma [ ("<" | ">" | "<=" | ">=" | "==" | "!=") suma ]
suma         = producto { ("+" | "-") producto }
producto     = signo { ("*" | "/" | "%") signo }
signo        = ("-" | "+") signo | potencia
potencia     = primario [ "^" signo ]                (asocia por la derecha: 2^3^2 = 2^9)
primario     = numero | variable | funcion "(" [ expresion { "," expresion } ] ")" | "(" expresion ")"
numero       = digitos [ "." digitos ] | "." digitos
variable     = letra { letra | digito | "." }        (no empieza ni termina en ".", sin "..")
letra        = "a".."z" | "A".."Z" | "_" | letras con tilde y ñ
```

Los espacios, tabuladores y saltos de línea separan; no tienen otro significado. Una fórmula puede ser también
un número JSON (`5` equivale a `"5"`).

## Valores

- Todo es un número decimal (doble precisión). Verdadero = 1, falso = 0; cualquier valor distinto de 0 es verdadero.
- Una variable que no existe vale **0**.
- `a / 0` y `a % 0` valen **0**. Un resultado que no es un número vale 0; uno infinito se limita a ±10⁹.
- `y` y `o` no evalúan la segunda parte si no hace falta. `==` y `!=` comparan con tolerancia mínima.

## Funciones

| Función | Resultado |
|---|---|
| `min(a, b, ...)` / `max(a, b, ...)` | El menor / mayor (al menos 1 valor) |
| `abs(x)` | Valor absoluto |
| `redondear(x)` / `piso(x)` / `techo(x)` | Al entero más cercano (0,5 hacia arriba) / hacia abajo / hacia arriba |
| `raiz(x)` | Raíz cuadrada (de 0 si x < 0) |
| `limitar(x, minimo, maximo)` | x dentro del rango |
| `si(condicion, entonces, si_no)` | Solo evalúa la rama elegida |
| `aleatorio(a, b)` | Entero al azar entre a y b, ambos incluidos |
| `azar()` | Decimal al azar entre 0 y 1 |

## Límites (una implementación debe rechazar la fórmula al cargar el mundo)

- Hasta **400 caracteres**, **300 nodos** y **40 niveles** de anidamiento.
- Funciones que no están en la tabla, símbolos desconocidos, paréntesis sin cerrar, valores de más o de menos en
  una función.
- Variables que el lugar donde se usa no permite (ver `mundo.md`: cada sección dice qué variables existen).

Referencia: `semilla/core/formula.gd`.
