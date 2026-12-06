use strict;
use warnings;
use utf8;

use Encode qw(decode encode);
use FindBin qw($Bin);
use Test::More;

use lib "$Bin/../";
use Koha::Plugin::Ar::Bibliotech::VisualLabelStudio::Text qw(normalize_structure normalize_text);

is( normalize_text('Diseño áéíóú'), 'Diseño áéíóú', 'conserva Unicode correcto' );

my $utf8_bytes = encode( 'UTF-8', 'Diseño áéíóú' );
is( normalize_text($utf8_bytes), 'Diseño áéíóú', 'decodifica bytes UTF-8' );

my $mojibake = decode( 'Windows-1252', encode( 'UTF-8', 'Diseño áéíóú' ) );
is( normalize_text($mojibake), 'Diseño áéíóú', 'repara una capa de mojibake' );

my $double_mojibake = decode( 'Windows-1252', encode( 'UTF-8', $mojibake ) );
is( normalize_text($double_mojibake), 'Diseño áéíóú', 'repara dos capas de mojibake' );

is(
    normalize_text("Título correcto y $mojibake"),
    'Título correcto y Diseño áéíóú',
    'repara una palabra dañada sin alterar el texto correcto vecino'
);

is_deeply(
    normalize_structure( { name => $mojibake, values => [ $utf8_bytes, 42 ] } ),
    { name => 'Diseño áéíóú', values => [ 'Diseño áéíóú', 42 ] },
    'normaliza estructuras destinadas a JSON'
);

done_testing;
