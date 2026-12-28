#!/usr/bin/perl
use strict;
use warnings;
use FindBin;
use JSON::PP;
use open ':std', ':encoding(UTF-8)';
my %scene=(traffic=>[0,'traffic'],security=>[1,'shield'],stock=>[2,'box']);
my $previous=(@ARGV && $ARGV[0] eq '--previous') ? shift : '';
my $key=shift // 'traffic';
die "Usage: perl pixel-cli.pl [--previous] [traffic|security|stock]\n" unless exists $scene{$key};
my $path="$FindBin::Bin/incident-lab.html";
open my $file, '<:raw', $path or die "$path: $!";
my ($data)= do {local $/; <$file>} =~ m{<script id="pixel-frames" type="application/json">(.+?)</script>}s;
my $demo=decode_json($data);
my $color=-t STDOUT && !exists $ENV{NO_COLOR} && ($ENV{TERM}//'') ne 'dumb';
my $cols=$ENV{COLUMNS}//'';
if(-t STDOUT && $cols !~ /^\d+$/ && -x '/bin/stty'){
    my $size=`/bin/stty size 2>/dev/null`;
    ($cols)=$size =~ / (\d+)\s*$/;
}
my $variant=$previous ? 'previous' : (($cols||0)>0 && $cols<54 ? 'compact' : 'frames');
my $text=$demo->{$variant}[$scene{$key}[0]];
my %colors;
for my $c (keys %{$demo->{palette}}){
    my @rgb=map {hex} $demo->{palette}{$c}=~ /([0-9a-f]{2})/ig;
    $colors{$c}=$color ? "\e[38;2;".join(';',@rgb)."m" : '';
}
$text =~ s/~([a-z])/$colors{$1}/ge;
$path =~ s{([^a-zA-Z0-9_./-])}{sprintf("%%%02X",ord($1))}ge;
my $link="file://$path#".$scene{$key}[1];
my @lines=split /\n/,$text;
my $last=pop @lines;
print join("\n",@lines),"\n";
if($color){ print "\e]8;;$link\e\\",$last,"\e]8;;\e\\\e[0m\n" }
else{ print "$last\n$link\n" }
