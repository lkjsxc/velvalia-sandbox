#!/usr/bin/perl
# Reviewed stack effects in production emitters. Keep this independent of
# profiling kinds and of reachability in a particular linked specimen.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);

# The operation list alone cannot establish dominance or count iterations.
# Bind every module in both trees, including callers, layout and constants
# in files without a direct Assembler reference. Roles guide review only.
sub owner {
    my ($file, $source) = @_;
    my $role =
        $file =~ m{/(?:table_)?tests\.vva$} ? 'test' :
        $file =~ m{^src/x86} ? 'encoder' :
        $file =~ m{/uefi/user\.vva$} ? 'user' :
        $file =~ m{/uefi(?:/|\.)} ? 'firmware' :
        $file =~ m{/(?:cache|units|units/claims)\.vva$} ? 'fragment/link' :
        $file =~ m{/(?:image_data|records|units/image_tables|units/table_data)\.vva$} ? 'data' :
        $file =~ m{/profiling\.vva$} ? 'signal' :
        $file =~ m{/(?:workers|platform|read_region|child_entry|process|entry|foreign|foreign_session|
                       connect_deadline|environment|lifecycle|network|readiness|storage|unix|diagnostics)\.vva$}x ? 'linux' :
        'shared';
    return "owner $file $role " . sha256_hex($source) . "\n";
}

