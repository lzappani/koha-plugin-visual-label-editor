# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio;

use Modern::Perl;
use utf8;

use base qw(Koha::Plugins::Base);

use C4::Context;
use C4::Auth ();
use Digest::SHA qw(sha256_hex);
use Koha::Database;
use POSIX qw(isfinite);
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

our $VERSION = '0.5.2';
our $metadata = {
    name            => 'Editor visual de etiquetas',
    author          => 'Bibliotech',
    description     => 'Editor visual complementario que consulta lotes, plantillas y perfiles de Koha sin modificarlos.',
    date_authored   => '2026-12-04',
    date_updated    => '2026-12-10',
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

# Solo se exponen mensajes preparados por el complemento. Los errores de
# DBI, de las plantillas y de terceros quedan en el registro del servidor.
sub _reject {
    my ( $message, $status ) = @_;
    # En la intranet de Koha, Apache puede sustituir los errores 400 por HTML.
    # Devolver 422 permite que el editor muestre qué dato hay que corregir.
    die { message => $message, status => $status || '422 Unprocessable Entity' };
}

sub tool {
    my ($self) = @_;
    my $cgi = $self->{cgi};
    my $action = scalar $cgi->param('action') || 'editor';
    my $ok = eval {
        my $env = C4::Context->userenv;
        _reject( 'No tiene permisos para crear etiquetas en esta biblioteca.', '403 Forbidden' )
            unless $env && $env->{id} && length($env->{branch} // '')
            && C4::Auth::haspermission( $env->{id}, { plugins => 'tool', tools => 'label_creator' } );
        if ( $action eq 'sample' ) {
            $self->_sample_response;
        }
        elsif ( $action eq 'pdf' ) {
            $self->_pdf_response;
        }
        elsif ( $action eq 'save' ) {
            _reject( 'Vuelva a iniciar sesión antes de guardar.', '403 Forbidden' )
                unless $cgi->request_method eq 'POST' && $self->_csrf_is_valid;
            my $design = $self->_save_design;
            $self->output( encode_json( { design => $design } ), 'json' );
        }
        else {
            $self->_render_editor;
        }
        1;
    };
    return if $ok;
    my $error = $@;
    unless ( ref $error eq 'HASH' && $error->{message} && $error->{status} ) {
        warn "VisualLabelStudio: $error";
        $error = { message => 'No se pudo completar la operación. Consulte a TIC.', status => '500 Internal Server Error' };
    }
    return $self->output( encode_json( { error => $error->{message} } ), 'json', $error->{status} )
        if $action eq 'save' || $action eq 'sample';
    require HTML::Entities;
    my $message = HTML::Entities::encode_entities( $error->{message} );
    return $self->output_html( "<h1>Editor visual de etiquetas</h1><p>$message</p>", $error->{status} );
}

sub _render_editor {
    my ($self) = @_;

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
        { filters => { creator => 'Labels', branch_code => [ C4::Context->userenv->{branch}, 'NB' ] } }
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
        run_url            => '/cgi-bin/koha/plugins/run.pl',
        plugin_class       => __PACKAGE__,
    };

    my $session_id = scalar $self->{cgi}->cookie('CGISESSID');
    my $csrf_token = Koha::Token->new->generate_csrf( { session_id => $session_id } );
    my $template   = $self->get_template( { file => $self->_editor_template_file } );
    $template->param(
        bootstrap_json => _json_for_html($bootstrap),
        editor_css     => $self->_read_asset('static/editor.css'),
        editor_js      => $self->_read_asset('static/editor.js'),
        csrf_token     => $csrf_token,
    );
    return $self->output_html( $template->output );
}

sub _editor_template_file {
    my ($self) = @_;

    # Koha puede conservar las plantillas compiladas en template_cache_dir.
    # El KPZ incluye la versión en el nombre para que una
    # actualización nunca reutilice el .ttc generado por una versión anterior.
    ( my $suffix = $VERSION ) =~ tr/./-/;
    return "templates/editor-$suffix.tt";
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

# La firma incluye todo lo editable. No depende de la resolución del
# TIMESTAMP y permite detectar dos ediciones dentro del mismo segundo.
sub _design_row {
    my ($row) = @_;
    $row->{revision} = sha256_hex( encode_json( [ @{$row}{qw(name template_id profile_id barcode_type config_json)} ] ) );
    $row->{profile_id} ||= 0;
    my $raw = delete $row->{config_json};
    $row->{config} = eval { _sanitize_config($raw) };
    $row->{unreadable} = 1 unless $row->{config};
    $row->{name} = normalize_text( $row->{name} );
    return $row;
}

sub _load_designs {
    my ( $self, $id, $lock ) = @_;
    my $table = $self->_design_table;
    my $sql = qq{SELECT design_id, name, template_id, profile_id, barcode_type, config_json FROM `$table`};
    $sql .= defined $id ? ' WHERE design_id = ?' : ' ORDER BY name, design_id';
    $sql .= ' FOR UPDATE' if $lock;
    my $rows = C4::Context->dbh->selectall_arrayref(
        $sql, { Slice => {} }, defined $id ? ($id) : ()
    );
    return [ map { _design_row($_) } @$rows ];
}

sub _current_design {
    my ( $self, $id, $lock ) = @_;
    my $row = $self->_load_designs( $id, $lock )->[0];
    _reject('El diseño no existe o tiene una configuración ilegible.') unless $row && !$row->{unreadable};
    _reject( 'Otra sesión cambió el diseño. Abra la versión actual antes de continuar.', '409 Conflict' )
        unless ( scalar $self->{cgi}->param('revision') // '' ) eq $row->{revision};
    return $row;
}

sub _save_design {
    my ($self) = @_;
    my $cgi = $self->{cgi};
    my $design_id = _positive_integer( scalar $cgi->param('design_id'), 1 );
    my $template_id = _positive_integer( scalar $cgi->param('template_id'), 0 );
    my $profile_id = _positive_integer( scalar $cgi->param('profile_id'), 1 );
    my $config = _sanitize_config( scalar $cgi->param('config_json') );
    my $name = _trimmed( scalar $cgi->param('design_name'), 191 );
    _reject('Escriba el nombre del diseño.') unless length $name;
    my $barcode_type = _enum( scalar $cgi->param('barcode_type'),
        [qw(CODE39 CODE39MOD CODE39MOD10 COOP2OF5 EAN13 INDUSTRIAL2OF5)], '' );
    _reject('Tipo de código de barras inválido.') unless $barcode_type;
    my $dbh = C4::Context->dbh;
    _reject('La plantilla seleccionada ya no existe.') unless $dbh->selectrow_array(
        q{SELECT 1 FROM creator_templates WHERE template_id = ? AND creator = 'Labels'}, undef, $template_id );
    _reject('El perfil seleccionado ya no existe.') if $profile_id && !$dbh->selectrow_array(
        q{SELECT 1 FROM printers_profile WHERE profile_id = ? AND creator = 'Labels'}, undef, $profile_id );

    my $table = $self->_design_table;
    my $json = encode_json($config);
    utf8::decode($json); # DBI recibe caracteres, no octetos UTF-8.
    my @values = ( $name, $template_id, $profile_id || undef, $barcode_type, $json, C4::Context->userenv->{number} );
    my $guard = Koha::Database->new->schema->txn_scope_guard;
    if ($design_id) {
        $self->_current_design( $design_id, 1 );
        $dbh->do(
            qq{UPDATE `$table` SET name = ?, template_id = ?, profile_id = ?, barcode_type = ?,
                config_json = ?, updated_by = ? WHERE design_id = ?}, undef, @values, $design_id );
    }
    else {
        $dbh->do(
            qq{INSERT INTO `$table` (name, template_id, profile_id, barcode_type, config_json, updated_by)
               VALUES (?, ?, ?, ?, ?, ?)}, undef, @values );
        $design_id = $dbh->{mysql_insertid};
    }
    my $saved = $self->_load_designs($design_id)->[0];
    die 'Error al releer el diseño' unless $saved && !$saved->{unreadable};
    $guard->commit;
    return $saved;
}

# La API Batch->retrieve filtra solo por ID. Aplicar el alcance en la
# misma consulta que obtiene los ejemplares, también para enlaces directos.
sub _batch_items {
    my ($batch_id) = @_;
    my $items = C4::Context->dbh->selectall_arrayref(
        q{SELECT item_number FROM creator_batches WHERE batch_id = ? AND creator = 'Labels'
          AND branch_code IN (?, 'NB') ORDER BY label_id},
        { Slice => {} }, $batch_id, C4::Context->userenv->{branch} );
    _reject( 'El lote no está disponible en esta biblioteca.', '404 Not Found' ) unless @$items;
    return $items;
}

sub _sample_response {
    my ($self) = @_;
    my $items = _batch_items( _positive_integer( scalar $self->{cgi}->param('batch_id'), 0 ) );
    my $renderer = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
    my $data = $renderer->item_data( $items->[0]{item_number} );
    return $self->output( encode_json( normalize_structure($data) ), 'json' );
}

sub _pdf_response {
    my ($self) = @_;
    my $cgi = $self->{cgi};
    my $design_id = _positive_integer( scalar $cgi->param('design_id'), 0 );
    my $batch_id  = _positive_integer( scalar $cgi->param('batch_id'), 0 );
    my $start = _positive_integer( scalar $cgi->param('start_label') // 1, 0 );
    my $row = $self->_current_design($design_id);
    my $renderer = Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer->new;
    return $renderer->render_pdf(
        cgi          => $cgi,
        template_id  => $row->{template_id},
        profile_id   => $row->{profile_id},
        barcode_type => $row->{barcode_type},
        batch_id     => $batch_id,
        items        => _batch_items($batch_id),
        start_label  => $start,
        config       => $row->{config},
    );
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

    $dbh->do(qq{
        INSERT INTO `$target` (name, template_id, profile_id, barcode_type, config_json, updated_by, legacy_layout_id)
        SELECT COALESCE(NULLIF(l.layout_name, ''), CONCAT('Diseño visual importado ', d.layout_id)),
               d.template_id, d.profile_id, COALESCE(l.barcode_type, 'CODE39'), d.config_json, d.updated_by, d.layout_id
        FROM `$legacy` d LEFT JOIN creator_layouts l ON l.layout_id = d.layout_id AND l.creator = 'Labels'
        LEFT JOIN `$target` t ON t.legacy_layout_id = d.layout_id
        WHERE t.design_id IS NULL
        ON DUPLICATE KEY UPDATE legacy_layout_id = VALUES(legacy_layout_id)
    });
    return 1;
}

sub _sanitize_config {
    my ($raw) = @_;
    my $input;
    if (ref $raw) {
        $input = $raw;
    }
    else {
        my $json = $raw // '{}';
        utf8::encode($json) if utf8::is_utf8($json);
        $input = eval { decode_json($json) };
    }
    _reject('La configuración visual no es JSON válido.') unless ref $input eq 'HASH';

    my $blocks = $input->{blocks};
    _reject('Agregue al menos un elemento a la etiqueta.') unless ref $blocks eq 'ARRAY' && @$blocks;
    _reject('Configuración alternativa inválida.') if exists $input->{alternate_blocks} && ref $input->{alternate_blocks} ne 'ARRAY';
    _reject('Versión de diseño incompatible.') if exists $input->{version} && ($input->{version} // '') !~ /\A[12]\z/;
    _reject('Modo de impresión inválido.') if exists $input->{print_mode} && ($input->{print_mode} // '') !~ /\A(single|paired)\z/;
    my $alternate_blocks = ref $input->{alternate_blocks} eq 'ARRAY'
        ? $input->{alternate_blocks}
        : [];
    my $print_mode = _enum( $input->{print_mode}, [qw(single paired)], 'single' );

    my $clean_blocks     = _sanitize_blocks( $blocks,           'principal' );
    my $clean_alternate  = _sanitize_blocks( $alternate_blocks, 'alternativa' );
    if ( $print_mode eq 'paired' && !@$clean_alternate ) {
        _reject('Agregue al menos un elemento a la segunda etiqueta.');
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
    _reject("La etiqueta $label supera el máximo de 100 bloques.") if @$blocks > 100;

    my @clean_blocks;
    my %ids;
    my $position = 0;
    for my $block (@$blocks) {
        _reject('Elemento de etiqueta inválido.') unless ref $block eq 'HASH';
        _reject('Tipo de elemento inválido.') if exists $block->{type} && ($block->{type} // '') !~ /\A(text|barcode)\z/;
        _reject('Contenido de elemento inválido.') if ref $block->{source} || length($block->{source} // '') > 2000;
        $position++;
        _reject('Identificador de bloque inválido.') if ref $block->{id};
        my $id = _trimmed( $block->{id}, 80 ) || "bloque-$position";
        $id =~ s/[^A-Za-z0-9_-]/-/g;
        my $base = substr( $id, 0, 75 );
        my $counter = 1;
        $id = $base . '-' . ++$counter while $ids{$id};
        $ids{$id} = 1;
        my $type = _enum( $block->{type}, [qw(text barcode)], 'text' );
        my $x      = _bounded_number( $block->{x}, 0, 99, 5 );
        my $y      = _bounded_number( $block->{y}, 0, 99, 5 );
        my $width  = _bounded_number( $block->{width}, 1, 100 - $x, 90 );
        my $height = _bounded_number( $block->{height}, 1, 100 - $y, 20 );
        my $source = _trimmed( $block->{source}, 2000 );
        _reject('El contenido del elemento está vacío.') unless length $source;
        my $split = $block->{callnumber_split} // 'none';
        _reject('División de signatura inválida.')
            unless !ref($split) && $split =~ /\A(?:none|koha|spaces|first)\z/;
        $split = 'none' unless $type eq 'text' && index( $source, '{{itemcallnumber}}' ) >= 0;
        push @clean_blocks, {
            callnumber_split => $split,
            id            => $id,
            type          => $type,
            x             => $x,
            y             => $y,
            width         => $width,
            height        => $height,
            source        => $source,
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
    $value = $default unless defined $value;
    _reject('Valor numérico inválido.') unless !ref($value) && looks_like_number($value) && isfinite($value);
    $value = 0 + $value;
    return $min if $value < $min;
    return $max if $value > $max;
    return $value;
}

sub _positive_integer {
    my ( $value, $allow_zero ) = @_;
    _reject('Identificador o posición inválida.') unless defined $value && $value =~ /\A[0-9]{1,10}\z/
        && $value <= 2147483647 && ($allow_zero || $value > 0);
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
