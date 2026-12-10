# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer;

use Modern::Perl;
use utf8;

use Algorithm::CheckDigits qw(CheckDigits);
use C4::Context;
use C4::Creators::PDF;
use C4::Labels;
use C4::ClassSplitRoutine::Generic ();
use C4::ClassSplitRoutine::Dewey ();
use C4::ClassSplitRoutine::LCC ();
use C4::ClassSplitRoutine::RegEx ();
use Koha::ClassSources;
use Koha::ClassSplitRules;
use GD::Barcode::Code39;
use Koha::Biblios;
use List::Util qw(max min);
use GD::Barcode::EAN13;
use GD::Barcode::COOP2of5;
use GD::Barcode::Industrial2of5;
use PDF::Reuse ();

use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text qw(normalize_text);

sub new {
    my ($class) = @_;
    return bless {}, $class;
}

sub item_data {
    my ( $self, $item_number, $skip_marc, $split_modes ) = @_;
    my $row = C4::Context->dbh->selectrow_hashref(
        q{
            SELECT
                i.itemnumber, i.barcode, i.itemcallnumber, i.cn_source, i.homebranch,
                i.holdingbranch, i.itype, i.location, i.ccode,
                b.biblionumber, b.title, b.author,
                bi.isbn, bi.issn, bi.publishercode, bi.publicationyear,
                COALESCE(item_type.description, biblio_type.description, i.itype, bi.itemtype) AS itemtype
            FROM items i
            JOIN biblioitems bi ON bi.biblioitemnumber = i.biblioitemnumber
            JOIN biblio b ON b.biblionumber = i.biblionumber
            LEFT JOIN itemtypes item_type ON item_type.itemtype = i.itype
            LEFT JOIN itemtypes biblio_type ON biblio_type.itemtype = bi.itemtype
            WHERE i.itemnumber = ?
        },
        undef,
        $item_number,
    );
    die "No existe el ejemplar $item_number." unless $row;

    my $key = $row->{biblionumber};
    unless ($skip_marc) {
        $row->{marc} = $self->_marc_fields($key);
    }
    for my $field ( keys %$row ) {
        $row->{$field} = defined $row->{$field} ? normalize_text( $row->{$field} ) : '';
    }
    my $source = delete $row->{cn_source};
    # Sin filtro de modos se preparan todas las opciones de la vista previa.
    if ( !$split_modes || keys %$split_modes ) {
        $row->{callnumber_forms} = $self->_callnumber_forms(
            $row->{itemcallnumber}, $source, !$split_modes || $split_modes->{koha}
        );
    }
    return $row;
}

# La caché pertenece al renderer de esta petición. Cada fuente se consulta
# una vez por lote, sin conservar reglas antiguas entre procesos de impresión.
sub _split_rule {
    my ( $self, $code ) = @_;
    return unless length $code;
    return $self->{rules}{$code} if exists $self->{rules}{$code};
    my $source = Koha::ClassSources->find($code);
    return $self->{rules}{$code} = $source && $source->class_split_rule
        ? Koha::ClassSplitRules->find( $source->class_split_rule ) : undef;
}

sub _koha_lines {
    my ( $value, $rule ) = @_;
    my $routine = $rule->split_routine;
    # Invocar Generic de forma explícita. El creador nativo de 24.11.21
    # solo la invoca como alternativa cuando otra rutina no devuelve líneas.
    return C4::ClassSplitRoutine::Generic::split_callnumber($value) if $routine eq 'Generic';
    return C4::ClassSplitRoutine::Dewey::split_callnumber($value) if $routine eq 'Dewey';
    return C4::ClassSplitRoutine::LCC::split_callnumber($value) if $routine eq 'LCC' || $routine eq 'nlm';
    if ( $routine eq 'RegEx' ) {
        # Versiones antiguas de Koha evaluaban sustituciones como código.
        # Solo admitir el intérprete seguro y las reglas del administrador.
        die 'Rutina RegEx sin soporte seguro' unless C4::ClassSplitRoutine::RegEx->can('_apply_substitution');
        return C4::ClassSplitRoutine::RegEx::split_callnumber( $value, $rule->regexs );
    }
    die 'Rutina de división desconocida';
}

