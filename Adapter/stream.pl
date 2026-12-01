use DynaLoader;
my $lib = $ARGV[0]; my $fn = $ARGV[1] // "isla_stream";
my $h = DynaLoader::dl_load_file($lib, 0) or die "no carga $lib: " . DynaLoader::dl_error();
my $s = DynaLoader::dl_find_symbol($h, $fn) or die "sin simbolo $fn";
my $f = DynaLoader::dl_install_xsub("main::$fn", $s);
&$f();
