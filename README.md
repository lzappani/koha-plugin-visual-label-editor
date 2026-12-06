# Editor visual de etiquetas para Koha

Plugin para Koha 24.11 que agrega un editor visual por bloques al creador de
etiquetas. Utiliza los lotes, las plantillas de hoja y los perfiles de impresora
existentes en Koha, sin reemplazarlos ni modificarlos.

La versión actual es `0.5.0` y fue validada con Koha `24.11.21`. La interfaz
está disponible en español.

Desde `0.4.0`, la clase técnica es
`Koha::Plugin::Ar::Bibliotech::VisualLabelStudio`. Koha la instala como un
complemento distinto de `VisualLabelEditor`, lo que permite activarla aun si
un proceso Plack conserva en memoria la clase anterior. La tabla histórica de
diseños se mantiene deliberadamente para conservar los datos existentes.

## Descarga e instalación

El paquete instalable se publica en la sección
[Releases](https://github.com/lzappani/koha-plugin-visual-label-editor/releases).
Para la versión actual:

- [`koha-plugin-visual-label-editor-0.5.0.kpz`](https://github.com/lzappani/koha-plugin-visual-label-editor/releases/download/v0.5.0/koha-plugin-visual-label-editor-0.5.0.kpz)
- [`koha-plugin-visual-label-editor-0.5.0.kpz.sha256`](https://github.com/lzappani/koha-plugin-visual-label-editor/releases/download/v0.5.0/koha-plugin-visual-label-editor-0.5.0.kpz.sha256)

Compruebe la suma antes de instalar:

```sh
sha256sum -c koha-plugin-visual-label-editor-0.5.0.kpz.sha256
```

En macOS:

```sh
shasum -a 256 -c koha-plugin-visual-label-editor-0.5.0.kpz.sha256
```

Después, cargue el archivo `.kpz` desde **Administración > Plugins > Subir
plugin**. El servidor debe tener habilitados los plugins y la carga de plugins.

Si está instalada una versión `0.3.x`, desinstálela desde Koha y luego cargue
`0.5.0`. El método de desinstalación anterior no elimina la tabla de diseños.
Abra la herramienta desde **Administración > Complementos > Acciones** la
primera vez; este acceso no depende de que Plack haya renovado los enlaces del
menú global.

Si ya está instalada `0.4.0`, cargue `0.5.0` como una actualización normal.
La clase, el espacio de nombres y la tabla de diseños son los mismos; no hace
falta desinstalar el plugin ni recrear los diseños.

El editor queda disponible dentro del creador de etiquetas de la interfaz
administrativa. El plugin agrega accesos al editor, pero no sustituye ninguna
pantalla ni archivo de Koha.

## Funcionamiento

Cada diseño visual pertenece al plugin y contiene bloques de texto o códigos de
barras. Los bloques pueden moverse, redimensionarse y configurarse para:

- mostrar título, autor, signatura, inventario, tipo de material, ISBN, ISSN o
  biblioteca;
- leer cualquier subcampo MARC;
- combinar un dato con texto fijo anterior o posterior;
- ajustar, envolver o recortar texto que excede el espacio disponible;
- crear dos etiquetas consecutivas por ejemplar y editar cada variante por
  separado;
- generar un PDF con las medidas de una plantilla y un perfil nativos.

La exportación procesa el lote nativo completo y requiere guardar primero el
diseño visual. El editor muestra de antemano cuántas etiquetas contendrá el
PDF.

Los diseños se guardan en una tabla propia. El plugin solo consulta los lotes,
plantillas y perfiles del creador de etiquetas. Desinstalarlo no elimina los
diseños visuales guardados, para evitar pérdida accidental de trabajo.

## Límites conocidos

- Solo se ha validado la serie Koha 24.11.
- Los bloques admiten texto y códigos de barras; todavía no admiten imágenes ni
  rotación.
- La vista previa del navegador aproxima las fuentes del PDF. La comprobación
  final debe hacerse con **Exportar lote completo (PDF)**.
- La creación y administración de lotes, plantillas y perfiles continúa en las
  pantallas nativas de Koha.

## Desarrollo

Requisitos locales: `perl`, `node`, `zip`, `unzip` y una implementación de
SHA-256 (`sha256sum` o `shasum`).

Ejecute las comprobaciones del repositorio:

```sh
./scripts/check.sh
```

Construya el paquete:

```sh
./scripts/build-kpz.sh
```

El resultado se guarda en `dist/`. Esa carpeta no forma parte del historial
Git; los paquetes destinados a instalación se adjuntan a una Release.

## Trazabilidad

Una versión publicada reúne cuatro elementos:

1. una etiqueta Git `vX.Y.Z`;
2. el código fuente asociado a esa etiqueta;
3. un `.kpz` cuyo `BUILD-INFO` identifica versión, repositorio y commit;
4. una suma SHA-256 publicada junto al paquete.

El procedimiento de publicación está documentado en
[CONTRIBUTING.md](CONTRIBUTING.md#publicar-una-versión).

## Licencia

Copyright (C) 2026 Leandro Zappani. Distribuido bajo GNU General Public
License, versión 3. Consulte [LICENSE](LICENSE).
