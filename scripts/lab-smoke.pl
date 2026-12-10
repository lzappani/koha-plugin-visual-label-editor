#!/usr/bin/perl

# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

use Modern::Perl;
use utf8;

use CGI;
use C4::Auth ();
use Koha::Database;
use Koha::ClassSplitRule;
use C4::Templates ();
use C4::Context;
use C4::Creators qw(get_all_profiles get_all_templates get_batch_summary);
use C4::Labels;
use Encode qw(decode FB_CROAK);
use Mojo::JSON qw(encode_json);
use Test::More;
binmode Test::More->builder->output, ':encoding(UTF-8)';
binmode Test::More->builder->failure_output, ':encoding(UTF-8)';

use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio;
use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer;

my $plugin = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio->new(
    {
        cgi            => CGI->new,
        enable_plugins => 1,
    }
);
ok( $plugin, 'la identidad estable se instancia' );
is( $plugin->get_metadata->{version}, '0.5.2', 'la versión activa es 0.5.2' );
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

my ($branch) = $dbh->selectrow_array(q{SELECT branch_code FROM creator_batches WHERE creator='Labels' ORDER BY batch_id LIMIT 1});
sub set_branch { C4::Context->set_userenv( undef, 'test', '', '', '', shift, 'Lab', 0 ) }
set_branch($branch);
my $path = $plugin->mbf_path($plugin->_editor_template_file);
ok( eval { C4::Templates::badtemplatecheck($path); 1 }, 'Koha acepta la plantilla instalada' );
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
like( $html, qr/Koha::Plugin::Ar::Bibliotech::VisualLabelStudio/, 'la respuesta usa la identidad estable' );
like( $html, qr/\.vle-/, 'el CSS se entrega dentro de la respuesta autenticada' );
like( $html, qr/const bootstrapNode/, 'el JavaScript se entrega dentro de la respuesta autenticada' );
unlike( $html, qr{src="/plugin/}, 'la respuesta no depende del alias HTTP de plugins' );
unlike( $html, qr/[ÃÂ][^\s<]/, 'la respuesta no contiene mojibake en los datos editables' );

for my $id (qw(paired-mode variant-switch batch-output-summary save-design prop-callnumber-split)) {
    ok( index( $html, qq{id="$id"} ) >= 0, "HTML actualizado: $id" );
}
set_branch($branch);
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
my $batches = get_batch_summary( { filters => { creator => 'Labels', branch_code => [$branch, 'NB'] } } );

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

# Probar distintos esquemas en memoria sin cambiar registros ni reglas de Koha.
my $splitter = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
for my $routine (qw(Generic Dewey LCC RegEx)) {
    my $rule = Koha::ClassSplitRule->new({ class_split_rule => 'prueba', split_routine => $routine });
    $rule->regexs([q{s/ +/\n/g}]) if $routine eq 'RegEx';
    $splitter->{rules}{$routine} = $rule;
}
my $forms = $splitter->_callnumber_forms('  821.134.2   BOR v.1  ', 'Generic', 1);
is( $forms->{koha}, "821.134.2\nBOR\nv.1", 'regla Generic activa para CDU' );
is( $forms->{first}, "821.134.2\nBOR v.1", 'solo primer espacio, con volumen' );
is( $forms->{spaces}, "821.134.2\nBOR\nv.1", 'grupos de espacios producen un único corte' );
is( $splitter->_callnumber_forms('82-3', 'Generic', 1)->{spaces}, '82-3', 'signatura sin espacios' );
is( $splitter->_callnumber_forms('0', 'Generic', 1)->{first}, '0', 'signatura cero' );
is( $splitter->_callnumber_forms('', 'Generic', 1)->{koha}, '', 'signatura vacía' );
is( $splitter->_callnumber_forms('821.1 ÑAN', 'RegEx', 1)->{koha}, "821.1\nÑAN", 'regla RegEx de Koha' );
is( $splitter->_callnumber_forms('531.1 MOD', 'Dewey', 1)->{koha}, "531.1\nMOD", 'regla Dewey' );
like( $splitter->_callnumber_forms('HE8700.7 .P6T44 1983', 'LCC', 1)->{koha}, qr/\n/, 'regla LCC' );
my $udc = $renderer->_split_rule('udc');
if ( $udc && $udc->split_routine eq 'Generic' ) {
    is( $renderer->_callnumber_forms('821.134.2 BOR', 'udc', 1)->{koha},
        "821.134.2\nBOR", 'CDU con la regla Generic de la base del laboratorio' );
}
my $default = C4::Context->preference('DefaultClassificationSource');
if ( $default && Koha::ClassSources->find($default) ) {
    like( $renderer->_callnumber_forms('531.1 MOD', '', 1)->{rule}, qr/^\Q$default\E \/ /,
        'consulta la fuente de clasificación predeterminada si falta la del ejemplar' );
}
my $unsplit = $renderer->item_data( $items->[0]{item_number}, 1, {} );
ok( !exists $unsplit->{callnumber_forms}, 'diseños anteriores no requieren consultas de clasificación' );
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
$save_cgi->param( 'design_id', 0 );
$save_cgi->param( 'template_id',  $template_id );
$save_cgi->param( 'profile_id',   $profile_id );
$save_cgi->param( 'design_name',  'Diseño transaccional áéíóú' );
$save_cgi->param( 'barcode_type', 'CODE39' );
$save_cgi->param( 'config_json',  encode_json($config) );
$plugin->{cgi} = $save_cgi;

my $schema = Koha::Database->new->schema;
my $guard = $schema->txn_scope_guard;
# Un diseño antiguo cuyo formato nativo fue borrado debe poder recuperarse.
# La transacción exterior revierte exclusivamente los datos de prueba.
my $legacy = $plugin->_legacy_design_table;
my $target = $plugin->_design_table;
if ( $dbh->selectrow_array(q{SELECT COUNT(*) FROM information_schema.tables
        WHERE table_schema = DATABASE() AND table_name = ?}, undef, $legacy) ) {
    my $missing = 2147483621;
    die 'El identificador de prueba ya está en uso' if $dbh->selectrow_array(
        q{SELECT 1 FROM creator_layouts WHERE layout_id = ?}, undef, $missing );
    $dbh->do(qq{INSERT INTO `$legacy` (layout_id, template_id, config_json) VALUES (?,?,?)},
        undef, $missing, $template_id, '{"blocks":[{"source":"0"}]}' );
    $plugin->_migrate_legacy_designs for 1..2;
    is( scalar $dbh->selectrow_array(qq{SELECT COUNT(*) FROM `$target` WHERE legacy_layout_id = ?},
        undef, $missing), 1, 'migración repetible de un diseño sin formato nativo' );
}
my $saved = $plugin->_save_design;
my $id = $saved->{design_id};
is( $saved->{name}, 'Diseño transaccional áéíóú', 'nombre guardado' );
is( $saved->{config}{alternate_blocks}[0]{source}, $config->{alternate_blocks}[0]{source}, 'JSON Unicode vuelve de DBI' );
$save_cgi->param( 'design_id', $id );
$save_cgi->param( 'revision', $saved->{revision} );
$save_cgi->param( 'batch_id', $batch_id );
$save_cgi->param( 'start_label', 1 );
$save_cgi->param( 'design_name', 'Segunda edición' );
my $updated = $plugin->_save_design;
isnt( $updated->{revision}, $saved->{revision}, 'cada cambio tiene una firma nueva' );
$save_cgi->param( 'revision', $updated->{revision} );
my $pdf = q{};
{
    local *STDOUT;
    open STDOUT, '>:raw', \$pdf or die "No se pudo preparar la captura PDF: $!";
    $plugin->_pdf_response;
    close STDOUT or die "No se pudo cerrar la captura PDF: $!";
}
like( $pdf, qr/%PDF-/, 'el renderer genera un documento PDF real' );
cmp_ok( length($pdf), '>', 1000, 'el PDF generado contiene datos' );
like(
    $pdf,
    qr/etiquetas-visuales-lote-\d+-@{[ scalar(@$items) * 2 ]}-etiquetas\.pdf/,
    'la exportación genera exactamente dos etiquetas por ejemplar'
);

# Probar las seis simbologías con el generador de barras instalado en Koha.
{
    package TestBars;
    sub Add { $_[0]{drawing} .= $_[1] }
}
my $bars = $renderer->can('_draw_barcode');
for my $type (qw(CODE39 CODE39MOD CODE39MOD10 COOP2OF5 INDUSTRIAL2OF5 EAN13)) {
    my $out = bless {}, 'TestBars';
    my $value = $type eq 'EAN13' ? '4006381333931' : '000012';
    $bars->(pdf => $out, type => $type, value => $value, width => 100, height => 15, x => 0, y => 0);
    like( $out->{drawing}, qr/re\nf\n$/, "barras para $type" );
}
for my $value ('', '4006381333930', '400638133393', '400638133393x') {
    ok( !eval { $bars->( type => 'EAN13', value => $value, item => 7 ); 1 }
        && ref($@) eq 'HASH' && $@->{message} =~ /Ejemplar 7/, "EAN-13 inválido [$value]" );
}
{
    # Simular una hoja de diez columnas sin modificar la plantilla nativa.
    no warnings qw(redefine once);
    my $sheet = C4::Labels::Template->retrieve( template_id => $template_id, convert => 1 );
    $sheet->set_attr( cols => 10, rows => 2, label_width => 50, label_height => 60 );
    local *C4::Labels::Template::retrieve = sub { return $sheet };
    my $position = $sheet->can('get_label_position');
    my @seen;
    local *C4::Labels::Template::get_label_position = sub {
        push @seen, $_[1];
        return $position->(@_);
    };
    my $content = '';
    {
        local *STDOUT;
        open STDOUT, '>:raw', \$content or die $!;
        $renderer->render_pdf( cgi => $save_cgi, template_id => $template_id, batch_id => $batch_id,
            items => [ ($items->[0]) x 7 ], config => $updated->{config}, start_label => 9 );
        close STDOUT;
    }
    is_deeply( \@seen, [ 9..20, 1, 2 ], 'salto después de la última etiqueta en una hoja de diez columnas' );
    is( scalar(() = $content =~ m{/Type\s*/Page\b}g), 2, 'dos páginas físicas' );
}
my $sanitize = $plugin->can('_sanitize_config');
my $call_block = { type => 'text', source => 'Ref. {{itemcallnumber}} (1)', callnumber_split => 'first',
    width => 95, height => 90, max_lines => 1, overflow => 'ellipsis' };
my $block = $sanitize->({ blocks => [$call_block] })->{blocks}[0];
is( $block->{callnumber_split}, 'first', 'se conserva la división de signatura' );
ok( !eval { $sanitize->({ blocks => [{ %$call_block, callnumber_split => 'bad' }] }); 1 },
    'rechaza un modo de división desconocido' );
is( $sanitize->({ blocks => [{ %$call_block, type => 'barcode' }] })->{blocks}[0]{callnumber_split},
    'none', 'el código de barras nunca recibe saltos de línea' );
is( $updated->{config}{blocks}[0]{callnumber_split}, 'none', 'los diseños anteriores mantienen la signatura original' );
{
    package TestLines;
    sub Add {}
    sub Font {}
    sub FontSize {}
    sub StrWidth { return length($_[1]) * $_[3] * 0.5 }
    sub Text { push @{ $_[0]{lines} }, $_[3] }
}
my $out = bless { lines => [] }, 'TestLines';
my $data = { itemnumber => 42, itemcallnumber => '821.134.2 BOR v.1', callnumber_forms => $forms };
my %draw = ( pdf => $out, data => $data, block => $block,
    label_llx => 0, label_lly => 0, label_width => 100, label_height => 50 );
$renderer->_draw_block(%draw);
is_deeply( $out->{lines}, [ 'Ref. 821.134.2', 'BOR v.1 (1)' ], 'respeta los dos renglones y los textos anterior y posterior' );
is( $data->{itemcallnumber}, '821.134.2 BOR v.1', 'la segunda etiqueta conserva la signatura original' );
ok( !eval { $renderer->_draw_block(%draw, label_height => 4); 1 }
    && ref($@) eq 'HASH' && $@->{message} =~ /Ejemplar 42/, 'evita imprimir signaturas incompletas' );
my $blocks = $sanitize->({ blocks => [ map { +{ id => $_, source => '0', x => 98, y => 95 } } qw(a a a-2) ] })->{blocks};
is( $blocks->[0]{source}, '0', 'conserva texto cero' );
is( $blocks->[0]{width}, 2, 'el ancho por defecto respeta el margen' );
is( $blocks->[0]{height}, 5, 'el alto por defecto respeta el margen' );
is( scalar keys %{ { map { $_->{id} => 1 } @$blocks } }, 3, 'IDs sin colisiones' );
for my $bad ('NaN', 'Inf', '-Inf') {
    ok( !eval { $sanitize->({blocks => [{source=>'0',x=>$bad}]}); 1 }, "rechaza $bad" );
}
my $invalid = $plugin->can('_design_row')->({ name => 'x', config_json => '{' });
ok( $invalid->{unreadable} && !$invalid->{config}, 'JSON roto queda protegido' );
set_branch('NO_BRANCH');
ok( !eval { $plugin->can('_batch_items')->($batch_id); 1 }, 'deniega lote ajeno' ) unless $branch eq 'NB';
set_branch($branch);
$save_cgi->param( 'revision', $saved->{revision} );
ok( !eval { $plugin->_current_design($id); 1 } && ref($@) eq 'HASH' && $@->{status} =~ /^409/, 'detecta revisión obsoleta' );
undef $guard;
is( scalar $dbh->selectrow_array('SELECT COUNT(*) FROM koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs'), $design_count, 'sin diseños residuales' );
done_testing;
