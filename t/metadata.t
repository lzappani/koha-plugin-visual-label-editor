use strict;
use warnings;

use FindBin qw($Bin);
use Test::More;

my $root = "$Bin/..";
my $module = "$root/Koha/Plugin/Ar/Bibliotech/VisualLabelEditor.pm";

open my $fh, '<:encoding(UTF-8)', $module
    or die "No se pudo abrir $module: $!";
my $source = do { local $/; <$fh> };
close $fh;

my ($version) = $source =~ /^our \$VERSION = '([^']+)';/m;
ok( $version, 'el módulo declara una versión' );
like( $version // '', qr/^\d+\.\d+\.\d+$/, 'la versión usa SemVer de tres componentes' );
like( $source, qr/version\s*=>\s*\$VERSION/, 'los metadatos reutilizan la versión del módulo' );
like( $source, qr/minimum_version\s*=>\s*'24\.11\.00\.000'/, 'la versión mínima de Koha está declarada' );
like( $source, qr/namespace\s*=>\s*'visual_label_editor'/, 'el espacio de nombres es estable' );
like( $source, qr/Copyright \(C\) 2026 Leandro Zappani/, 'el titular de copyright está declarado' );
like( $source, qr/SPDX-License-Identifier: GPL-3\.0-only/, 'el identificador SPDX está declarado' );

my $template_file = "$root/Koha/Plugin/Ar/Bibliotech/VisualLabelEditor/templates/editor.tt";
open my $template_fh, '<:encoding(UTF-8)', $template_file
    or die "No se pudo abrir $template_file: $!";
my $template_source = do { local $/; <$template_fh> };
close $template_fh;

unlike( $template_source, qr{PLUGIN_PATH.*static/}, 'la interfaz no depende del alias HTTP de plugins' );
like( $template_source, qr/editor_css\s*\|\s*\$raw/, 'el CSS se integra en la respuesta del plugin' );
like( $template_source, qr/editor_js\s*\|\s*\$raw/, 'el JavaScript se integra en la respuesta del plugin' );

done_testing;
