#!/usr/bin/perl
# Read-only final snapshot for an interactive CLI without Node. No files or update endpoint.
use strict;
use utf8;
use Encode qw(encode_utf8);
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

# Match displayScene for the native, Node-free CLI. Only use labels and
# measurements in the fenced block. Never copy evidence, URLs or raw JSON.
sub measurement {
    my ($n) = @_;
    return defined($n) && !ref($n) && $n =~ /\A-?\d+(?:\.\d+)?(?:e[+-]?\d+)?\z/i
        && abs($n) <= 9007199254740991;
}

sub label {
    my ($s, $limit) = @_;
    die "Invalid label\n" if !defined($s) || ref($s) || length($s) > $limit ||
        $s !~ /\S/ || $s =~ /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]|:\/\//;
    $s =~ s/`/ /g;
    return $s;
}

sub preview {
    my ($data) = @_;
    my $mode = $data->{mode} // 'auto';
    die "Invalid mode\n" unless $mode eq 'visual' || $mode eq 'auto';
    my %states = (ok => '확인', alert => '이상', suspect => '추정', unknown => '미확인');
    my @items = @{$data->{items}};
    die "Invalid view\n" unless ($data->{view} // '') =~ /\A(?:flow|impact|layers|timeline|compare|status)\z/;
    my (%seen, %confirmed, %trend, %has);
    my ($values, $rates, $peak, $useful) = (0, 0, 0, 0);
    my $network = ($data->{view} // '') =~ /\A(?:flow|layers|impact)\z/;
    my @minutes;
    if (ref($data->{times}) eq 'ARRAY' && @{$data->{times}} <= 24) {
        for (@{$data->{times}}) {
            unless (defined && /\A([01]\d|2[0-3]):([0-5]\d)\z/) { @minutes = (); last }
            my $t = 60*$1 + $2;
            if (@minutes && ($t <= $minutes[-1] || (@minutes > 1 && $t-$minutes[-1] != $minutes[1]-$minutes[0]))) {
                @minutes = (); last;
            }
            push @minutes, $t;
        }
    }
    for my $i (@items) {
        my ($id, $status, $v, $seq) = @$i{qw(id status value series)};
        die "Invalid item\n" unless defined($id) && $id =~ /\A[A-Za-z0-9_-]{1,24}\z/ && !exists $seen{$id}
            && exists $states{$status} && ref($i->{from} // []) eq 'ARRAY';
        my @parents = @{$i->{from} // []};
        die "Missing parent\n" if grep { !exists $seen{$_} } @parents;
        $seen{$id} = label($i->{name}, 48);
        for my $key (qw(value expected rate)) {
            next unless defined $i->{$key};
            die "Invalid measurement\n" unless measurement($i->{$key}) && $status ne 'unknown';
        }
        die "Missing observation\n" if defined($i->{expected}) && !defined($v);
        if (defined($v) && @minutes >= 2 && ref($seq) eq 'ARRAY' && @$seq == @minutes &&
            !(grep { !measurement($_) || $_ < 0 } @$seq) && $seq->[-1] == $v) {
            $trend{$id} = $seq;
            for (@$seq) { $peak = $_ if $_ > $peak }
        }
        next unless $status eq 'ok' || $status eq 'alert';
        $has{$status} = $confirmed{$id} = 1;
        ++$values if defined $v;
        ++$rates if defined $i->{rate};
        $useful ||= defined($i->{expected}) || $trend{$id} || ($network && grep { $confirmed{$_} } @parents);
    }
    return unless $mode eq 'visual' || $useful || $values >= 2 || $rates >= 2 || ($has{ok} && $has{alert});
    my $unit = (grep { defined $_->{value} } @items) ? label($data->{unit}, 14) : '';
    $unit = " $unit" if $unit =~ /^[a-z]/i;
    my %selected;
    for my $item ((grep { $_->{id} eq ($data->{focus} // '') } @items),
                  (grep { $_->{status} eq 'alert' } @items), @items) {
        $selected{$item->{id}} = 1;
        last if keys(%selected) == 4;
    }
    my @visible = grep { $selected{$_->{id}} } @items;
    my @numbers = map { $_->{value} } grep { defined $_->{value} } @visible;
    my $scale = 0;
    if (@numbers >= 2 && !%trend && !(grep { defined $_->{expected} } @visible) && !(grep { $_ < 0 } @numbers)) {
        for (@numbers) { $scale = $_ if $_ > $scale }
    }
    my @rows;
    for my $i (@visible) {
        my ($id, $v, $expected) = @$i{qw(id value expected)};
        my @parents = @{$i->{from} // []};
        my $line = $network && @parents ? "$seen{$parents[0]} → " : '';
        $line .= "[$states{$i->{status}}] $seen{$id}";
        $line .= "  $i->{rate} 요청/초" if defined $i->{rate};
        if (defined $expected) {
            $line .= "  기대 $expected$unit → 실제 $v$unit";
        } elsif (defined $v) {
            if (my $seq = $trend{$id}) {
                my $spark = join '', map { $_ == 0 ? '·' : substr('▁▂▃▄▅▆▇█', int($_/$peak*7+0.5), 1) } @$seq;
                $line .= "  $data->{times}[0] $spark $data->{times}[-1]";
            } elsif ($scale) {
                my $blocks = int($v / $scale * 10 + 0.5);
                $blocks = 1 if $v && !$blocks;
                $line .= '  ' . ('█' x $blocks) . ('·' x (10 - $blocks));
            }
            $line .= "  $v$unit";
        }
        push @rows, $line;
    }
    push @rows, '외 ' . (@items - @rows) . '개 항목' if @items > @rows;
    return "```text\n" . join("\n", @rows) . "\n```";
}

my $json = '';
while (read(STDIN, my $chunk, 4096)) {
    $json .= $chunk;
    die "Snapshot too large\n" if length($json) > 32768;
}
my $data = eval { decode_json($json) };
exit 0 if ref($data) eq 'HASH' && ($data->{mode} // '') eq 'text';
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
my $chart = preview($data) // exit 0;
sub chart_only { print encode_utf8("$chart\n"); exit 0 }
my $owner = eval { owner() } // chart_only();
open my $random, '<:raw', '/dev/urandom' or chart_only();
read($random, my $bytes, 24) == 24 or chart_only();
close $random;
my $key = unpack('H*', $bytes);
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Proto => 'tcp', Listen => 8)
    or chart_only();
my $host = '127.0.0.1:' . $server->sockport;
my $child = fork();
chart_only() unless defined $child;
if ($child) {
    print encode_utf8("$chart\n**[자세한 내용은 브라우저에서 확인하세요 ↗](http://$host/#$key)**\n");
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
