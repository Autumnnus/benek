#!/usr/bin/perl
# Usage: nowplaying-bridge.pl /path/libNowPlayingBridge.dylib
# Loads the bridge library into an Apple-signed perl process and starts the stream.
use strict;
use warnings;
use DynaLoader;

my $library = shift @ARGV or die "library path required\n";
my $handle = DynaLoader::dl_load_file($library, 0) or die "cannot load $library\n";
my $symbol = DynaLoader::dl_find_symbol($handle, "nowplaying_stream") or die "symbol missing\n";
my $stream = DynaLoader::dl_install_xsub("main::nowplaying_stream", $symbol);
&$stream();
