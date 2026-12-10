# Historial de cambios

Este archivo registra los cambios visibles para quienes instalan o administran
el plugin.

## 0.5.2 — 2026-12-10

- El bloque de signatura topográfica admite la regla de división de Koha,
  un corte en cada espacio o un corte solo en el primero. La configuración
  puede ser distinta en cada una de las dos etiquetas del ejemplar.
- Para CDU con la regla Generic, el editor aplica la rutina directamente.
  No hace falta crear una regla adicional en Koha.
- La vista previa y el PDF usan los mismos cortes. Si la signatura completa
  no cabe al tamaño mínimo, la exportación avisa qué ejemplar revisar.
- Los diseños anteriores conservan su formato hasta que se seleccione una
  división. Se mantienen la clase, el espacio de nombres y la tabla de diseños.

## 0.5.1 — 2026-12-10

- Plantilla de interfaz identificada por versión dentro del KPZ para impedir
  que `template_cache_dir` reutilice el HTML compilado de una versión anterior.
- Se conservan la identidad de `VisualLabelStudio` de la versión 0.4.0 y los
  diseños guardados. Se recuperan diseños antiguos aunque falte su formato nativo.
- El guardado conserva el lote y la posición inicial. Detecta cambios simultáneos,
  evita envíos duplicados y protege diseños con datos ilegibles.
- Los permisos y la biblioteca activa se comprueban también al abrir una muestra
  o exportar un lote mediante un enlace directo.
- Se corrigen el arrastre y el cambio de tamaño. Al cambiar rápidamente de lote,
  una respuesta atrasada ya no reemplaza la muestra actual.
- La exportación comprueba los códigos de barras, recorta el contenido de cada
  bloque y calcula los saltos de página incluso con diez columnas. Un error
  cancela el PDF antes de empezar la descarga.
- La compilación incluye solo archivos versionados y verifica que la plantilla
  del paquete coincida con el código fuente.

## 0.5.0 — 2026-12-05

- Conservación de la identidad técnica `VisualLabelStudio` introducida en
  `0.4.0`; la actualización reutiliza la misma clase y los mismos diseños.
- Normalización de texto UTF-8 para nombres, campos MARC y valores de los
  ejemplares, incluidas cadenas dañadas por una doble codificación anterior.
- Modo opcional de dos etiquetas consecutivas por ejemplar, con editores
  separados para la etiqueta 1 y la etiqueta 2.
- Exportación explícita del lote completo, con conteo previo de ejemplares y
  etiquetas; el diseño debe guardarse antes de descargar el PDF.
- Cancelación segura de la exportación si falta un ejemplar o no puede
  generarse un código de barras, evitando archivos PDF parciales.

## 0.4.0 — 2026-12-05

- Nueva identidad técnica `VisualLabelStudio`, instalada por Koha como una
  clase distinta de `VisualLabelEditor`.
- Carga inicial independiente de una copia anterior retenida en memoria por
  Plack.
- Conservación explícita de la tabla histórica y de los diseños existentes.
- Identificadores y enlaces propios para evitar colisiones con el complemento
  anterior.

## 0.3.2 — 2026-12-04

- JavaScript y CSS entregados dentro de la respuesta autenticada del plugin.
- Eliminación de la dependencia del alias Apache `/plugin/` para cargar el
  editor.
- Sin cambios en el esquema de datos ni en los recursos nativos de Koha.

## 0.3.1 — 2026-12-04

- Inclusión del aviso de copyright y de la licencia GPLv3 dentro del paquete
  instalable.
- Identificadores SPDX en los archivos fuente distribuidos.
- Sin cambios funcionales respecto de 0.3.0.

## 0.3.0 — 2026-12-04

- Integración visual con la navegación y los controles de Koha 24.11.
- Diseños visuales almacenados exclusivamente en una tabla del plugin.
- Lectura sin modificación de lotes, plantillas y perfiles nativos.
- Edición por bloques de texto y códigos de barras.
- Vista previa con datos de un ejemplar del lote seleccionado.
- Ajuste, envoltura y recorte de contenido que excede el bloque.
- Generación de PDF con las medidas de la plantilla y el perfil elegidos.
- Accesos al editor desde el creador de etiquetas nativo.

## 0.2.0 — 2026-12-04

- Primera interfaz integrada con la intranet de Koha.
- Acceso a recursos nativos del creador de etiquetas.

## 0.1.1 — 2026-12-04

- Prototipo funcional del editor visual.
