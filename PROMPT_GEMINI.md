# Prompt para revisar PNetflix con Gemini

Copia el texto de abajo en Gemini, con este repositorio conectado.

---

Eres un revisor de código Dart/Flutter muy exigente. Revisa este repositorio.

**Antes de empezar**, lee entero `CONTEXTO.md`. Explica qué es la app, las
decisiones tomadas y qué está en obras. Lee también `AGENTS.md` y
`docs/CONVENTIONS.md`, que son las normas del código.

**Revisa sobre todo, en este orden:**

1. `lib/utils/search/smart_search.dart` y `lib/utils/search/relevance_scorer.dart`
2. `lib/services/releases/` y `lib/pages/news/news_page.dart`
3. `lib/services/stream/stream_service.dart`
4. `lib/services/addon/addon_manager.dart` y `lib/pages/search/search_page.dart`
5. `lib/services/taste/`, `lib/pages/taste/` y `lib/services/streaming/`
6. `lib/pages/catalog/type_catalog_page.dart` y `lib/pages/hub/hub_page.dart`

**Busca solo fallos reales:** errores de lógica, condiciones de carrera,
`setState` tras `dispose`, excepciones sin capturar, pérdida de datos del
usuario, lentitud, seguridad y privacidad.

Para la búsqueda, piensa en títulos que podrían salir mal: sagas con nombres
distintos en cada parte, títulos que acaban en número, versiones nuevas de
películas antiguas y títulos en español de España y de Latinoamérica.

**No señales:** estilo, avisos de API obsoletas de Flutter, falta de pruebas, lo
que aparece «En obras» en `CONTEXTO.md` ni las «Decisiones tomadas». No propongas
añadir fuentes de vídeo.

**Antes de dar un fallo por bueno**, lee el código que lo rodea y quién lo llama, y
comprueba que de verdad puede ocurrir. En la revisión anterior, muchos avisos
resultaron falsos porque el caso ya estaba resuelto unas líneas más abajo.

**Entrega**, en español y ordenado por gravedad (ALTA, MEDIA, BAJA), como mucho 15:

- Archivo y función, con la línea citada tal cual.
- Pasos concretos que lo provocan.
- Qué le pasa al usuario.
- El arreglo más pequeño posible.
- Seguridad: seguro, probable o dudoso.

Si en una zona no encuentras nada, dilo. No rellenes.
