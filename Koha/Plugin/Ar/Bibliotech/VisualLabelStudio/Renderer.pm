# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Renderer;

use Modern::Perl;
use utf8;

use Algorithm::CheckDigits qw(CheckDigits);
use C4::Context;
use C4::Creators::PDF;
use C4::Labels;
use GD::Barcode::Code39;
use Koha::Biblios;
use List::Util qw(max min);
use PDF::Reuse::Barcode ();

use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text qw(normalize_text);

sub new {
    my ($class) = @_;
    return bless {}, $class;
}

sub item_data {
    my ( $self, $item_number ) = @_;
    my $row = C4::Context->dbh->selectrow_hashref(
        q{
            SELECT
                i.itemnumber, i.barcode, i.itemcallnumber, i.homebranch,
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

    my %marc;
    my $biblio = Koha::Biblios->find( $row->{biblionumber} );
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
    $row->{marc} = { map { $_ => join( ' ', @{ $marc{$_} } ) } keys %marc };
    for my $key ( keys %$row ) {
        $row->{$key} = defined $row->{$key} ? normalize_text( $row->{$key} ) : '';
    }
    return $row;
}

sub render_pdf {
    my ( $self, %args ) = @_;
    my $cgi = $args{cgi};

    my $template = C4::Labels::Template->retrieve(
        template_id => $args{template_id},
        convert     => 1,
    );
    die 'La plantilla nativa seleccionada no existe.' unless ref $template;

    if ( $args{profile_id} ) {
        my $profile = C4::Labels::Profile->retrieve(
            profile_id => $args{profile_id},
            convert    => 1,
        );
        if ( ref $profile ) {
            $template->set_attr(
                top_margin  => $template->get_attr('top_margin') + $profile->get_attr('offset_vert'),
                left_margin => $template->get_attr('left_margin') + $profile->get_attr('offset_horz'),
                label_height => $template->get_attr('label_height') + $profile->get_attr('creep_vert'),
                label_width  => $template->get_attr('label_width') + $profile->get_attr('creep_horz'),
            );
        }
    }

    my $batch = C4::Labels::Batch->retrieve( batch_id => $args{batch_id} );
    die 'El lote nativo seleccionado no existe.' unless ref $batch;
    my $items = $batch->get_attr('items');
    die 'El lote no contiene ejemplares.' unless ref $items eq 'ARRAY' && @$items;

    my ( @records, @unreadable_items );
    for my $item (@$items) {
        my $data = eval { $self->item_data( $item->{item_number} ) };
        if ($data) {
            push @records, $data;
        }
        else {
            push @unreadable_items, $item->{item_number};
        }
    }
    die 'No se generó el PDF porque no pudieron leerse los ejemplares: '
        . join( ', ', @unreadable_items )
        if @unreadable_items;
    die 'Ningún ejemplar del lote pudo leerse.' unless @records;

    my @label_jobs;
    for my $data (@records) {
        push @label_jobs, { data => $data, blocks => $args{config}{blocks} };
        if ( ( $args{config}{print_mode} || 'single' ) eq 'paired' ) {
            push @label_jobs, {
                data   => $data,
                blocks => $args{config}{alternate_blocks} || [],
            };
        }
    }

    my $cols = $template->get_attr('cols');
    my $rows = $template->get_attr('rows');
    die 'La plantilla tiene una cantidad inválida de filas o columnas.' unless $cols > 0 && $rows > 0;
    my $capacity = $cols * $rows;
    die 'La posición inicial no pertenece a la hoja.' if $args{start_label} > $capacity;

    my $filename = sprintf 'etiquetas-visuales-lote-%d-%d-etiquetas.pdf',
        $args{batch_id}, scalar @label_jobs;
    my $pdf_data = q{};
    {
        # Construir el documento antes de enviar las cabeceras. Si un ejemplar
        # o código de barras es inválido, Koha podrá mostrar el error en lugar
        # de entregar al navegador un archivo PDF parcial o corrupto.
        local *STDOUT;
        open STDOUT, '>:raw', \$pdf_data
            or die "No se pudo preparar la salida PDF: $!";

        my $pdf = C4::Creators::PDF->new( InitVars => 0 );
        $pdf->Compress(1);
        $pdf->Mbox( 0, 0, $template->get_attr('page_width'), $template->get_attr('page_height') );

        my ( $row, $col, $llx, $lly ) = $template->get_label_position( $args{start_label} );
        for my $index ( 0 .. $#label_jobs ) {
            my $job  = $label_jobs[$index];
            my $data = $job->{data};
            if ( $args{config}{show_guides} ) {
                $pdf->Add( _guide_box( $llx, $lly, $template->get_attr('label_width'), $template->get_attr('label_height') ) );
            }
            for my $block ( @{ $job->{blocks} } ) {
                $self->_draw_block(
                    pdf          => $pdf,
                    block        => $block,
                    data         => $data,
                    label_llx    => $llx,
                    label_lly    => $lly,
                    label_width  => $template->get_attr('label_width'),
                    label_height => $template->get_attr('label_height'),
                    barcode_type => $args{barcode_type} || 'CODE39',
                );
            }

            next if $index == $#label_jobs;
            my ( $next_x, $next_y, $new_page ) = $template->get_next_label_pos;
            if ($new_page) {
                $pdf->Page;
                $pdf->Mbox( 0, 0, $template->get_attr('page_width'), $template->get_attr('page_height') );
            }
            ( $llx, $lly ) = ( $next_x, $next_y );
        }
        $pdf->End;
        close STDOUT or die "No se pudo finalizar la salida PDF: $!";
    }

    print $cgi->header(
        -type       => 'application/pdf',
        -encoding   => 'utf-8',
        -attachment => $filename,
    );
    print $pdf_data;
    return;
}

sub _draw_block {
    my ( $self, %args ) = @_;
    my $block = $args{block};
    my $value = _resolve_source( $block->{source}, $args{data} );
    return unless length $value;

    my $x = $args{label_llx} + ( $block->{x} / 100 * $args{label_width} );
    my $w = $block->{width} / 100 * $args{label_width};
    my $h = $block->{height} / 100 * $args{label_height};
    my $top = $args{label_lly} + $args{label_height} - ( $block->{y} / 100 * $args{label_height} );
    my $bottom = $top - $h;

    if ( $block->{type} eq 'barcode' ) {
        my $text_space = $block->{show_value} ? min( 10, $h * 0.25 ) : 0;
        _draw_barcode(
            value   => $value,
            type    => $args{barcode_type},
            x       => $x,
            y       => $bottom + $text_space,
            width   => $w,
            height  => max( 1, $h - $text_space ),
        );
        if ( $block->{show_value} ) {
            _draw_single_line(
                pdf   => $args{pdf},
                text  => $value,
                x     => $x,
                y     => $bottom,
                width => $w,
                font  => $block->{font},
                size  => min( $block->{font_size}, $text_space || $block->{font_size} ),
                align => $block->{align},
            );
        }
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
        overflow => $block->{overflow},
        max_lines => $block->{max_lines},
    );
}

sub _draw_barcode {
    my (%args) = @_;
    my $value = $args{value};
    my $type  = $args{type};

    # PDF::Reuse::Barcode dibuja los códigos con una altura base de 38 puntos.
    # ySize es un factor de escala, no una altura absoluta; convertir aquí evita
    # que las barras invadan las filas vecinas de la hoja.
    my $y_scale = $args{height} / 38;

    my $generated = eval {
        if ( $type =~ /^CODE39/ ) {
            my $encoded = $value;
            if ( $type eq 'CODE39MOD' ) {
                $encoded = CheckDigits('code_39')->complete($encoded);
            }
            elsif ( $type eq 'CODE39MOD10' ) {
                $encoded = CheckDigits('siret')->complete($encoded);
            }

            my $barcode = GD::Barcode::Code39->new("*$encoded*")
                or die $GD::Barcode::Code39::errStr;
            my $natural_width = ( length( $barcode->barcode ) * 0.9 ) + 20;
            PDF::Reuse::Barcode::Code39(
                x             => $args{x},
                y             => $args{y},
                value         => "*$encoded*",
                xSize         => $args{width} / $natural_width,
                ySize         => $y_scale,
                hide_asterisk => 1,
                text          => '',
                mode          => 'graphic',
            );
        }
        elsif ( $type eq 'COOP2OF5' || $type eq 'INDUSTRIAL2OF5' ) {
            my $bar_length = $type eq 'COOP2OF5' ? 9.43333333333333 : 13.1333333333333;
            my $natural_width = ( $bar_length * length($value) ) + 20;
            my %options = (
                x      => $args{x},
                y      => $args{y},
                value  => $value,
                xSize  => ( $args{width} / $natural_width ) * 0.9,
                ySize  => $y_scale,
                text   => '',
                mode   => 'graphic',
            );
            if ( $type eq 'COOP2OF5' ) {
                PDF::Reuse::Barcode::COOP2of5(%options);
            }
            else {
                PDF::Reuse::Barcode::Industrial2of5(%options);
            }
        }
        elsif ( $type eq 'EAN13' ) {
            my $encoded = sprintf '%013d', $value;
            PDF::Reuse::Barcode::EAN13(
                x      => $args{x},
                y      => $args{y},
                value  => $encoded,
                xSize  => ( $args{width} / 72 ) * 0.9,
                ySize  => $y_scale,
                text   => '',
                mode   => 'graphic',
            );
        }
        else {
            die "Tipo de código de barras no compatible: $type";
        }
        1;
    };
    return if $generated;

    my $error = $@ || 'error desconocido';
    $error =~ s/\s+$//;
    die "No se pudo generar el código de barras '$value': $error";
}

sub _draw_text_box {
    my (%args) = @_;
    my $size = $args{size};
    my ( $lines, $capacity, $overflow );

    while (1) {
        $capacity = int( $args{height} / ( $size * 1.2 ) );
        $capacity = 1 if $capacity < 1;
        $capacity = min( $capacity, $args{max_lines} ) if $args{max_lines};
        $lines = _wrap_text( $args{text}, $args{pdf}, $args{font}, $size, $args{width} );
        $overflow = @$lines > $capacity
            || grep { _text_width( $args{pdf}, $_, $args{font}, $size ) > $args{width} } @$lines;
        last if !$overflow || $args{overflow} ne 'shrink' || $size <= $args{min_size};
        $size -= 0.5;
    }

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
    while ( length($text) && _text_width( $pdf, "$text$suffix", $font, $size ) > $width ) {
        chop $text;
    }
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