sub inventory {
    my ($file, $text) = @_;
    my $source = $text;
    my @rows;
    $text =~ s{//[^\n]*}{}g;
    my $fn = 'module';
    # Parentheses in nested call arguments are balanced before taking a site.
    my $args = qr/(\((?:[^()]++|(?-1))*\))/;
    my $effect = qr/
        \.(?:call|call_register|raw|raw_bytes|relative_entry|append_fragment|
            open_frame|restore_frame|manage_stack|start_stack|push_argument|output|
            pad_arguments|release_arguments|veneer_\w+|system_memory|encode_\w+|memory|word) |
        \b(?:a|self)\.(?:push|pop) |
        \b(?:stack_available|stack_check|prologue|helper_frame|guarded_frame|helper_site) |
        \.bytes\.(?:push|extend\w*|insert|resize|append|splice|truncate) |
        \.(?:rr|lea|mov|address|immediate|load|load_width)(?=\((?:0x\w+,)?(?:SP|BP|\d+)(?:,|\))) |
        \b(?:workers|read_region)::emit |
        \.bind(?=\((?:p\.(?:file_map_readonly|read_region_drop|image_\w+|worker_\w+|file_open|directory_open_directory)|ifreceive\{p\.channel_|label\))) |
        \b(?:kill_wait|byte_io|file_io)
    /x;
    for my $part (split /(?=\bfn\s+\w+\s*(?:<|\())/, $text) {
        $fn = $1 if $part =~ /^fn\s+(\w+)/;
        my $body = $part;
        $body =~ s/\bpub(?:\(\w+\))?\s*$//;
        $part =~ s/\s+//g;
        my @sites;
        while ($part =~ /(?:$effect)$args|(?:VVACODE\d+|velvalia-native-functions-\d+)|\.bytes\[[^;]+?\][-+^|&]?=(?!=)[^;]+;|\b(?:a|self|assembler)\.bytes=(?!=)[^;]+;|&mut\w+\.bytes\b/g) {
            push @sites, $&;
        }
        # Also bind the geometry arguments, branch predicates and order of
        # operations inside the constructors, outgoing areas and veneers.
        if (($file eq 'src/native.vva' && $fn =~ /^(?:invoke|call|stack_check|guarded_frame)$/) ||
            ($file eq 'src/native/platform.vva' && $fn eq 'emit') ||
            ($file eq 'src/x86.vva' && $fn =~ /^(?:output|open_frame|restore_frame|pad_arguments|release_arguments|rr|push|pop)$/) ||
            ($file =~ m{^src/native/uefi/} && $fn =~ /^(?:enter_firmware|timer|setup_segments)$/)) {
            # Keep reviewed instructions readable in diffs. Platform setup
            # is pinned through the entry call, before diagnostics and exit.
            $body =~ s/(a\.call\(entry_label\);).*/$1/s if $file eq 'src/native/platform.vva';
            @sites = grep {length} map {s/^\s+|\s+$//g; $_} split /\n/, $body;
        } elsif ($file eq 'src/native/platform.vva' || $file eq 'src/native/process.vva') {
            # No branch or label may enter after either nested-call check.
            while ($part =~ /super::stack_check\(a,p,8,None\);/g) {
                die "unguarded nested call in $file\n"
                    unless substr($part, pos($part)) =~ /^a\.call\(p\.open_beneath\);/;
            }
        }
        next unless @sites;
        push @rows, "$file $fn\n", map { "  $_\n" } @sites;
    }
    return owner($file, $source) . join('', @rows);
}

sub check_controls {
    my ($file, $source, $expected) = @_;
    my @changes = (
        ['src/native.vva', 'a.open_frame(bytes);', 'a.push(BP); a.mov(BP,SP); a.lea(SP,SP,-16);'],
        ['src/native/read_region.vva', 'a.bind(p.file_map_readonly); super::helper_frame(a, p, 208);',
            'super::helper_frame(a, p, 208); a.bind(p.file_map_readonly);'],
        ['src/native/read_region.vva', 'a.store(BP,-16,DI);', 'a.rr(0x29,4,A,true);'],
        ['src/native/read_region.vva', 'a.store(BP,-16,DI);', 'a.raw(&[0x55,0xe8]);'],
        ['src/native/read_region.vva', 'a.store(BP,-16,DI);', 'a.bytes.push(0x55);'],
        ['src/native/units.vva', 'workers::emit(', 'a.raw(&[0x55]); workers::emit('],
        ['src/native/units.vva', 'workers::emit(', 'a.bytes=vec![0x55]; workers::emit('],
        ['src/native/process.vva', 'a.bind(p.directory_open_directory);', 'a.call(p.open_beneath);'],
        ['src/native/process.vva', 'super::stack_check(a, p, 8, None);', ''],
        ['src/native.vva', 'stack_bytes + 8, self.site', 'stack_bytes, self.site'],
        ['src/native/uefi/memory.vva', 'stack_available(a, p, 88, site)', 'stack_available(a, p, 80, site)'],
        ['src/x86.vva', 'self.output(reg);', ''],
        ['src/native/cache.vva', 'VVACODE4', 'VVACODE3'],
        # Mutations leaving the ordered stack API expressions unchanged.
        ['src/native/uefi/memory.vva', '[B, BP, R12, R13, R14, R15] { a.veneer_push',
            '[B, BP, R12, R13, R14, R15, R15] { a.veneer_push'],
        ['src/native/uefi/memory.vva', 'user::STACK_TOP, 0x202, UCODE', 'user::STACK_TOP, 0, 0x202, UCODE'],
        ['src/native/uefi/memory.vva', 'a.condition(4, immediate);', 'a.condition(5, immediate);'],
        ['src/native/workers.vva', 'a.condition(9,waited); super::epilogue', 'a.condition(8,waited); super::epilogue'],
        ['src/native/read_region.vva', 'super::helper_frame(a, p, 208);', 'if false { super::helper_frame(a, p, 208); }'],
        ['src/native/process.vva', 'a.condition(3, directory_ready);', 'a.condition(2, directory_ready);'],
        ['src/native/platform.vva', 'a.condition(4, read_only);', 'a.condition(5, read_only);'],
        ['src/native/platform.vva', 'a.condition(5, failed);', 'a.condition(4, failed);'],
        ['src/native/platform.vva', 'let arguments = [DI, SI, D, C, R8, R9];', 'let arguments = [DI, SI, D, C, R8];'],
        ['src/native/registers.vva', 'let pool = [R8, R9, R10, DI, SI, B, R14, R15];',
            'let pool = [R8, R9, R10, DI, SI, BP, R14, R15];'],
        ['src/native/uefi/user.vva', 'const STACK_TOP: u64 = STACK + 4096;', 'const STACK_TOP: u64 = STACK + 8192;'],
        ['src/native/uefi/memory.vva', 'const IRQ_STACK_TOP: i64 = 0x4000;', 'const IRQ_STACK_TOP: i64 = 0x3000;'],
    );
    for my $test (@changes) {
        my ($path, $old, $new) = @$test;
        next if $file ne $path;
        my $copy = $source;
        $copy =~ s/\Q$old\E/$new/ or die "stale control in $file: $old\n";
        die "missed stack effect in $file: $new\n" if $expected eq inventory($file, $copy);
    }
}
for my $file (@ARGV) {
    open my $fh, '<:raw', $file or die "$file: $!\n";
    my $source = do {local $/; <$fh>};
    $source =~ s/\r\n/\n/g;
    my $expected = inventory($file, $source);
    check_controls($file, $source, $expected);
    print $expected;
}
