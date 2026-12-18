# Prisma 0.3 · Descarga y conversión

Para macOS 13 o posterior en un Mac con Apple Silicon. La aplicación incluye FFmpeg, yt-dlp y Deno. La conversión de archivos locales funciona sin conexión.

## Descargar en un paso

1. En **Descargar**, pega el enlace HTTPS de un vídeo, una página compatible o un archivo multimedia.
2. Elige **Audio** para obtener solo el sonido, incluso desde un vídeo. Selecciona WAV 24, WAV 16, FLAC, MP3, AIFF, M4A, AAC u OPUS. En **Vídeo** puedes elegir MP4, MOV, MKV o WEBM. **Imagen** guarda un fotograma. **Original** conserva el formato descargado sin recodificar. Si hay dos pistas separadas, el descargador puede unirlas.
3. Pulsa la carpeta para elegir el destino. Por defecto se usa Descargas. Pulsa **Descargar en FLAC** o el botón del formato elegido. Puedes cancelar mientras se procesa.
4. **Finder** muestra el resultado. El historial solo dura la sesión. Los archivos permanecen en disco y los nombres repetidos se numeran.

En **Descargas**, cada canción muestra el códec del audio recibido, su tasa media, la frecuencia de muestreo y los canales cuando están disponibles. Prisma analiza la primera pista de audio antes de convertirla. La media se calcula con los bytes y la duración de sus paquetes, sin contar el vídeo, la carátula o las etiquetas.

Por ejemplo, si eliges WAV de 24 bits y recibes un MP3 a 320 kb/s, la ficha indica **Origen · MP3 · 320 kb/s de media** y **Salida · WAV de 24 bits**. La tasa describe el archivo recibido. Por sí sola no mide la fidelidad de la grabación ni permite saber si hubo conversiones anteriores.

La opción **Auto** mantiene la frecuencia de origen cuando el códec lo permite. WAV y FLAC evitan una nueva compresión con pérdida. No recuperan detalle descartado por la fuente.

Usa solo enlaces a contenido que tengas permiso para descargar. La compatibilidad con YouTube y [otros sitios](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md) depende de cada servicio y de la versión de yt-dlp. No se importan sesiones ni cookies. No se admiten contenidos con DRM, emisiones en directo ni descargas masivas. Un enlace con varios elementos procesa como máximo uno.

## Archivos locales

Arrastra archivos o una carpeta. Puedes marcar IN y OUT en el reproductor o indicar segundos por archivo. OUT 0 conserva el resto. **Convertir** aplica el formato elegido a toda la cola sin sustituir originales. La vista previa depende de AVFoundation, que admite menos formatos que FFmpeg.

## Ejecutar desde el código

En un Mac con Xcode instalado y seleccionado, abre Terminal en la carpeta descomprimida y ejecuta:

```sh
bash "Abrir Prisma.command"
```

El lanzador compila la app en el primer uso y la abre. Puedes mover `Prisma/build/Prisma.app` a Aplicaciones. La firma es ad hoc, sin notarización de Apple. Gatekeeper puede impedir la apertura. Para recompilar después de editar el código y ejecutar las pruebas desde la raíz:

```sh
./Prisma/build.sh
./Prisma/test.sh
```

El flujo de GitHub Actions `Prisma standalone` también genera `Prisma-arm64.zip` en macOS al ejecutarse. El script verifica por SHA-256 imageio-ffmpeg 0.6.0 (FFmpeg 7.1), yt-dlp 2026.12.12 y Deno 2.9.9. Antes de redistribuir revisa las licencias en Contents/Resources, las obligaciones de [FFmpeg](https://ffmpeg.org/legal.html) y las de [yt-dlp](https://github.com/yt-dlp/yt-dlp#licensing), cuyo ejecutable incluye componentes GPLv3+.

## Pruebas portátiles

En Linux, con Swift 6.1, FFmpeg, yt-dlp, Deno y Python 3 en PATH, ejecuta `./Prisma/test.sh`. Se comprueba la sintaxis de la interfaz, se ejecutan las conversiones excepto HEIC y se prueba la descarga con un servidor HTTP de bucle local y contenido sintético. La interfaz SwiftUI, la firma y HEIC requieren macOS.

Después de las pruebas, `Prisma/build/Test/MacOS/DownloadCheck URL "WAV 24" CARPETA` ejecuta el mismo proceso con un enlace real. La carpeta debe existir. Sustituye WAV 24 por otro formato o por Original.
