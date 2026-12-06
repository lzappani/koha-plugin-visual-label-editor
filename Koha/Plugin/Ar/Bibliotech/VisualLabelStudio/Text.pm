# Copyright (C) 2026 Leandro Zappani
# SPDX-License-Identifier: GPL-3.0-only

package Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text;

use strict;
use warnings;
use utf8;

use Encode qw(decode encode FB_CROAK);
use Exporter qw(import);
use Scalar::Util qw(looks_like_number);

our @EXPORT_OK = qw(normalize_structure normalize_text);

sub normalize_structure {
    my ($value) = @_;
    if ( ref $value eq 'HASH' ) {
        return { map { $_ => normalize_structure( $value->{$_} ) } keys %$value };
    }
    if ( ref $value eq 'ARRAY' ) {
        return [ map { normalize_structure($_) } @$value ];
    }
    return $value if ref $value || !defined $value || looks_like_number($value);
    return normalize_text($value);
}

sub normalize_text {
    my ($value) = @_;
    return q{} unless defined $value;
    return $value if ref $value;

    my $text = $value;
    if ( !utf8::is_utf8($text) ) {
        my $decoded = eval { decode( 'UTF-8', $text, FB_CROAK ) };
        $text = $@ ? decode( 'Windows-1252', $text ) : $decoded;
    }

    # Reparar una o dos capas de UTF-8 interpretado previamente como
    # Windows-1252. Se trabaja por secuencias para no alterar texto correcto
    # que conviva en el mismo valor con una palabra dañada.
    for ( 1 .. 2 ) {
        my $before = $text;
        $text =~ s{(\x{00E2}..|[\x{00C2}\x{00C3}].)}{_decode_mojibake_sequence($1)}ges;
        last if $text eq $before;
    }
    return $text;
}

sub _decode_mojibake_sequence {
    my ($value) = @_;
    my $bytes = eval { encode( 'Windows-1252', $value, FB_CROAK ) };
    return $value if $@;
    my $decoded = eval { decode( 'UTF-8', $bytes, FB_CROAK ) };
    return $@ ? $value : $decoded;
}

1;
