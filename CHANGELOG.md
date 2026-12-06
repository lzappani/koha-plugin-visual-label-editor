# Historial de cambios

Este archivo registra los cambios visibles para quienes instalan o administran
el plugin.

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
