# AXR Tube

[Русский](../README.md) · [English](README.en.md) · Español · [Українська](README.uk.md)

**Una app nativa para iPhone con biblioteca multimedia y un reproductor basado en AVPlayer.** AXR Tube está hecha con Swift y SwiftUI y reúne la búsqueda, las suscripciones, la cola de reproducción y los vídeos guardados.

## Qué puedes hacer

- Buscar vídeos, preparar una cola y volver a tu historial y tus listas de reproducción.
- Ver vídeos a pantalla completa o seguir viéndolos en el minirreproductor. Usar el audio en segundo plano y los controles de reproducción del sistema.
- Abrir sin conexión las descargas de vídeo y audio que ya hayan terminado. Guarda solo el contenido que tengas permiso para descargar.
- Abrir las transcripciones completas cuando estén disponibles. La nueva compilación de prueba ofrece las opciones de copiar todo el texto y guardarlo en Markdown.
- Enviar enlaces desde otras aplicaciones con el menú Compartir.

Son controles del reproductor; la disponibilidad del contenido y las transcripciones depende de la fuente.

## Así se ven las transcripciones

Las capturas muestran la vista de libro y el diseño adaptable con texto de ejemplo. Son de la rama pública, no de la última compilación de prueba. El [ejemplo de PDF de la rama pública](screenshots/transcript-pdf.png) muestra el diseño anterior: la nueva compilación de prueba no genera archivos PDF ni HTML nuevos.

<p>
  <img src="screenshots/transcript-book.png" alt="Transcripción en vista de libro" width="220">
  <img src="screenshots/adaptive-book.png" alt="Transcripción con diseño adaptable" width="220">
</p>

## Apariencia y estado del proyecto

La compilación de prueba **5.1 (10)** incluye tres temas: **Claro**, **Oscuro** y **Matrix**. Matrix tiñe de verde el texto y las miniaturas sin alterar el vídeo. La compilación se instaló y se abrió en un iPhone 17 Pro Max. No se han comprobado todos los casos de reproducción, incluido AirPlay en un televisor.

**La compilación de prueba y la rama pública pueden diferir.** Esta página no ofrece archivos IPA listos para instalar ni garantiza que todas las funciones estén ya en el código público.

### AirPlay en la compilación de prueba

La compilación de prueba busca recuperar la posición si un vídeo local realmente vuelve al principio en la misma ruta AirPlay al reanudar la reproducción. La compilación se instaló y se abrió en un iPhone; este caso aún no se ha probado en un televisor.

**Pausa automática durante AirPlay** está activada por defecto. Solo se aplica mientras AirPlay está activo; desactivarla no anula las pausas manuales ni las interrupciones del sistema iOS.

## Compilación

- Versión de destino: **iOS 26 o posterior**. Swift 6.2; se verificó la compilación de prueba con Xcode 27.3.
- Abre `AxrTube.xcworkspace` y selecciona el esquema `AxrTube`. Usa tu propia configuración de firma de Apple para instalarla en un iPhone.

## Licencia y contacto

El código del proyecto se distribuye bajo la [GNU GPL v3](../LICENSE). [Autoría](../NOTICE).

[Política de privacidad](../PRIVACY_POLICY.md) · [Informar de un problema](https://github.com/axrbarsic/AxrTube/issues)

Proyecto independiente, sin afiliación con Google LLC ni con YouTube.

[Vista previa vertical en ruso (MP4): montaje sin sonido de capturas, no grabación de pantalla.](media/transcript-preview-ru.mp4)
