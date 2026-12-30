# untitled-dl

Herramienta de linea de comandos escrita en Bash y Zsh para archivar proyectos musicales desde `untitled.stream`. Extrae automaticamente los metadatos del album, descarga la imagen de portada, resuelve las URLs firmadas de cada pista e incrusta las etiquetas ID3v2 junto con la caratula en los archivos MP3 resultantes.

```text
              _   _ _   _          _           _ _ 
  _   _ _ __ | |_(_) |_| | ___  __| |       __| | |

 | | | | '_ \| __| | __| |/ _ \/ _` |_____ / _` | |
 | |_| | | | | |_| | |_| |  __/ (_| |_____| (_| | |
  \__,_|_| |_|\__|_|\__|_|\___|\__,_|      \__,_|_|
                                                   
  untitled.stream CLI Archiver v1.0.0
```

## Caracteristicas

- Disponible en dos versiones independientes: Bash (`untitled-dl.sh`) y Zsh nativo (`untitled-dl.zsh`).
- Resolucion dinamica de enlaces firmados a traves de la API interna de almacenamiento.
- Descarga de la imagen de portada original (`cover.jpg`).
- Etiquetado automatico ID3v2.3 (titulo, artista, album, numero de pista y caratula incrustada) mediante `ffmpeg`.
- Sin dependencias externas de terceros mas alla de herramientas estandar de sistema.

## Requisitos

El sistema debe contar con las siguientes utilidades instaladas y accesibles en el `PATH`:

- `bash` (v4.0+) o `zsh` (v5.0+)
- `curl`
- `python3`
- `ffmpeg`

### Instalacion de dependencias en macOS (Homebrew)

```zsh
brew install python ffmpeg
```

### Instalacion de dependencias en Debian / Ubuntu

```bash
sudo apt update && sudo apt install -y curl python3 ffmpeg
```

## Instalacion

1. Clona este repositorio o descarga el script correspondiente a tu interprete de comandos:

```bash
git clone https://github.com
cd untitled-dl
```

2. Asigna permisos de ejecucion:

```bash
chmod +x untitled-dl.sh untitled-dl.zsh
```

## Uso

### Sintaxis basica

Con Zsh:
```zsh
./untitled-dl.zsh [opciones] "<URL_DEL_PROYECTO>"
```

Con Bash:
```bash
./untitled-dl.sh [opciones] "<URL_DEL_PROYECTO>"
```

### Opciones disponibles

| Opcion | Descripcion |
| :--- | :--- |
| `-o <dir>` | Especifica el directorio de destino donde se creara la carpeta del album (por defecto: directorio actual). |
| `-c <cookie>` | Proporciona el valor de la cookie `cf_clearance` para superar el filtro de Cloudflare Turnstile. |
| `-h` | Muestra el mensaje de ayuda y las opciones disponibles. |

### Ejemplos

Descargar un proyecto en el directorio actual:
```zsh
./untitled-dl.zsh "https://untitled.stream"
```

Descargar en una ruta especifica (por ejemplo, la carpeta Musica):
```zsh
./untitled-dl.zsh -o ~/Music "https://untitled.stream"
```

## Gestion de Cloudflare Turnstile (`-c`)

El dominio de almacenamiento (`sb.untitled.stream`) utiliza proteccion antibots de Cloudflare. Si al ejecutar el script recibes un error indicando que Cloudflare ha bloqueado la descarga:

1. Abre la URL del proyecto en tu navegador habitual (Safari, Chrome o Firefox) y deja que cargue la pagina.
2. Abre las Herramientas para desarrolladores (`Cmd + Option + I` en macOS o `F12` en Linux).
3. Dirigete a la pestaña **Almacenamiento** (Safari/Firefox) o **Aplicacion** (Chrome) -> **Cookies**.
4. Localiza la cookie llamada `cf_clearance` y copia su valor.
5. Ejecuta el script pasando dicho valor mediante el parametro `-c`:

```zsh
./untitled-dl.zsh -c "VALOR_COPIADO_DE_CF_CLEARANCE" -o ~/Music "https://untitled.stream"
```

## Estructura de salida

Al finalizar la ejecucion, se generara un directorio con el nombre del album contendo las pistas numeradas y la portada:

```text
Nombre del Album/
├── cover.jpg
├── 01 - Primera Pista.mp3
├── 02 - Segunda Pista.mp3
└── 03 - Tercera Pista.mp3
```

## Aviso legal

Esta herramienta esta pensada unicamente para el archivo personal y copias de seguridad de proyectos propios o material autorizado por sus creadores. Respeta los derechos de autor y los terminos de servicio de la plataforma.

## Licencia

Distribuido bajo la licencia MIT. Consulta el archivo `LICENSE` para mas informacion.

