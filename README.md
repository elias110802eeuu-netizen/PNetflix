# PNetflix

Películas, series, anime y TV en vivo en Android, iPhone y Mac. El catálogo viene puesto;
lo que se reproduce sale de los **addons** que instales en Ajustes → Complementos
(son los mismos de Stremio). De fábrica trae uno de cine de dominio público.

## Instalar

Los archivos están en **[Descargas](../../releases/latest)**.

### Android (Samsung y demás)

1. En el teléfono, descarga `PNetflix-Android-arm64.apk` y ábrelo. En una
   tele o un móvil antiguo, `PNetflix-Android-universal.apk`.
2. Si pregunta, permite **instalar apps desconocidas** a tu navegador.
3. Pulsa **Instalar**.

En un Samsung, si no deja: **Ajustes → Seguridad y privacidad → Bloqueador
automático**, apágalo mientras instalas y vuelve a encenderlo después.

Es gratis y no caduca. Para actualizar, se instala la nueva encima.

### iPhone

Necesitas un Mac con Xcode (gratis) y el cable.

**Solo la primera vez**

1. En el Mac: **Xcode → Ajustes → Cuentas → +** y entra con tu Apple ID.
2. Conecta el iPhone, desbloquéalo y pulsa **Confiar**.

**Instalar y renovar**

3. Descarga y descomprime `PNetflix-iPhone.zip`, y abre **Instalar en iPhone**.

**Al terminar, solo la primera vez**

4. En el iPhone, si lo pide: **Ajustes → Privacidad y seguridad → Modo de
   desarrollador**. Se reinicia; vuelve a abrir el instalador.
5. **Ajustes → General → VPN y gestión de dispositivos → tu Apple ID → Confiar**.

Si el Mac no te deja abrir el instalador: **Ajustes del Sistema → Privacidad y
seguridad → Abrir igualmente**.

| | Coste | Cada cuánto hay que renovar |
|---|---|---|
| Apple ID normal | Gratis | 7 días: conectar el cable y repetir el paso 3 |
| Cuenta de desarrollador de Apple | 99 USD al año | 1 año |
| La misma, con TestFlight | Incluido | 90 días; se instala tocando un enlace, sin cable |

El límite de 7 días lo pone Apple. Renovar no borra nada.

### Mac (Apple Silicon)

Abre `PNetflix-macOS.dmg` y arrastra PNetflix a Aplicaciones. La primera vez, macOS
avisa: **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

### Windows

Abre `PNetflix-Windows-Setup.exe`. Si Windows avisa de que no conoce la app:
**Más información → Ejecutar de todas formas**.

## Ver en la tele

En el reproductor, el icono de enviar busca las pantallas de tu wifi: **AirPlay**,
**Chromecast** y **Smart TV sin Google** (DLNA). Si la tuya no sale, activa DLNA o
«compartir contenido» en los ajustes de la tele.

## Qué hay en cada carpeta

| | |
|---|---|
| `lib/` | La app |
| `apple/`, `ios/`, `macos/` | Lo propio de iPhone y Mac |
| `android/` | Lo propio de Android |
| `windows/`, `linux/`, `flatpak/`, `installer/` | Heredado de PlayTorrioMov; sin probar aquí |
| `instalar/` | El instalador para iPhone |
| `test/` | Pruebas |
| `docs/` | Documentación técnica del proyecto original |
| [CONTEXTO.md](CONTEXTO.md) | Qué es, qué se decidió y qué falta. **Empieza por aquí** |
| [PROMPT_GEMINI.md](PROMPT_GEMINI.md) | Instrucciones para que Gemini revise el código |
| [CHANGELOG.md](CHANGELOG.md) | Cambios de cada versión |

## Créditos y licencia

Fork de [PlayTorrioMov](https://github.com/MediaHub-Org/PlayTorrioMov), que
desciende de PlayTorrioV3, de Ayman. Licencia [GPL-3.0](LICENSE). No está afiliado a
Netflix.
