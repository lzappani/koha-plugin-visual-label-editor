# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio;

use Modern::Perl;
use utf8;

use base qw(Koha::Plugins::Base);

use C4::Context;
use C4::Creators qw(
    get_all_profiles
    get_all_templates
    get_batch_summary
);
use C4::Labels;
use Koha::Token;
use Mojo::JSON qw(decode_json encode_json);
use Scalar::Util qw(looks_like_number);

use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer;
use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text qw(normalize_structure normalize_text);

our $VERSION = '0.5.0';
our $metadata = {
    name            => 'Editor visual de etiquetas',
    author          => 'Bibliotech',
    description     => 'Editor visual complementario que consulta lotes, plantillas y perfiles de Koha sin modificarlos.',
    date_authored   => '2026-12-04',
    date_updated    => '2026-12-05',
    minimum_version => '24.11.00.000',
    maximum_version => undef,
    version         => $VERSION,
    namespace       => 'visual_label_studio',
};

sub new {
    my ( $class, $args ) = @_;
    $args->{metadata} = $metadata;
    return $class->SUPER::new($args);
}

sub install {
    my ($self) = @_;
    my $table = $self->_design_table;
    C4::Context->dbh->do(qq{
        CREATE TABLE IF NOT EXISTS `$table` (
            `design_id` INT NOT NULL AUTO_INCREMENT,
            `name` VARCHAR(191) NOT NULL,
            `template_id` INT NOT NULL,
            `profile_id` INT NULL,
            `barcode_type` VARCHAR(32) NOT NULL DEFAULT 'CODE39',
            `config_json` LONGTEXT NOT NULL,
            `updated_by` INT NULL,
            `legacy_layout_id` INT NULL,
            `created_on` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            `updated_on` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`design_id`),
            UNIQUE KEY `legacy_layout_id` (`legacy_layout_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    });
    $self->_migrate_legacy_designs;
    return 1;
}

sub upgrade {
    my ($self) = @_;
    return $self->install;
}

sub uninstall {
    # Los diseños se conservan deliberadamente: desinstalar el complemento no
    # debe destruir trabajo de la biblioteca. Una reinstalación los recupera.
    return 1;
}

sub intranet_js {
    my ($self) = @_;
    return <<'JS';
<script>
(function () {
    "use strict";
    var editorUrl = "/cgi-bin/koha/plugins/run.pl?class=Koha%3A%3APlugin%3A%3AAr%3A%3ABibliotech%3A%3AVisualLabelStudio&method=tool";
    var labelHome = document.querySelector('#navmenulist a[href$="/cgi-bin/koha/labels/label-home.pl"]');

    if (labelHome && !document.getElementById("visual-label-studio-menu-link")) {
        var menuItem = document.createElement("li");
        var menuLink = document.createElement("a");
        menuLink.id = "visual-label-studio-menu-link";
        menuLink.href = editorUrl;
        menuLink.textContent = "Editor visual de etiquetas";
        if (window.location.pathname === "/cgi-bin/koha/plugins/run.pl" &&
            new URLSearchParams(window.location.search).get("class") === "Koha::Plugin::Ar::Bibliotech::VisualLabelStudio") {
            menuLink.classList.add("current");
        }
        menuItem.appendChild(menuLink);
        labelHome.closest("li").insertAdjacentElement("afterend", menuItem);
    }

    if (window.location.pathname.indexOf("/cgi-bin/koha/labels/") === 0 &&
        !document.getElementById("visual-label-studio-toolbar-link")) {
        var toolbar = document.getElementById("toolbar");
        if (toolbar) {
            var group = document.createElement("div");
            var button = document.createElement("a");
            group.className = "btn-group";
            button.id = "visual-label-studio-toolbar-link";
            button.className = "btn btn-default";
            button.href = editorUrl;
            button.innerHTML = '<i class="fa-solid fa-object-group" aria-hidden="true"></i> Editor visual';
            group.appendChild(button);
            toolbar.appendChild(group);
        }
    }

    // Un trabajador de Plack puede conservar temporalmente el hook de la
    // identidad anterior después de desinstalarla. Esperar al final del ciclo
    // permite retirar esos enlaces aunque el hook antiguo se ejecute después.
    window.setTimeout(function () {
        ["visual-label-editor-menu-link", "visual-label-editor-toolbar-link"].forEach(function (id) {
            var legacyLink = document.getElementById(id);
            if (!legacyLink) return;
            var wrapper = legacyLink.closest("li, .btn-group");
            (wrapper || legacyLink).remove();
        });
    }, 0);
}());
</script>
JS
}

sub tool {
    my ( $self, $args ) = @_;
    my $cgi    = $self->{cgi};
    my $action = scalar( $cgi->param('action') ) || 'editor';

    if ( $action eq 'sample' ) {
        return $self->_sample_response;
    }
    if ( $action eq 'pdf' ) {
        return $self->_pdf_response;
    }

    my ( $message, $error, $selected_design_id );
    if ( $cgi->request_method eq 'POST' && $action eq 'save' ) {
        if ( !$self->_csrf_is_valid ) {
            $error = 'La sesión venció o el token de seguridad no es válido. Recargue la página.';
        }
        else {
            eval {
                $selected_design_id = $self->_save_design;
                $message = 'El diseño visual fue guardado por el complemento.';
                1;
            } or do {
                my $exception = $@ || 'Error desconocido';
                $exception =~ s/\s+$//;
                $error = "No se pudo guardar: $exception";
            };
        }
    }

    return $self->_render_editor(
        message            => $message,
        error              => $error,
        selected_design_id => $selected_design_id,
    );
}

sub _render_editor {
    my ( $self, %args ) = @_;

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
    my $batches = get_batch_summary(
        {
            filters => { creator => 'Labels' },
        }
    );

    $templates = [] unless ref $templates eq 'ARRAY';
    $profiles  = [] unless ref $profiles  eq 'ARRAY';
    $batches   = [] unless ref $batches   eq 'ARRAY';
    $batches   = [ sort { $b->{batch_id} <=> $a->{batch_id} } @$batches ];

    my $designs = $self->_load_designs;
    my $bootstrap = {
        version            => $VERSION,
        templates          => $templates,
        profiles           => $profiles,
        batches            => $batches,
        designs            => $designs,
        selected_design_id => $args{selected_design_id},
        run_url            => '/cgi-bin/koha/plugins/run.pl',
        plugin_class       => __PACKAGE__,
    };

    my $session_id = scalar $self->{cgi}->cookie('CGISESSID');
    my $csrf_token = Koha::Token->new->generate_csrf( { session_id => $session_id } );
    my $template   = $self->get_template( { file => 'templates/editor.tt' } );
    $template->param(
        bootstrap_json => _json_for_html($bootstrap),
        editor_css     => $self->_read_asset('static/editor.css'),
        editor_js      => $self->_read_asset('static/editor.js'),
        csrf_token     => $csrf_token,
        message        => $args{message},
        error          => $args{error},
    );
    return $self->output_html( $template->output );
}

sub _read_asset {
    my ( $self, $relative_path ) = @_;
    my $path = $self->mbf_path($relative_path);

    open my $fh, '<:encoding(UTF-8)', $path
        or die "No se pudo leer el recurso del complemento '$relative_path': $!";
    my $content = do { local $/; <$fh> };
    close $fh
        or die "No se pudo cerrar el recurso del complemento '$relative_path': $!";

    return $content;
}

sub _save_design {
    my ($self) = @_;
    my $cgi = $self->{cgi};

    my $design_id   = _positive_integer( scalar $cgi->param('design_id'),   1 );
    my $template_id = _positive_integer( scalar $cgi->param('template_id'), 0 )
        or die 'Debe seleccionar una plantilla nativa.';
    my $profile_id = _positive_integer( scalar $cgi->param('profile_id'), 1 );
    my $config     = _sanitize_config( scalar $cgi->param('config_json') );
    my $name = _trimmed( scalar $cgi->param('design_name'), 191 ) || 'Diseño visual';
    my $barcode_type = _enum(
        scalar $cgi->param('barcode_type'),
        [qw(CODE39 CODE39MOD CODE39MOD10 COOP2OF5 EAN13 INDUSTRIAL2OF5)],
        'CODE39'
    );

    my $template = C4::Labels::Template->retrieve( template_id => $template_id );
    die 'La plantilla seleccionada ya no existe.' unless ref $template;
    if ($profile_id) {
        my $profile = C4::Labels::Profile->retrieve( profile_id => $profile_id );
        die 'El perfil seleccionado ya no existe.' unless ref $profile;
    }

    my $table = $self->_design_table;
    my $dbh   = C4::Context->dbh;
    my $user  = C4::Context->userenv ? C4::Context->userenv->{number} : undef;
    if ($design_id) {
        my ($exists) = $dbh->selectrow_array(
            qq{SELECT 1 FROM `$table` WHERE design_id = ?}, undef, $design_id
        );
        die 'El diseño visual seleccionado ya no existe.' unless $exists;
        $dbh->do(
            qq{UPDATE `$table`
               SET name = ?, template_id = ?, profile_id = ?, barcode_type = ?,
                   config_json = ?, updated_by = ?
               WHERE design_id = ?},
            undef,
            $name, $template_id, $profile_id || undef, $barcode_type,
            encode_json($config), $user, $design_id,
        );
    }
    else {
        $dbh->do(
            qq{INSERT INTO `$table`
               (name, template_id, profile_id, barcode_type, config_json, updated_by)
               VALUES (?, ?, ?, ?, ?, ?)},
            undef,
            $name, $template_id, $profile_id || undef, $barcode_type,
            encode_json($config), $user,
        );
        $design_id = $dbh->{mysql_insertid};
    }
    return $design_id;
}

sub _sample_response {
    my ($self) = @_;
    my $batch_id = _positive_integer( scalar $self->{cgi}->param('batch_id'), 0 );
    if ( !$batch_id ) {
        return $self->output( encode_json( { error => 'Lote inválido.' } ), 'json', '400 Bad Request' );
    }

    my $renderer = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
    my $data;
    eval {
        my $batch = C4::Labels::Batch->retrieve( batch_id => $batch_id );
        die 'El lote no existe.' unless ref $batch;
        my $items = $batch->get_attr('items');
        die 'El lote no contiene ejemplares.' unless ref $items eq 'ARRAY' && @$items;
        $data = $renderer->item_data( $items->[0]{item_number} );
        1;
    } or do {
        my $error = $@ || 'No se pudo obtener un ejemplar del lote.';
        $error =~ s/\s+$//;
        return $self->output( encode_json( { error => $error } ), 'json', '404 Not Found' );
    };
    return $self->output( encode_json( normalize_structure($data) ), 'json' );
}

sub _pdf_response {
    my ($self) = @_;
    my $cgi = $self->{cgi};
    my $design_id = _positive_integer( scalar $cgi->param('design_id'), 0 );
    my $batch_id  = _positive_integer( scalar $cgi->param('batch_id'),  0 );
    my $start     = _positive_integer( scalar $cgi->param('start_label'), 0 ) || 1;
    die 'Diseño o lote inválido.' unless $design_id && $batch_id;
    my $table = $self->_design_table;
    my $row = C4::Context->dbh->selectrow_hashref(
        qq{SELECT template_id, profile_id, barcode_type, config_json FROM `$table` WHERE design_id = ?},
        undef,
        $design_id,
    );
    die 'El diseño todavía no tiene una configuración visual guardada.' unless $row;

    my $config = _sanitize_config( $row->{config_json} );
    my $renderer = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
    return $renderer->render_pdf(
        cgi         => $cgi,
        template_id => $row->{template_id},
        profile_id  => $row->{profile_id},
        barcode_type => $row->{barcode_type},
        batch_id    => $batch_id,
        start_label => $start,
        config      => $config,
    );
}

sub _load_designs {
    my ($self) = @_;
    my $table = $self->_design_table;
    my $rows = C4::Context->dbh->selectall_arrayref(
        qq{SELECT design_id, name, template_id, profile_id, barcode_type, config_json, updated_on
           FROM `$table` ORDER BY name, design_id},
        { Slice => {} },
    );
    for my $row ( @{ $rows || [] } ) {
        $row->{design_id}   = 0 + $row->{design_id};
        $row->{template_id} = 0 + $row->{template_id};
        $row->{profile_id}  = $row->{profile_id} ? 0 + $row->{profile_id} : 0;
        $row->{config}      = eval { decode_json( delete $row->{config_json} ) } || {};
    }
    return $rows || [];
}

sub _csrf_is_valid {
    my ($self) = @_;
    return Koha::Token->new->check_csrf(
        {
            session_id => scalar $self->{cgi}->cookie('CGISESSID'),
            token      => scalar $self->{cgi}->param('csrf_token'),
        }
    );
}

sub _design_table {
    my ($self) = @_;
    # La identidad cambió en 0.4.0 para que Koha pueda cargar el complemento
    # como una clase nueva sin depender de un reinicio de Plack. Conservar el
    # nombre histórico permite reutilizar los diseños de VisualLabelEditor.
    return 'koha_plugin_ar_bibliotech_visuallabeleditor_visual_designs';
}

sub _legacy_design_table {
    my ($self) = @_;
    return 'koha_plugin_ar_bibliotech_visuallabeleditor_designs';
}

sub _migrate_legacy_designs {
    my ($self) = @_;
    my $dbh    = C4::Context->dbh;
    my $legacy = $self->_legacy_design_table;
    my $target = $self->_design_table;
    my ($exists) = $dbh->selectrow_array(
        q{SELECT COUNT(*) FROM information_schema.tables
          WHERE table_schema = DATABASE() AND table_name = ?},
        undef,
        $legacy,
    );
    return 1 unless $exists;

    my $rows = $dbh->selectall_arrayref(
        qq{SELECT layout_id, template_id, profile_id, config_json, updated_by
           FROM `$legacy`},
        { Slice => {} },
    );
    for my $row ( @{ $rows || [] } ) {
        my $layout = C4::Labels::Layout->retrieve( layout_id => $row->{layout_id} );
        my $name = ref $layout
            ? $layout->get_attr('layout_name')
            : "Diseño visual importado $row->{layout_id}";
        my $barcode_type = ref $layout
            ? $layout->get_attr('barcode_type')
            : 'CODE39';
        $dbh->do(
            qq{INSERT IGNORE INTO `$target`
               (name, template_id, profile_id, barcode_type, config_json,
                updated_by, legacy_layout_id)
               VALUES (?, ?, ?, ?, ?, ?, ?)},
            undef,
            $name || "Diseño visual importado $row->{layout_id}",
            $row->{template_id}, $row->{profile_id}, $barcode_type || 'CODE39',
            $row->{config_json}, $row->{updated_by}, $row->{layout_id},
        );
    }
    return 1;
}

sub _sanitize_config {
    my ($raw) = @_;
    my $input;
    if (ref $raw) {
        $input = $raw;
    }
    else {
        my $json = $raw || '{}';
        utf8::encode($json) if utf8::is_utf8($json);
        $input = eval { decode_json($json) };
    }
    die 'La configuración visual no es JSON válido.' unless ref $input eq 'HASH';

    my $blocks = $input->{blocks};
    die 'La configuración debe contener una lista de bloques.' unless ref $blocks eq 'ARRAY';
    my $alternate_blocks = ref $input->{alternate_blocks} eq 'ARRAY'
        ? $input->{alternate_blocks}
        : [];
    my $print_mode = _enum( $input->{print_mode}, [qw(single paired)], 'single' );

    my $clean_blocks     = _sanitize_blocks( $blocks,           'principal' );
    my $clean_alternate  = _sanitize_blocks( $alternate_blocks, 'alternativa' );
    if ( $print_mode eq 'paired' && !@$clean_alternate ) {
        $clean_alternate = [
            map {
                +{
                    %$_,
                    id => $_->{id} . '-alterno',
                }
            } @$clean_blocks
        ];
    }

    return {
        version          => 2,
        print_mode       => $print_mode,
        show_guides      => $input->{show_guides} ? 1 : 0,
        blocks           => $clean_blocks,
        alternate_blocks => $clean_alternate,
    };
}

sub _sanitize_blocks {
    my ( $blocks, $label ) = @_;
    die "La etiqueta $label supera el máximo de 100 bloques." if @$blocks > 100;

    my @clean_blocks;
    my %ids;
    my $position = 0;
    for my $block (@$blocks) {
        next unless ref $block eq 'HASH';
        $position++;
        my $id = _trimmed( $block->{id}, 80 ) || "bloque-$position";
        $id =~ s/[^A-Za-z0-9_-]/-/g;
        $id .= "-$position" if $ids{$id}++;
        my $type = _enum( $block->{type}, [qw(text barcode)], 'text' );
        my $x      = _bounded_number( $block->{x}, 0, 99, 5 );
        my $y      = _bounded_number( $block->{y}, 0, 99, 5 );
        my $width  = _bounded_number( $block->{width}, 1, 100 - $x, 90 );
        my $height = _bounded_number( $block->{height}, 1, 100 - $y, 20 );
        push @clean_blocks, {
            id            => $id,
            type          => $type,
            x             => $x,
            y             => $y,
            width         => $width,
            height        => $height,
            source        => _trimmed( $block->{source}, 2000 ) || ( $type eq 'barcode' ? '{{barcode}}' : '{{title}}' ),
            font          => _enum( $block->{font}, [qw(TR TB TI TBI C CB CO CBO H HO HB HBO)], 'H' ),
            font_size     => _bounded_number( $block->{font_size}, 3, 72, 8 ),
            min_font_size => _bounded_number( $block->{min_font_size}, 2, 72, 5 ),
            align         => _enum( $block->{align}, [qw(left center right)], 'left' ),
            overflow      => _enum( $block->{overflow}, [qw(shrink wrap clip ellipsis)], 'shrink' ),
            max_lines     => int( _bounded_number( $block->{max_lines}, 0, 50, 0 ) ),
            show_value    => $block->{show_value} ? 1 : 0,
        };
    }
    return \@clean_blocks;
}

sub _enum {
    my ( $value, $allowed, $default ) = @_;
    return $default unless defined $value;
    return $value if grep { $_ eq $value } @$allowed;
    return $default;
}

sub _bounded_number {
    my ( $value, $min, $max, $default ) = @_;
    return $default unless defined $value && looks_like_number($value);
    $value = 0 + $value;
    return $min if $value < $min;
    return $max if $value > $max;
    return $value;
}

sub _positive_integer {
    my ( $value, $allow_zero ) = @_;
    return 0 unless defined $value && $value =~ /^\d+$/;
    return 0 if !$allow_zero && $value == 0;
    return int($value);
}

sub _trimmed {
    my ( $value, $max ) = @_;
    return '' unless defined $value;
    $value = normalize_text($value);
    $value =~ s/^\s+|\s+$//g;
    return substr( $value, 0, $max );
}

sub _json_for_html {
    my ($value) = @_;
    my $json = encode_json( normalize_structure($value) );
    # Mojo::JSON devuelve octetos UTF-8. Template Toolkit y output_html
    # trabajan con caracteres y codifican la respuesta al enviarla; convertir
    # aquí evita que los octetos se vuelvan a codificar como "diseÃ±o".
    utf8::decode($json) unless utf8::is_utf8($json);
    $json =~ s/&/\\u0026/g;
    $json =~ s/</\\u003c/g;
    $json =~ s/>/\\u003e/g;
    $json =~ s/\x{2028}/\\u2028/g;
    $json =~ s/\x{2029}/\\u2029/g;
    return $json;
}

1;
