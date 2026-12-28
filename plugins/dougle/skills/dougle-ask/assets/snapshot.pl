#!/usr/bin/perl
# Read-only final snapshot for an interactive CLI without Node. No files or update endpoint.
use strict;
use warnings;
use FindBin qw($Bin);
use IO::Select;
use IO::Socket::INET;
use JSON::PP qw(decode_json encode_json);
use POSIX qw(setsid);

sub owner {
    my $pid = getppid;
    for (1..16) {
        last if $pid <= 1;
        open my $ps, '-|', '/bin/ps', '-ww', '-p', $pid, '-o', 'ppid=,comm=' or last;
        my $row = <$ps> // '';
        close $ps;
        last unless $row =~ /^\s*(\d+)\s+(.+?)\s*$/;
        my ($parent, $name) = ($1, $2);
        $name =~ s{.*/}{};
        return $pid if $name =~ /^(?:claude|codex)(?:-(?:aarch64|x86_64)-[a-z0-9_.-]+)?$/;
        $pid = $parent;
    }
    die "No interactive CLI\n";
}

my $owner = owner();
my $json = '';
while (read(STDIN, my $chunk, 4096)) {
    $json .= $chunk;
    die "Snapshot too large\n" if length($json) > 32768;
}
my $data = eval { decode_json($json) };
die "Invalid snapshot\n" unless ref($data) eq 'HASH' && ref($data->{items}) eq 'ARRAY'
    && @{$data->{items}} && @{$data->{items}} <= 24;
# As in the GUI, the shared browser renderer validates the scene before display.
my $event = "data: " . encode_json($data) . "\n\n";
my %files = ('/' => '<!doctype html><html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dougle</title><style>body{background:#050f1b;color:white;margin:4vh auto;width:94%;max-width:1170px;font:16px sans-serif}</style><body><div id="view"></div><script type="module" src="/client.mjs"></script></body></html>');
for my $file (qw(client.mjs scene.mjs view.mjs view.css)) {
    open my $fh, '<:raw', "$Bin/$file" or die "Missing view asset\n";
    local $/;
    $files{"/$file"} = <$fh>;
}
open my $random, '<:raw', '/dev/urandom' or die "No entropy\n";
read($random, my $bytes, 24) == 24 or die "No entropy\n";
close $random;
my $key = unpack('H*', $bytes);
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Proto => 'tcp', Listen => 8)
    or die "Cannot bind loopback\n";
my $host = '127.0.0.1:' . $server->sockport;
my $child = fork();
die "Cannot fork\n" unless defined $child;
if ($child) {
    print encode_json({link => "http://$host/#$key"}), "\n";
    exit;
}
setsid() >= 0 or exit;
open STDIN, '<', '/dev/null' or exit;
open STDOUT, '>', '/dev/null' or exit;
open STDERR, '>', '/dev/null' or exit;
$SIG{PIPE} = 'IGNORE';
my $connections = IO::Select->new($server);
my $until = time + 600;
my $headers = join("\r\n", 'Connection: close', 'Cache-Control: no-store', 'Referrer-Policy: no-referrer',
    'X-Content-Type-Options: nosniff',
    "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");

sub serve {
    my ($socket) = @_;
    my $buffer = '';
    while (index($buffer, "\r\n\r\n") < 0) {
        return unless sysread($socket, my $part, 2048);
        $buffer .= $part;
        return if length($buffer) > 16384;
    }
    my ($line, @rows) = split /\r\n/, (split /\r\n\r\n/, $buffer, 2)[0];
    my ($path) = $line =~ m{^GET (/[\w.]*?) HTTP/1\.[01]$};
    my %h;
    for (@rows) {
        return unless /^([\w-]+):[ \t]*(.*)$/;
        my ($name, $value) = (lc $1, $2);
        return if exists $h{$name};
        $h{$name} = $value;
    }
    if ($path && ($h{host} // '') eq $host && ($h{origin} // "http://$host") eq "http://$host") {
        if (exists $files{$path}) {
            my $type = $path eq '/' ? 'text/html' : $path eq '/view.css' ? 'text/css' : 'text/javascript';
            print $socket "HTTP/1.1 200 OK\r\n$headers\r\nContent-Type: $type; charset=utf-8\r\n\r\n$files{$path}";
            return;
        }
        if ($path eq '/stream' && ($h{authorization} // '') eq "Bearer $key" && $connections->count <= 12) {
            print $socket "HTTP/1.1 200 OK\r\n$headers\r\nContent-Type: text/event-stream\r\n\r\n$event" or return;
            $connections->add($socket);
            return;
        }
    }
    print $socket "HTTP/1.1 403 Forbidden\r\n$headers\r\n\r\n";
}

while (time < $until && kill(0, $owner)) {
    for my $ready ($connections->can_read(0.5)) {
        if ($ready != $server) {
            $connections->remove($ready);
            close $ready;
            next;
        }
        my $client = $server->accept or next;
        $client->autoflush(1);
        local $SIG{ALRM} = sub { die "Timeout\n" };
        eval { alarm 2; serve($client) };
        alarm 0;
        close $client unless $connections->exists($client);
    }
}
