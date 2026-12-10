# Editor visual de etiquetas para Koha

Plugin para Koha 24.11 que agrega un editor visual por bloques al creador de
etiquetas. Utiliza los lotes, las plantillas de hoja y los perfiles de impresora
existentes en Koha, sin reemplazarlos ni modificarlos.

La versión actual es `0.5.2` y fue validada con Koha `24.11.21`. La interfaz
está disponible en español.

La clase técnica se mantiene desde `0.4.0`. Es
`Koha::Plugin::Ar::Bibliotech::VisualLabelStudio` y usa el espacio de nombres
`visual_label_studio`. Las actualizaciones reutilizan la tabla histórica de
diseños.

## Descarga e instalación

El paquete instalable se publica en la sección
[Releases](https://github.com/lzappani/koha-plugin-visual-label-editor/releases).
Para la versión actual:

- [`koha-plugin-visual-label-editor-0.5.2.kpz`](https://github.com/lzappani/koha-plugin-visual-label-editor/releases/download/v0.5.2/koha-plugin-visual-label-editor-0.5.2.kpz)
- [`koha-plugin-visual-label-editor-0.5.2.kpz.sha256`](https://github.com/lzappani/koha-plugin-visual-label-editor/releases/download/v0.5.2/koha-plugin-visual-label-editor-0.5.2.kpz.sha256)

Compruebe la suma antes de instalar:

```sh
sha256sum -c koha-plugin-visual-label-editor-0.5.2.kpz.sha256
```

En macOS:

```sh
shasum -a 256 -c koha-plugin-visual-label-editor-0.5.2.kpz.sha256
```

Después, cargue el archivo `.kpz` desde **Administración > Plugins > Subir
plugin**. El servidor debe tener habilitados los plugins y la carga de plugins.

Si está instalada una versión `0.3.x`, desinstálela desde Koha y luego cargue
`0.5.2`. El método de desinstalación anterior no elimina la tabla de diseños.
Abra la herramienta desde **Administración > Complementos > Acciones** la
primera vez; este acceso no depende de que Plack haya renovado los enlaces del
menú global.

Si ya está instalada `0.4.0`, `0.5.0` o `0.5.1`, cargue `0.5.2` como una actualización normal.
Se conservan los diseños sin desinstalar el complemento. El personal necesita
los permisos de Koha para ejecutar herramientas de plugins (`plugins.tool`) y
crear etiquetas (`tools.label_creator`). Solo se ofrecen los lotes de la
biblioteca activa y los compartidos con código `NB`.

Para comprobar la actualización, abra el editor en una pestaña nueva y seleccione
un bloque de texto con **Signatura topográfica**. Debe aparecer el selector
**División de la signatura**.
La plantilla de cada versión tiene un nombre distinto para evitar que Koha
reutilice una copia compilada anterior. Si Koha sigue ejecutando el módulo
Perl anterior, pida a TIC que verifique la recarga de los procesos de Plack.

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
PDF. Si el código de un ejemplar es inválido, el editor identifica el ejemplar
y cancela la descarga completa. EAN-13 requiere los 13 dígitos, incluido el de
control. Las barras de la vista previa son ilustrativas.

El guardado conserva el lote y la posición inicial. Si otra persona guardó
cambios en el mismo diseño, el editor conserva el borrador y avisa del conflicto.
Abra el editor en otra pestaña para comparar la versión guardada antes de
descartar su trabajo.

Los diseños se guardan en una tabla propia. El plugin solo consulta los lotes,
plantillas y perfiles del creador de etiquetas. Desinstalarlo no elimina los
diseños visuales guardados, para evitar pérdida accidental de trabajo.

## División de la signatura

En **Editar elemento**, elija **Signatura topográfica** como dato de un bloque
de texto. La división se configura por bloque, incluso si imprime dos etiquetas
por ejemplar. Al guardar se conserva el modo elegido. La signatura del ejemplar
y las reglas de clasificación de Koha quedan intactas.

| División de la signatura | Resultado para `821.134.2 BOR v.1` |
| --- | --- |
| Sin dividir | `821.134.2 BOR v.1` con el ajuste habitual del bloque. Es la opción inicial. |
| Según la regla de Koha | Aplica la regla de división de la fuente del ejemplar. La vista previa identifica la regla del ejemplar de muestra. |
| En cada espacio | Tres renglones, `821.134.2`, `BOR` y `v.1`. Varios espacios seguidos cuentan como uno. |
| Solo en el primer espacio | Dos renglones, `821.134.2` y `BOR v.1`. |

El modo de Koha usa la fuente del ejemplar (`952$2` en MARC21) o, si falta,
`DefaultClassificationSource`. Admite Generic, Dewey, LCC y RegEx. Para CDU con
Generic, el plugin llama directamente a la rutina genérica. Si solo se busca
separar por espacios, se puede hacer sin cambiar la configuración de Koha.
Las reglas RegEx requieren el intérprete seguro de Koha disponible en 24.11.21.

Al dividir, la vista previa y el PDF respetan los saltos y reducen la letra
hasta el tamaño mínimo. Si la signatura sigue sin caber, la exportación se
detiene e identifica el ejemplar. Aumente la altura o el ancho del bloque, o
reduzca el tamaño mínimo. El texto anterior y posterior se conserva.

## Límites conocidos

- Solo se ha validado la serie Koha 24.11.
- Los bloques admiten texto y códigos de barras; todavía no admiten imágenes ni
  rotación.
- La vista previa del navegador aproxima las fuentes del PDF. La comprobación
  final debe hacerse con **Exportar lote completo (PDF)**.
- La creación y administración de lotes, plantillas y perfiles continúa en las
  pantallas nativas de Koha.

## Desarrollo

Para trabajar desde un clon de Git se necesitan `perl`, `node` (18 o posterior), `zip`, `unzip` y una implementación de
SHA-256 (`sha256sum` o `shasum`).

Ejecute las comprobaciones del repositorio:

```sh
./scripts/check.sh
```

En una instancia de laboratorio con un lote de etiquetas, ejecute
`scripts/lab-smoke.pl` desde el entorno Perl de Koha. La prueba usa una
transacción para revertir los diseños de ensayo. Para validar un lanzamiento,
cargue además el KPZ desde Koha tras abrir la versión anterior con la caché
de plantillas habilitada. Compruebe el guardado y la exportación por HTTP.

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
