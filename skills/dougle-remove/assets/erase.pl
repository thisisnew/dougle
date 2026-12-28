#!/usr/bin/perl
# Only exact, whole-file records. The host resolves evidence and edits shared
# notes under the store's writer lock before committing this local deletion.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);
use Encode qw(decode encode FB_CROAK LEAVE_SRC);
use Fcntl qw(:flock);
use File::Basename qw(dirname);
use File::Path qw(make_path);
use JSON::PP;
umask 0077;
my $json = JSON::PP->new->utf8->canonical;
sub stop { die "local_deletion: $_[0]\n" }
my ($command,$ref) = @ARGV;
stop('usage') unless (@ARGV == 1 && $command eq 'plan') ||
    (@ARGV == 2 && $command =~ /\A(?:stage|finish)\z/ && $ref =~ /\A[a-f0-9]{64}\z/);
stop('home') unless ($ENV{HOME}//'') =~ m{\A/};
my $root = "$ENV{HOME}/.dougle";
my $pending = "$root/.deleting";
my $key = qr/[A-Za-z0-9][A-Za-z0-9_.-]{0,127}/;
my $source = qr/(?:$key~)?S[0-9][a-zA-Z0-9.-]{0,63}/;
stop('store') unless -d $root && !-l $root && !-l $pending;
my @locks;
for my $dir ($root,"$root/questions","$root/sharing/approved-copies") {
    stop('link') if -l $dir || -l "$root/sharing";
    next unless -d $dir;
    open my $fh,'<',$dir or stop('lock');
    flock($fh,LOCK_EX) or stop('lock');
    push @locks,$fh;
}

sub path {
    my ($dir,$rel)=@_;
    for my $part (split m{/},$rel,-1) {
        stop('path') if $part eq '' || $part =~ /\A\.\.?\z|[\\\x00-\x1f]/;
        $dir.='/'.encode('UTF-8',$part);
        stop('link') if -l $dir;
    }
    return $dir;
}
sub children {
    my ($dir)=@_;
    stop('directory') if -l $dir || !-d $dir;
    opendir my $dh,$dir or stop('read');
    return sort map { decode('UTF-8',$_,FB_CROAK|LEAVE_SRC) } grep { $_ ne '.' && $_ ne '..' } readdir $dh;
}
sub file {
    my ($p)=@_;
    stop('unsafe_file') unless -f $p && !-l $p && (stat($p))[3] == 1;
    open my $fh,'<:raw',$p or stop('read');
    return $fh;
}
sub digest { return Digest::SHA->new(256)->addfile(file($_[0]))->hexdigest }
sub read_json {
    my $fh=file($_[0]);
    local $/;
    my $data=eval { $json->decode(scalar <$fh>) };
    stop('invalid_record') unless ref($data) eq 'HASH';
    return $data;
}
sub inventory {
    my ($dir,$files,$prefix)=@_;
    for my $name (children($dir)) {
        my $p=path($dir,$name);
        if (-d $p) { inventory($p,$files,"$prefix$name/") }
        else { $files->{$prefix.$name}=digest($p) }
    }
}
sub ids {
    my ($items,$pattern)=@_;
    stop('selection') unless ref($items) eq 'ARRAY';
    my %ids;
    for (@$items) {
        stop('selection') unless defined && !ref && /\A$pattern\z/ && !$ids{$_}++;
    }
    return \%ids;
}
sub collect {
    my ($scope,$initial)=@_;
    my $sources=ids($scope->{sources}//[],$source);
    my $claims=ids($scope->{claims}//[],qr/(?:$key~)?$key\/$key/);
    my $packages=ids($scope->{packages}//[],$key);
    stop('empty') unless keys %$sources || keys %$claims || keys %$packages;
    for my $id (keys %$packages) {
        stop('binding') if $id eq 'approved-copies' || ($initial && !-f path($root,"sharing/$id/binding.md"));
    }
    my %files;
    for my $id (keys %$sources) {
        my ($base,$stem)=$id =~ /~/ ? split(/~/,$id) : ('',$id);
        my $rel=(length($base) ? "workspaces/$base/" : '')."sources/$stem.md";
        my $p=path($root,$rel);
        stop('source_missing') if $initial && !-f $p;
        if (-e $p) {
            if ($scope->{fetch}) {
                my $fh=file($p);
                my @origins=grep { /^[ \t*-]*Imported-From:\s*\S/ } <$fh>;
                stop('private_source') unless @origins == 1 &&
                    $origins[0] =~ m{^[ \t*-]*Imported-From:[ \t]*(?:github\.com/)?\Q$scope->{fetch}\E\S+};
            }
            $files{$rel}=digest($p);
        }
        my $dir=path($root,"materials/$id");
        next unless -e $dir;
        for my $unit (children($dir)) {
            stop('unknown_material') unless $unit =~ /\AU[0-9]{6,12}\.md\z/;
            $files{"materials/$id/$unit"}=digest(path($dir,$unit));
        }
    }
    my $questions=path($root,'questions');
    if (-d $questions) {
        for my $name (children($questions)) {
            next unless $name =~ /\AC9[a-f0-9]{32}\.json\z/;
            my $p=path($questions,$name);
            my $q=read_json($p);
            stop('invalid_question') unless ref($q->{sources}) eq 'ARRAY' && ref($q->{claims}) eq 'ARRAY';
            next unless (grep { $sources->{$_} } @{$q->{sources}}) || (grep { $claims->{$_} } @{$q->{claims}});
            $files{"questions/$name"}=digest($p);
        }
    }
    # Same destination tuple as share-copy.pl. Do not clear unrelated caches.
    for my $tuple (@{$scope->{copies}//[]}) {
        stop('copy') unless ref($tuple) eq 'ARRAY' && @$tuple==4 && !grep {
            ref || !defined || !length || length > 300 || /[\s\p{Cc}]/
        } @$tuple;
        stop('copy') unless $tuple->[0] =~ m{\A[\w-]+/[\w.-]+\z}a &&
                            $tuple->[2] =~ m{\Aknowledge/[\w-][\w.-]*\z}a;
        my $rel='sharing/approved-copies/'.sha256_hex($json->encode($tuple)).'.json';
        my $p=path($root,$rel);
        $files{$rel}=digest($p) if -e $p;
    }
    my $legacy=path($root,'recovery');
    my @backups;
    if (-d $legacy) {
        for my $op (children($legacy)) {
            next unless $op =~ /\A$key\z/;
            my $dir=path($legacy,$op);
            next unless -d $dir;
            my $meta=path($dir,'record.json');
            next unless -f $meta;
            my $r=read_json($meta);
            next unless ($r->{format}//'') eq 'dougle-recovery/v1';
            my $set=($r->{kind}//'') eq 'package' ? $packages :
                ($r->{kind}//'') eq 'source' ? $sources :
                ($r->{kind}//'') eq 'fetch' ? {%$sources,%$claims} : {};
            my @targets=@{$r->{targets}//[]};
            unless (grep { $set->{$_} } @targets) {
                # Never silently leave a copy inside a different operation.
                stop('mixed_backup') if grep { exists $files{$_} } keys %{$r->{files}//{}};
                next;
            }
            stop('mixed_backup') if grep { !$set->{$_} } @targets;
            stop('pending_backup') unless ($r->{state}//'') =~ /\A(?:ready|restored)\z/;
            my %actual;
            inventory(path($dir,'before'),\%actual,'');
            stop('changed_backup') unless $json->encode(\%actual) eq $json->encode($r->{files})
                && join(',',children($dir)) eq 'before,record.json';
            $files{"recovery/$op/record.json"}=digest($meta);
            $files{"recovery/$op/before/$_"}=$actual{$_} for keys %actual;
            push @backups,$op;
        }
    }
    return {scope=>$scope,files=>\%files,backups=>\@backups};
}
sub purge {
    my ($dir)=@_;
    for my $name (children($dir)) {
        my $p=path($dir,$name);
        if (-d $p) { purge($p) }
        else { stop('unsafe_file') unless -f $p; unlink $p or stop('cleanup') }
    }
    rmdir $dir or stop('cleanup');
}
sub run {
    if ($command ne 'finish') {
        my $scope=eval { $json->decode(do { local $/; <STDIN> }) };
        stop('selection') unless ref($scope) eq 'HASH' &&
            !grep { !/\A(?:sources|claims|packages|copies|fetch)\z/ } keys %$scope;
        my @active = -d $pending ? children($pending) : ();
        stop('pending') if @active;
        stop('fetch_scope') if exists $scope->{fetch} && (ref($scope->{fetch}) ||
            ($scope->{fetch}//'') !~ m{\A[\w.-]+/[\w.-]+\@[a-f0-9]{7,40} knowledge/[\w.-]+/\z}a || @{$scope->{packages}//[]});
        my $plan=collect($scope,1);
        my $raw=$json->encode($plan);
        my $hash=sha256_hex($raw);
        if ($command eq 'plan') {
            return {ref=>$hash,files=>scalar keys %{$plan->{files}},legacy=>scalar @{$plan->{backups}}};
        }
        stop('stale_plan') unless $ref eq $hash;
        mkdir($pending,0700) or stop('directory') unless -d $pending;
        my $dir=path($pending,$ref);
        mkdir($dir,0700) or stop('pending');
        mkdir("$dir/before",0700) or stop('directory');
        mkdir("$dir/work",0700) or stop('directory');
        open my $fh,'>:raw',"$dir/plan.json" or stop('write');
        print $fh $raw or stop('write');
        close $fh or stop('write');
        for my $rel (sort keys %{$plan->{files}}) {
            my $old=path($root,$rel);
            my $new=path("$dir/before",$rel);
            make_path(dirname($new),{mode=>0700});
            stop('changed') unless digest($old) eq $plan->{files}{$rel};
            rename($old,$new) or stop('move');
        }
        return {state=>'pending',ref=>$ref};
    }
    my $dir=path($pending,$ref);
    my $done=path($pending,"committed-$ref");
    if (-d $dir) {
        my $meta=path($dir,'plan.json');
        stop('invalid_plan') unless digest($meta) eq $ref;
        my $plan=read_json($meta);
        my %actual;
        inventory(path($dir,'before'),\%actual,'');
        stop('incomplete') unless $json->encode(\%actual) eq $json->encode($plan->{files});
        my $left=collect($plan->{scope},0);
        stop('not_removed') if keys %{$left->{files}};
        for my $id (@{$plan->{scope}{packages}//[]}) {
            stop('binding_remains') if -e path($root,"sharing/$id");
        }
        for my $id (@{$plan->{scope}{sources}//[]}) {
            my $folder=path($root,"materials/$id");
            rmdir $folder or stop('materials_remain') if -d $folder;
        }
        for my $id (@{$plan->{backups}}) {
            my $folder=path($root,"recovery/$id");
            next unless -d $folder;
            my %rest;
            inventory($folder,\%rest,'');
            stop('changed_backup') if keys %rest;
            purge($folder);
        }
        my %work;
        inventory(path($dir,'work'),\%work,'');
        stop('unexpected_file') unless join(',',children($dir)) eq 'before,plan.json,work';
        stop('pending') if -e $done;
        rename($dir,$done) or stop('commit');
    }
    stop('missing') unless -d $done;
    stop('unexpected_file') if grep { !/\A(?:before|work|plan\.json)\z/ } children($done);
    # Keep the verified plan until both trees are gone. A retry after the
    # final unlink is allowed to remove only the already empty directory.
    my $meta=path($done,'plan.json');
    if (-e $meta) {
        stop('invalid_plan') unless digest($meta) eq $ref;
        for my $part ('before','work') {
            my $folder=path($done,$part);
            purge($folder) if -e $folder;
        }
        unlink $meta or stop('cleanup');
    }
    rmdir $done or stop('cleanup');
    return {state=>'deleted'};
}
print $json->encode(run()),"\n";
