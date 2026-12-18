#!/usr/bin/perl
# Derive typed checked-IR mutants of the world_open_executable wrapper.
#
# usage: open-executable-ir-mutants.pl INPUT.vvair OUTPUT.vvair copy|shared|directory|effect
#
# copy, shared and directory append a renamed copy of the library wrapper that
# contains the intrinsic. copy keeps it exact (the control). shared gives its
# receiver a shared &World reborrow, and directory types both the parameter and
# the receiver as &mut Directory, each otherwise structurally valid. effect
# removes world_open_executable from every declared authority line.
use strict;
use warnings;

die "usage: $0 INPUT OUTPUT copy|shared|directory|effect\n" unless @ARGV == 3;
my ($src, $out, $kind) = @ARGV;
open my $in, '<', $src or die "$src: $!\n";
my $text = do { local $/; <$in> };
close $in;
my @lines = split /\n/, $text, -1;
my @types = grep { $lines[$_] =~ /^type / } 0 .. $#lines;
my $count = @types;
my @world = grep { $lines[$types[$_]] eq 'type "World" world' } 0 .. $count - 1;
die "expected one World type\n" unless @world == 1;
my $world = $world[0];
my ($mutref) = grep { $lines[$types[$_]] eq "type \"&mut t$world\" ref mut $world" } 0 .. $count - 1;
die "no &mut World type\n" unless defined $mutref;
my ($start) = grep { index($lines[$_], 'fn "$std::io::__velvalia_open_executable" ') == 0 } 0 .. $#lines;
die "no open_executable wrapper\n" unless defined $start;
my ($end) = grep { $lines[$_] eq 'endfn' } $start .. $#lines;
die "unterminated wrapper\n" unless defined $end;
my @body = @lines[$start .. $end];
my @call = grep { / intrinsic / && /"world_open_executable"/ } @body;
die "expected one world_open_executable call\n" unless @call == 1;
my $receiver = (split ' ', $call[0])[4];
my @local_lines = grep { $body[$_] =~ /^local / } 0 .. $#body;

if ($kind eq 'effect') {
    my @auth = grep { $lines[$_] =~ /^authority / && $lines[$_] =~ /"world_open_executable"/ } 0 .. $#lines;
    die "no authority line names world_open_executable\n" unless @auth;
    $lines[$_] =~ s/ "world_open_executable"//g for @auth;
} else {
    my @added;
    if ($kind eq 'shared') {
        @added = ("type \"&t$world\" ref shared $world");
        my $new = $count;
        $body[$local_lines[$receiver]] =~ s/ \Q$mutref\E let/ $new let/g;
        my @borrow = grep { my @f = split ' ', $body[$_]; @f >= 3 && $f[1] eq 'borrow' && $f[2] eq $receiver } 0 .. $#body;
        die "expected one receiver borrow\n" unless @borrow == 1;
        $body[$borrow[0]] =~ s/ borrow \Q$receiver\E mut / borrow $receiver shared /g;
    } elsif ($kind eq 'copy') {
        @added = ();
    } elsif ($kind eq 'directory') {
        @added = ('type "Directory" directory', "type \"&mut t$count\" ref mut $count");
        my $new = $count + 1;
        for my $index (0, $receiver) {
            my $line = $body[$local_lines[$index]];
            die "local is not &mut World: $line\n" unless index($line, " $mutref let") >= 0;
            $body[$local_lines[$index]] =~ s/ \Q$mutref\E let/ $new let/g;
        }
    } else {
        die "unknown mutant kind: $kind\n";
    }
    $body[0] =~ s/fn "\$std::io::__velvalia_open_executable"/fn "\$probe_open_executable"/;
    splice @lines, $types[-1] + 1, 0, @added;
    pop @lines while @lines && $lines[-1] eq '';
    push @lines, @body, '';
}
open my $fh, '>', $out or die "$out: $!\n";
print $fh join("\n", @lines);
close $fh or die "$out: $!\n";