# La muestra y el lote se preparan aquí, con la misma interpretación de
# espacios y de las reglas de Koha. La signatura catalogada queda intacta.
sub _callnumber_forms {
    my ( $self, $number, $source, $use_koha ) = @_;
    my $value = $number // '';
    $value =~ s/^\s+|\s+$//g;
    my $forms = {
        spaces => join( "\n", split /\s+/, $value ),
        first  => join( "\n", split /\s+/, $value, 2 ),
    };
    return $forms unless $use_koha;
    $source ||= C4::Context->preference('DefaultClassificationSource') // '';
    my $ok = eval {
        my $rule = $self->_split_rule($source) or die 'Fuente o regla ausente';
        my @lines = length($value) ? _koha_lines( $value, $rule ) : ();
        @lines = grep { defined && /\S/ } @lines;
        $forms->{koha} = @lines ? join( "\n", @lines ) : $value;
        $forms->{rule} = $source . ' / ' . $rule->class_split_rule;
        1;
    };
    unless ($ok) {
        warn "VisualLabelStudio: no se pudo aplicar la regla de clasificación: $@";
        $forms->{error} = 'Regla de Koha no disponible. Revise la fuente o elija dividir por espacios.';
    }
    return $forms;
}

sub _marc_fields {
    my ( $self, $key ) = @_;
    return $self->{marc}{$key} if $self->{marc}{$key};
    $self->{marc} = {} if keys %{ $self->{marc} } >= 64;
    my %marc;
    my $biblio = Koha::Biblios->find($key);
    if ($biblio) {
        my $record = $biblio->metadata->record;
        for my $field ( $record->fields ) {
            next if $field->is_control_field;
            for my $subfield ( $field->subfields ) {
                my ( $code, $value ) = @$subfield;
                push @{ $marc{ $field->tag . $code } }, normalize_text($value)
                    if defined $value && length $value;
            }
        }
    }
    return $self->{marc}{$key} = { map { $_ => join( ' ', @{ $marc{$_} } ) } keys %marc };
}

