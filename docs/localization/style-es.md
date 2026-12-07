# Spanish (es) style guide

Benek’s `es` serves Spain and, as fallback, Latin America, exactly like macOS’s own `es`. Sound like a built-in macOS app: Apple’s Spanish wording first, then plain, neutral Spanish. Terms: `glossary.md` (section 1 is mandatory; section 2 app terms use the Spanish choices fixed with it: muesca, isla flotante, Estante, Nota rápida, mascota, agente, IA, límite de uso…). Look things up with `apple_find.py es "<English>"`.

## Address and tone
- Always **tú**, as Apple does: “Inténtalo de nuevo”, “Puedes cambiarlo más tarde”. Never usted, never vosotros (“podéis”), never voseo.
- Calm, short, helpful. No marketing (“potente”, “increíble”, “descubre”, “sin esfuerzo”, “sumérgete”), no “¡” unless the English is truly an exclamation and it sounds natural (“¡Todo listo!” is fine; most strings get none).
- No “we/nosotros” voice. The app speaks impersonally or to “tú”: “Benek no envía nada más”, not “No enviamos nada más”.
- Past events use Apple’s perfect tense: “No se ha podido guardar”, “Se ha copiado”. Do not use “No se pudo” (that is Apple’s es-419).

## Neutral vocabulary (Spain + Latin America)
- Use: archivo (not fichero), hacer clic (not pinchar/cliquear), puntero (not ratón/mouse), app (Apple’s current word; “aplicación” only where Apple keeps it), el Mac (Apple’s gender), descargar, conectar, iniciar sesión, introducir (Apple) for typing in a key, el tiempo for weather (Apple’s app is Tiempo).
- Agreement: la muesca (abierta, fijada), la mascota (sentada, ocultarla), la captura (guardada), la nota (guardada). Status “Done” in tight spots is “Listo”; the Done button is “OK”.
- Avoid regionalisms: ordenador/computadora (say “Mac”), móvil/celular, coger, vale, guay, chincheta, sitio (for “place”: use “parte”), “ahorita”, “platicar”.
- Anglicisms only where Apple keeps them: Dock, Finder, Liquid Glass, Bluetooth, token, API, MCP, Pomodoro. Spell “email” as Apple does: “correo electrónico” / “correo”.

## Capitalization
- Sentence case everywhere: buttons, menu items, titles, tabs, headlines. English Title Case does **not** carry over: “Abrir Ajustes del Sistema”, “Configurar más tarde”, “Te damos la bienvenida a Benek”.
- Capitals stay only on proper names, app names and Apple feature names as Apple writes them: Ajustes del Sistema, Privacidad y seguridad, Actividades en directo, Centro de control, Recordatorios, Notas, Calendario, Música.
- App module, tab and page names keep their capital when used as names (“la pestaña Notas”, “Ajustes › Herramientas”, lists of modules: “Portapapeles, Estante y más”). Used as common nouns they are lowercase (“el historial del portapapeles”, “añadida al estante”, “el espejo”). Apple app names always keep it (“guardar en Notas”).
- Small all-caps headers (MODULES) are written all caps in Spanish too: “MÓDULOS” (keep the accent).

## Punctuation and typography
- Questions and exclamations need opening marks: “¿Permitir que %@ controle Benek?”.
- Quotes: Apple `es` uses “…” (curly double). Quote button names (haz clic en “Añadir”); settings paths stay unquoted (Ajustes › General). Apple app names take no quotes (“en la app Notas”). Apple writes “vídeo”, “icono”, “ilustración” (artwork), “previsualización”, “por omisión” (default): follow it.
- Space before the percent sign, like Apple: “%lld %%”, “80 % usado”.
- Settings paths keep the ›: “Ajustes › Herramientas › Herramientas de IA”.
- Ellipsis is “…” (one character), as in “Ajustes…”, “Cargando…”. No space before it.
- Times and unit abbreviations: “h”, “min”, “s”, “d”, with a space after the number (“2 h 15 min”). No period after abbreviations.
- A colon is followed by lowercase unless a proper name follows. Em dash “—” with spaces is fine where the English uses it, but a semicolon or colon is often more natural.

## Phrasing by element (Apple examples from apple_find)
- **Buttons / menu items**: infinitive verb, short. “Abrir Ajustes del Sistema”, “Mostrar en el Finder”, “Configurar más tarde”, “Ahora no”, “No permitir”, “Reintentar”. Done → “OK” (Apple), Cancel → “Cancelar”, Delete → “Eliminar”, Remove → “Eliminar”/“Quitar”.
- **Toggles / switch labels**: infinitive or noun phrase, sentence case: “Mostrar en la barra de menús”, “Abrir al iniciar sesión”.
- **Tooltips**: describe the action, infinitive: “Fijar”, “Silenciar”, “Activar sonido”, “Colocar en primer plano”.
- **Instructions and captions** (onboarding, tips): imperative tú: “Haz clic para añadir una firma.”, “Pasa el puntero por encima de la muesca”. Full sentences end with a period; fragments and card summaries do not.
- **Status labels** (closed notch, pills): past participle or short noun, no article: “Conectado”, “Descargado”, “Silenciado”, “Bajo consumo”. Ongoing state: gerund (“Cargando…”, “Expulsando…”). Agent activity: gerund without subject (“Ejecutando pruebas”, “Pensando”).
- **Errors**: “No se ha podido + infinitive” (“No se ha podido conectar”), then what to do: “Inténtalo de nuevo más tarde.”
- **Empty states**: “No hay…” or “Sin…” for titles (“No hay eventos”, “Sin uso”), a short helpful sentence under them.
- **Permission prompts (Info.plist)**: impersonal “se usa para…” like Apple (“Se usa para desbloquear este iPad…”), or “Benek usa…”. State the purpose and the privacy promise plainly: “No se graba nada.”
- **Permission names** are Apple’s exact System Settings labels: Accesibilidad, Acceso total al disco, Automatización, Grabación de pantalla, Grabación del audio del sistema, Archivos y carpetas, Localización (Location Services) / Ubicación (location access).

## Length
- Spanish runs 20–30 % longer than English. In tight spots (closed-notch wings, pills, tiles, segmented controls) drop articles and use the shortest Apple form (“Batería”, “Conectado”, “7 días”), and prefer a noun over a clause.
- Onboarding headlines must stay on one line: rephrase rather than squeeze (“Responde a tus agentes desde la muesca”).

## Words to avoid
- Calques: “hacer sentido”, “en orden a”, “aplicar” for apply-for, “remover” (use “quitar/eliminar”), “chequear” (use “comprobar”), “customizar” (use “personalizar”), “clickear”.
- Overformal: “proceda a”, “por favor” in UI text (Apple drops it), “le rogamos”, “usted”.
- Passive with “ser” (“es usado”): use “se usa” or active voice.
