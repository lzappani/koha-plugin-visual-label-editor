#!/usr/bin/perl

# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

use Modern::Perl;
use utf8;

use CGI;
use C4::Context;
use C4::Creators qw(get_all_profiles get_all_templates get_batch_summary);
use C4::Labels;
use Encode qw(decode FB_CROAK);
use Mojo::JSON qw(encode_json);
use Test::More;

use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio;
use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer;
use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text qw(normalize_text);

my $plugin = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio->new(
    {
        cgi            => CGI->new,
        enable_plugins => 1,
    }
);
ok( $plugin, 'la identidad estable se instancia' );
is( $plugin->get_metadata->{version}, '0.5.0', 'la versión activa es 0.5.0' );
is(
    $plugin->_design_table,
    'koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs',
    'la identidad estable usa la tabla histórica'
);

my $dbh = C4::Context->dbh;
my ($design_count) = $dbh->selectrow_array(
    'SELECT COUNT(*) FROM koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs'
);
my $expected_minimum = $ENV{EXPECTED_MIN_DESIGNS} // 0;
cmp_ok( $design_count, '>=', $expected_minimum, 'los diseños históricos están disponibles' );

my $html = q{};
{
    local *STDOUT;
    open STDOUT, '>:raw', \$html or die "No se pudo preparar la captura HTML: $!";
    $plugin->_render_editor;
    close STDOUT or die "No se pudo cerrar la captura HTML: $!";
}
if ( !utf8::is_utf8($html) ) {
    $html = decode( 'UTF-8', $html, FB_CROAK );
}

like( $html, qr/id="vle-bootstrap"/, 'la respuesta contiene los datos de inicialización' );
like( $html, qr/Koha::Plugin::Ar::Bibliotech::VisualLabelStudio/, 'la respuesta usa la clase nueva' );
like( $html, qr/\.vle-/, 'el CSS se entrega dentro de la respuesta autenticada' );
like( $html, qr/const bootstrapNode/, 'el JavaScript se entrega dentro de la respuesta autenticada' );
unlike( $html, qr{src="/plugin/}, 'la respuesta no depende del alias HTTP de plugins' );
unlike( $html, qr/[ÃÂ][^\s<]/, 'la respuesta no contiene mojibake en los datos editables' );

my $templates = get_all_templates(
    {
        filters => { creator => 'Labels' },
        orderby => 'template_code, template_id',
    }
);
my $profiles = get_all_profiles(
    {
        filters => { creator => 'Labels' },
        orderby => 'printer_name, profile_id',
    }
);
my $batches = get_batch_summary( { filters => { creator => 'Labels' } } );

ok( ref $templates eq 'ARRAY' && @$templates, 'Koha devuelve plantillas de etiquetas' );
ok( ref $profiles eq 'ARRAY', 'Koha devuelve la lista de perfiles' );
ok( ref $batches eq 'ARRAY' && @$batches, 'Koha devuelve lotes de etiquetas' );

my $template_id = $templates->[0]{template_id};
my $profile_id  = $profiles->[0]{profile_id};
my $batch_id    = $batches->[0]{batch_id};
my $batch       = C4::Labels::Batch->retrieve( batch_id => $batch_id );
my $items       = $batch->get_attr('items');
ok( ref $items eq 'ARRAY' && @$items, 'el lote de prueba contiene ejemplares' );

my $renderer = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
my $sample   = $renderer->item_data( $items->[0]{item_number} );
ok( $sample->{itemnumber} && exists $sample->{title}, 'el renderer lee los datos de un ejemplar' );

my $config = {
    version     => 2,
    print_mode  => 'paired',
    show_guides => 0,
    blocks      => [
        {
            id            => 'titulo-prueba',
            type          => 'text',
            x             => 5,
            y             => 5,
            width         => 90,
            height        => 35,
            source        => '{{title}}',
            font          => 'H',
            font_size     => 8,
            min_font_size => 5,
            align         => 'left',
            overflow      => 'shrink',
            max_lines     => 2,
            show_value    => 0,
        },
    ],
    alternate_blocks => [
        {
            id            => 'alternativa-prueba',
            type          => 'text',
            x             => 5,
            y             => 5,
            width         => 90,
            height        => 35,
            source        => 'Etiqueta secundaria: áéíóú ñ',
            font          => 'H',
            font_size     => 8,
            min_font_size => 5,
            align         => 'left',
            overflow      => 'shrink',
            max_lines     => 2,
            show_value    => 0,
        },
    ],
};

my $save_cgi = CGI->new;
$save_cgi->param( 'template_id',  $template_id );
$save_cgi->param( 'profile_id',   $profile_id );
$save_cgi->param( 'design_name',  'Diseño transaccional áéíóú' );
$save_cgi->param( 'barcode_type', 'CODE39' );
$save_cgi->param( 'config_json',  encode_json($config) );
$plugin->{cgi} = $save_cgi;

my ( $transaction_ok, $temporary_design_id );
$dbh->begin_work;
eval {
    $temporary_design_id = $plugin->_save_design;
    my ($stored_name) = $dbh->selectrow_array(
        'SELECT name FROM koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs WHERE design_id = ?',
        undef,
        $temporary_design_id,
    );
    $transaction_ok = normalize_text($stored_name) eq 'Diseño transaccional áéíóú';
    1;
} or do {
    diag( $@ || 'Error desconocido al guardar el diseño transaccional' );
};
$dbh->rollback;
ok( $transaction_ok, 'el guardado funciona y la prueba se revierte sin dejar datos' );

my $pdf = q{};
{
    local *STDOUT;
    open STDOUT, '>:raw', \$pdf or die "No se pudo preparar la captura PDF: $!";
    $renderer->render_pdf(
        cgi          => CGI->new,
        template_id  => $template_id,
        profile_id   => $profile_id,
        barcode_type => 'CODE39',
        batch_id     => $batch_id,
        start_label  => 1,
        config       => $config,
    );
    close STDOUT or die "No se pudo cerrar la captura PDF: $!";
}
like( $pdf, qr/%PDF-/, 'el renderer genera un documento PDF real' );
cmp_ok( length($pdf), '>', 1000, 'el PDF generado contiene datos' );
like(
    $pdf,
    qr/etiquetas-visuales-lote-\d+-@{[ scalar(@$items) * 2 ]}-etiquetas\.pdf/,
    'la exportación genera exactamente dos etiquetas por ejemplar'
);

done_testing;
