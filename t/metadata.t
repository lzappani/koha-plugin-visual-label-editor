use strict;
use warnings;

use FindBin qw($Bin);
use Test::More;

my $root = "$Bin/..";
my $module = "$root/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio.pm";

open my $fh, '<:encoding(UTF-8)', $module
    or die "No se pudo abrir $module: $!";
my $source = do { local $/; <$fh> };
close $fh;

my ($version) = $source =~ /^our \$VERSION = '([^']+)';/m;
ok( $version, 'el módulo declara una versión' );
like( $version // '', qr/^\d+\.\d+\.\d+$/, 'la versión usa SemVer de tres componentes' );
like( $source, qr/version\s*=>\s*\$VERSION/, 'los metadatos reutilizan la versión del módulo' );
like( $source, qr/minimum_version\s*=>\s*'24\.11\.00\.000'/, 'la versión mínima de Koha está declarada' );
like( $source, qr/^package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio;/m, 'la clase estable de 0.4.0 se conserva' );
like( $source, qr/namespace\s*=>\s*'visual_label_studio'/, 'el espacio de nombres estable se conserva' );
like(
    $source,
    qr/return 'koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs'/,
    'la identidad estable conserva la tabla histórica de diseños'
);
unlike(
    $source,
    qr/class=Koha%3A%3APlugin%3A%3AAr%3A%3ABibliotech%3A%3AVisualLabelEditor&method=tool/,
    'los enlaces no vuelven a la clase anterior'
);
like(
    $source,
    qr/visual-label-editor-menu-link.*visual-label-editor-toolbar-link/s,
    'el hook nuevo retira accesos residuales de la identidad anterior'
);
like( $source, qr/Copyright \(C\) 2026 Leandro Zappani/, 'el titular de copyright está declarado' );
like( $source, qr/SPDX-License-Identifier: GPL-3\.0-only/, 'el identificador SPDX está declarado' );
like(
    $source,
    qr/templates\/editor-\$suffix\.tt/,
    'cada versión usa una plantilla con nombre propio para evitar caché obsoleta'
);

(my $suffix = $version) =~ tr/./-/;
my $template_file = "$root/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/templates/editor-$suffix.tt";
open my $template_fh, '<:encoding(UTF-8)', $template_file
    or die "No se pudo abrir $template_file: $!";
my $template_source = do { local $/; <$template_fh> };
close $template_fh;

unlike( $template_source, qr{PLUGIN_PATH.*static/}, 'la interfaz no depende del alias HTTP de plugins' );
like( $template_source, qr/editor_css\s*\|\s*\$raw/, 'el CSS se integra en la respuesta del plugin' );
like( $template_source, qr/editor_js\s*\|\s*\$raw/, 'el JavaScript se integra en la respuesta del plugin' );

like( $template_source, qr/data-editor-version="\Q$version\E"/, 'la plantilla corresponde al módulo' );
for my $id (qw(paired-mode variant-switch batch-output-summary save-design design-revision prop-callnumber-split callnumber-hint)) {
    like( $template_source, qr/id="\Q$id\E"/, "control requerido: $id" );
}
done_testing;
