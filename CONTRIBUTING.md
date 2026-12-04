# Colaboración

El repositorio acepta informes de errores y propuestas acotadas. Antes de
trabajar en un cambio amplio, abra un Issue para acordar alcance y compatibilidad.

## Entorno de prueba

La rama principal se valida contra Koha 24.11.21. Un cambio debe indicar:

- versión exacta de Koha;
- navegador y sistema operativo, si afecta la interfaz;
- pasos para reproducir el comportamiento;
- efecto sobre los diseños propios del plugin y sobre los recursos nativos.

No incluya dumps, archivos `koha-conf.xml`, credenciales ni datos reales de
personas usuarias.

## Criterios para un cambio

- Los lotes, plantillas, perfiles y diseños nativos de Koha son de solo lectura
  para este plugin.
- Las escrituras deben limitarse a tablas calificadas mediante la API de
  plugins de Koha.
- Toda operación que cambie datos debe validar CSRF y entradas recibidas.
- La interfaz debe usar componentes y convenciones de la intranet de Koha.
- Los controles deben mostrar nombres comprensibles; la sintaxis interna de los
  marcadores no debe ser necesaria para usar el editor.
- Un cambio de esquema debe poder ejecutarse más de una vez sin dañar datos.

Ejecute antes de enviar un Pull Request:

```sh
./scripts/check.sh
```

Incluya en el Pull Request una descripción del cambio, la forma de probarlo y,
si corresponde, capturas de la interfaz y un PDF de prueba sin datos reales.

## Publicar una versión

1. Actualice `$VERSION`, `date_updated`, el README y este historial.
2. Confirme que el árbol de trabajo esté limpio.
3. Ejecute `./scripts/check.sh`.
4. Cree una etiqueta firmada o anotada `vX.Y.Z` sobre el commit validado.
5. Ejecute nuevamente `./scripts/build-kpz.sh` desde esa etiqueta.
6. Verifique que `BUILD-INFO` dentro del `.kpz` contenga el commit etiquetado y
   no incluya el sufijo `-dirty`.
7. Verifique que `LICENSE` y `COPYRIGHT` estén incluidos dentro del `.kpz`.
8. Publique el `.kpz` y su `.sha256` como archivos de la Release correspondiente.

No sustituya un paquete ya publicado. Si cambia el código o el contenido del
archivo, publique una versión nueva.