sub render_pdf {
    my ( $self, %args ) = @_;
    my $cgi = $args{cgi};

    my $template = eval { C4::Labels::Template->retrieve(
        template_id => $args{template_id},
        convert     => 1,
    ) };
    _fail('La plantilla nativa seleccionada no existe.')
        unless ref $template && $template->get_attr('template_id') == $args{template_id};

    if ( $args{profile_id} ) {
        my $profile = eval { C4::Labels::Profile->retrieve(
            profile_id => $args{profile_id},
            convert    => 1,
        ) };
        _fail('El perfil seleccionado no existe.') unless ref $profile && $profile->get_attr('profile_id') == $args{profile_id};
        $template->set_attr(
            top_margin  => $template->get_attr('top_margin') + $profile->get_attr('offset_vert'),
            left_margin => $template->get_attr('left_margin') + $profile->get_attr('offset_horz'),
            label_height => $template->get_attr('label_height') + $profile->get_attr('creep_vert'),
            label_width  => $template->get_attr('label_width') + $profile->get_attr('creep_horz'),
        );
    }

    my $items = $args{items};
    _fail('El lote no contiene ejemplares.') unless ref $items eq 'ARRAY' && @$items;
    for my $attr (qw(cols rows label_width label_height page_width page_height)) {
        _fail('Revise las dimensiones y la grilla de la plantilla.') unless $template->get_attr($attr) > 0;
    }
    my $capacity = $template->get_attr('cols') * $template->get_attr('rows');
    _fail('La posición inicial no pertenece a la hoja.')
        unless $args{start_label} >= 1 && $args{start_label} <= $capacity;

    my @variants = ( $args{config}{blocks} );
    push @variants, $args{config}{alternate_blocks} if ($args{config}{print_mode} // '') eq 'paired';
    my $needs_marc = grep { $_->{source} =~ /\{\{marc:/ } map { @$_ } @variants;
    my %split_modes = map { $_->{callnumber_split} => 1 }
        grep { ( $_->{callnumber_split} // 'none' ) ne 'none' } map { @$_ } @variants;
    my $filename = sprintf 'etiquetas-visuales-lote-%d-%d-etiquetas.pdf',
        $args{batch_id}, scalar(@$items) * scalar(@variants);

    # Koha deja el archivo temporal al abortar antes de End. Cerrar el
    # documento y liberar ese archivo también en el camino de error.
    my $pdf = C4::Creators::PDF->new( InitVars => 0 );
    my $index = 0;
    my $ok = eval {
        $pdf->Compress(1);
        for my $item (@$items) {
            my $id = $item->{item_number};
            my $data = eval { $self->item_data( $id, !$needs_marc, \%split_modes ) };
            if (!$data) {
                warn "VisualLabelStudio: $@" if $@;
                _fail("No se pudo leer el ejemplar $id.");
            }
            for my $blocks (@variants) {
                # Posición física, incluso con diez columnas o una hoja empezada.
                my $position = ( $args{start_label} - 1 + $index ) % $capacity + 1;
                if ( !$index || $position == 1 ) {
                    $pdf->Page if $index;
                    $pdf->Mbox( 0, 0, $template->get_attr('page_width'), $template->get_attr('page_height') );
                }
                my ( undef, undef, $x, $y ) = $template->get_label_position($position);
                my ( $w, $h ) = map { $template->get_attr($_) } qw(label_width label_height);
                $pdf->Add( _guide_box( $x, $y, $w, $h ) ) if $args{config}{show_guides};
                for my $block (@$blocks) {
                    $self->_draw_block(
                        pdf => $pdf, block => $block, data => $data,
                        label_llx => $x, label_lly => $y, label_width => $w, label_height => $h,
                        barcode_type => $args{barcode_type} || 'CODE39',
                    );
                }
                $index++;
            }
        }
        PDF::Reuse::prEnd();
        1;
    };
    my $error = $@;
    eval { PDF::Reuse::prEnd() } unless $ok;
    my $path = $pdf->{filename};
    my $fh;
    my $ready = $ok && -s $path && open( $fh, '<:raw', $path );
    unlink $path or warn "VisualLabelStudio: no se pudo liberar el PDF temporal: $!" if -e $path;
    die $error unless $ok;
    _fail('No se pudo abrir el PDF generado.') unless $ready;

    # Debian mantiene abierto el descriptor después de unlink. Entregar
    # por partes solo cuando se haya terminado de generar el lote completo.
    print $cgi->header( -type => 'application/pdf', -attachment => $filename, -cache_control => 'no-store' );
    while ( read( $fh, my $chunk, 65536 ) ) {
        print $chunk;
    }
    close $fh;
    return;
}

sub _fail {
    die { message => $_[0], status => '422 Unprocessable Entity' };
}

sub _draw_block {
    my ( $self, %args ) = @_;
    my $block = $args{block};
    my $data = $args{data};
    my $mode = $block->{callnumber_split} // 'none';
    my $divided = $mode ne 'none' && $block->{type} eq 'text';
    if ($divided) {
        my $forms = $data->{callnumber_forms};
        _fail("Ejemplar $data->{itemnumber}: no se pudo dividir la signatura. Revise la regla o elija dividir por espacios.")
            unless defined $forms->{$mode};
        # No alterar la otra etiqueta ni los códigos de barras del mismo ejemplar.
        $data = { %$data, itemcallnumber => $forms->{$mode} };
    }
    my $value = _resolve_source( $block->{source}, $data );
    return unless length($value) || $block->{type} eq 'barcode';

    my $x = $args{label_llx} + ( $block->{x} / 100 * $args{label_width} );
    my $w = $block->{width} / 100 * $args{label_width};
    my $h = $block->{height} / 100 * $args{label_height};
    my $top = $args{label_lly} + $args{label_height} - ( $block->{y} / 100 * $args{label_height} );
    my $bottom = $top - $h;

    $args{pdf}->Add( sprintf "q\n%.5f %.5f %.5f %.5f re W n\n", $x, $bottom, $w, $h );
    if ( $block->{type} eq 'barcode' ) {
        my $text_space = $block->{show_value} ? min( 10, $h * 0.25 ) : 0;
        _draw_barcode(
            pdf => $args{pdf}, item => $args{data}{itemnumber},
            value   => $value,
            type    => $args{barcode_type},
            x       => $x,
            y       => $bottom + $text_space,
            width   => $w,
            height  => $h - $text_space,
        );
        if ( $block->{show_value} ) {
            my $size = min( $block->{font_size}, $text_space / 1.25 );
            my $width = _text_width( $args{pdf}, $value, $block->{font}, $size );
            $size *= $w / $width if $width > $w;
            _draw_single_line(
                pdf   => $args{pdf},
                text  => $value,
                x     => $x,
                y     => $bottom + $size * 0.2,
                width => $w,
                font  => $block->{font},
                size  => $size,
                align => $block->{align},
            );
        }
        $args{pdf}->Add("Q\n");
        return;
    }

    _draw_text_box(
        pdf      => $args{pdf},
        text     => $value,
        x        => $x,
        top      => $top,
        width    => $w,
        height   => $h,
        font     => $block->{font},
        size     => $block->{font_size},
        min_size => $block->{min_font_size},
        align    => $block->{align},
        overflow => $divided ? 'shrink' : $block->{overflow},
        max_lines => $divided ? 0 : $block->{max_lines},
        split_item => $divided ? $data->{itemnumber} : undef,
    );
    $args{pdf}->Add("Q\n");
}

sub _draw_barcode {
    my (%args) = @_;
    my ( $value, $type ) = @args{qw(value type)};
    my $pattern = eval {
        die 'vacío' unless length $value;
        my $barcode;
        if ( $type eq 'EAN13' ) {
            die 'EAN-13' unless $value =~ /\A[0-9]{13}\z/
                && substr( $value, 12 ) eq GD::Barcode::EAN13::calcEAN13CD( substr( $value, 0, 12 ) );
            $barcode = GD::Barcode::EAN13->new($value);
        }
        elsif ( $type =~ /\ACODE39(?:MOD|MOD10)?\z/ ) {
            die 'Code 39' unless $value =~ m{\A[0-9A-Z .\-\$/+%]+\z};
            if ($type eq 'CODE39MOD10') {
                die 'módulo 10' unless $value =~ /\A[0-9]+\z/;
                $value = CheckDigits('siret')->complete($value);
            }
            $value = CheckDigits('code_39')->complete($value) if $type eq 'CODE39MOD';
            die 'dígito de control' unless defined $value && length $value;
            $barcode = GD::Barcode::Code39->new("*$value*");
        }
        elsif ( $type eq 'COOP2OF5' || $type eq 'INDUSTRIAL2OF5' ) {
            die '2 de 5' unless $value =~ /\A[0-9]+\z/;
            $barcode = $type eq 'COOP2OF5' ? GD::Barcode::COOP2of5->new($value)
                : GD::Barcode::Industrial2of5->new($value);
        }
        $barcode->barcode;
    };
    _fail("Ejemplar $args{item}: código $type vacío o inválido.")
        unless defined $pattern && $pattern =~ /\A[01G]+\z/;

    # GD expresa las barras de guarda con G. Escalar el patrón completo
    # con zonas libres a ambos lados, sin recortar la última barra.
    my $module = $args{width} / ( length($pattern) + 24 );
    my $ops = "0 g\n";
    while ( $pattern =~ /[1G]+/g ) {
        $ops .= sprintf "%.5f %.5f %.5f %.5f re\n",
            $args{x} + ( 12 + $-[0] ) * $module, $args{y}, ($+[0] - $-[0]) * $module, $args{height};
    }
    $args{pdf}->Add( $ops . "f\n" );
}

sub _draw_text_box {
    my (%args) = @_;
    my $size = $args{size};
    my ( $lines, $capacity, $overflow );
    my $fixed = defined $args{split_item};
    # El corte elegido es significativo. Reducir la fuente sin volver a
    # separar el segundo renglón ni imprimir una signatura truncada.
    $lines = [ split /\n/, $args{text} ] if $fixed;

    while (1) {
        $capacity = int( $args{height} / ( $size * 1.2 ) );
        if ( !$capacity && !$fixed ) {
            _fail('El bloque es demasiado bajo para el texto. Aumente su altura o reduzca el tamaño de letra.')
                if $args{overflow} ne 'shrink' || $size <= $args{min_size};
            $size = max( $args{min_size}, min( $args{height} / 1.2, $size - 0.5 ) );
            next;
        }
        $capacity = min( $capacity, $args{max_lines} ) if $args{max_lines};
        $lines = _wrap_text( $args{text}, $args{pdf}, $args{font}, $size, $args{width} ) unless $fixed;
        $overflow = @$lines > $capacity
            || grep { _text_width( $args{pdf}, $_, $args{font}, $size ) > $args{width} } @$lines;
        last if !$overflow || $args{overflow} ne 'shrink' || $size <= $args{min_size};
        $size = max( $args{min_size}, $size - 0.5 );
    }

    _fail("Ejemplar $args{split_item}: la signatura dividida no cabe. Amplíe el bloque o reduzca el tamaño mínimo.")
        if $fixed && $overflow;

    if ( $args{overflow} eq 'clip' || $args{overflow} eq 'ellipsis' ) {
        $lines = [ join( ' ', split /\s+/, $args{text} ) ];
        $capacity = 1;
    }
    return unless @$lines;
    my @visible = @$lines[ 0 .. min( $#$lines, $capacity - 1 ) ];
    if ( @visible && ( $overflow || _text_width( $args{pdf}, $visible[-1], $args{font}, $size ) > $args{width} ) ) {
        my $ellipsis = $args{overflow} eq 'ellipsis' || $args{overflow} eq 'shrink' ? '...' : '';
        $visible[-1] = _truncate_to_width( $visible[-1], $ellipsis, $args{pdf}, $args{font}, $size, $args{width} );
    }

    my $baseline = $args{top} - $size;
    for my $line (@visible) {
        $line = _truncate_to_width( $line, '', $args{pdf}, $args{font}, $size, $args{width} )
            if _text_width( $args{pdf}, $line, $args{font}, $size ) > $args{width};
        _draw_single_line(
            pdf   => $args{pdf},
            text  => $line,
            x     => $args{x},
            y     => $baseline,
            width => $args{width},
            font  => $args{font},
            size  => $size,
            align => $args{align},
        );
        $baseline -= $size * 1.2;
    }
}

sub _draw_single_line {
    my (%args) = @_;
    my $width = _text_width( $args{pdf}, $args{text}, $args{font}, $args{size} );
    my $x = $args{x};
    $x += ( $args{width} - $width ) / 2 if $args{align} eq 'center';
    $x += $args{width} - $width       if $args{align} eq 'right';
    $args{pdf}->Font( $args{font} );
    $args{pdf}->FontSize( $args{size} );
    $args{pdf}->Text( $x, $args{y}, $args{text} );
}

sub _wrap_text {
    my ( $text, $pdf, $font, $size, $width ) = @_;
    $text =~ s/\r/\n/g;
    my @lines;
    for my $paragraph ( split /\n+/, $text ) {
        my @words = grep { length } split /\s+/, $paragraph;
        my $line = '';
        for my $word (@words) {
            my $candidate = length($line) ? "$line $word" : $word;
            if ( length($line) && _text_width( $pdf, $candidate, $font, $size ) > $width ) {
                push @lines, $line;
                $line = $word;
            }
            else {
                $line = $candidate;
            }
        }
        push @lines, $line if length $line;
    }
    return \@lines;
}

sub _truncate_to_width {
    my ( $text, $suffix, $pdf, $font, $size, $width ) = @_;
    $text //= '';
    return '' if _text_width( $pdf, $suffix, $font, $size ) > $width;
    my ( $lo, $hi ) = ( 0, length($text) );
    while ( $lo < $hi ) {
        my $mid = int( ( $lo + $hi + 1 ) / 2 );
        if ( _text_width( $pdf, substr( $text, 0, $mid ) . $suffix, $font, $size ) <= $width ) {
            $lo = $mid;
        }
        else {
            $hi = $mid - 1;
        }
    }
    $text = substr( $text, 0, $lo );
    $text =~ s/\s+$//;
    return "$text$suffix";
}

sub _text_width {
    my ( $pdf, $text, $font, $size ) = @_;
    return $pdf->StrWidth( $text // '', $font, $size );
}

sub _resolve_source {
    my ( $source, $data ) = @_;
    my $value = $source // '';
    $value =~ s/\{\{marc:(\d{3})([0-9A-Za-z])\}\}/defined $data->{marc}{"$1$2"} ? $data->{marc}{"$1$2"} : ''/ge;
    $value =~ s/\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}/defined $data->{$1} ? $data->{$1} : ''/ge;
    return $value;
}

sub _guide_box {
    my ( $x, $y, $width, $height ) = @_;
    return join "\n",
        'q',
        '0.35 w',
        '0.70 0.70 0.70 RG',
        "$x $y $width $height re",
        'S',
        'Q',
        '';
}

1;
