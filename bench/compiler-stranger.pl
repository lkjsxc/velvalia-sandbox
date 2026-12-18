#!/usr/bin/env perl
use strict;
use warnings;
use JSON::PP;
use Encode qw(encode decode FB_CROAK);
use Digest::SHA qw(sha256_hex);
use File::Path qw(make_path remove_tree);
use File::Copy qw(copy);
use File::Find qw(find);
use Cwd qw(abs_path);
use Time::HiRes qw(time sleep);
use IPC::Open3;
use IO::Select;
use Symbol qw(gensym);
use POSIX qw(setsid WNOHANG);

my $json = JSON::PP->new->canonical->utf8;
my $text_json = JSON::PP->new->canonical;
my $script = abs_path($0);
(my $root = $script) =~ s{/bench/[^/]+$}{};
sub load_json { my ($path)=@_; open my $f,'<:raw',$path or die "$path: $!"; local $/; return $json->decode(<$f>); }
sub save_json {
    my ($path,$value)=@_;my $temporary="$path.tmp.$$";
    open my $f,'>:raw',$temporary or die "$temporary: $!";
    print $f $json->encode($value),"\n";close $f or die "$temporary: $!";
    rename $temporary,$path or die "$path: $!";
}
sub read_bytes { my ($path)=@_; open my $f,'<:raw',$path or die "$path: $!"; local $/; return <$f>; }
sub read_text { return decode('UTF-8',read_bytes($_[0]),FB_CROAK); }
sub write_text { write_bytes($_[0],encode('UTF-8',$_[1])); }
sub write_bytes { my ($path,$bytes)=@_; open my $f,'>:raw',$path or die "$path: $!"; print $f $bytes; close $f or die $!; }
sub capture {
    my ($cwd,$stdin,@command)=@_;
    my $old=Cwd::getcwd(); chdir $cwd or die "$cwd: $!";
    my ($in,$out); my $err=gensym;
    my $pid=eval {open3($in,$out,$err,@command)};
    my $launch_error=$@;
    chdir $old or die $!;
    die $launch_error if $launch_error;
    binmode $in; binmode $out; binmode $err;
    print $in $stdin if defined $stdin;
    close $in;
    my $select=IO::Select->new($out,$err);
    my ($stdout,$stderr)=('','');
    my $out_fileno=fileno($out);
    while ($select->count) {
        for my $handle ($select->can_read) {
            my $count=sysread($handle,my $chunk,65536);
            die "read child: $!" unless defined $count;
            if (!$count) {$select->remove($handle);close $handle;next;}
            if (fileno($handle)==$out_fileno) {$stdout.=$chunk;} else {$stderr.=$chunk;}
        }
    }
    waitpid($pid,0)==$pid or die "wait for child: $!";
    return {exit=>($?&127 ? 128+($?&127) : $?>>8),stdout=>$stdout,stderr=>$stderr};
}
sub require_ok { my ($r,$what)=@_; die "$what failed: $r->{stderr}\n$r->{stdout}" if $r->{exit}; return $r->{stdout}; }
sub source_files {
    my ($dir)=@_; my @files;
    find({no_chdir=>1,wanted=>sub {return unless -f $_ && !-l $_; (my $path=$_) =~ s{^\Q$dir\E/}{}; push @files,$path if $path =~ m{^(src|library|tools|tests)/};}},$dir);
    return [sort @files];
}
sub source_path {
    my ($run,$path)=@_;
    die "path outside granted source trees" unless defined $path && $path =~ m{^(src|library|tools|tests)/} && $path !~ m{(?:^|/)\.\.?(?:/|$)|//|/$} && $path !~ /\0/;
    my $full="$run/source/$path";
    my $check=$full;
    while ($check ne "$run/source") {die "symlink path refused" if -l $check; $check =~ s{/[^/]+$}{};}
    return $full;
}
sub archive {
    my ($repository,$revision,$destination)=@_;
    make_path($destination);
    my $r=capture($repository,undef,'git','archive','--format=tar',$revision,'src','library','tools','tests');
    require_ok($r,"archive $revision");
    require_ok(capture($destination,$r->{stdout},'tar','-xf','-'),"extract $revision");
    my $files=source_files($destination);
    for my $path (@$files) {die "historical .rs needs an explicit projection policy" if $path =~ /\.rs$/ && $path =~ m{^(src|library)/};}
}
sub selector {
    my ($run)=@_;
    return ('--source-dir',"$run/source",'--library-dir',"$run/source/library",
        '--store',"$run/store",'--store-key',"$run/key",'--store-bytes','2147483648');
}
sub compiler_run {
    my ($run,$state,$command,@args)=@_;
    my $r=eval {
        $command eq '--help' ? capture("$run/source",undef,$state->{binary},'--help')
            : capture("$run/source",undef,$state->{binary},$command,'src/main.vva',selector($run),@args);
    };
    if ($@) {
        my $error=$@;
        save_json("$run/adapter-failure.json",{error=>"compiler launch/capture: $error"});
        die $error;
    }
    $r->{stdout}=decode('UTF-8',$r->{stdout},FB_CROAK);
    $r->{stderr}=decode('UTF-8',$r->{stderr},FB_CROAK);
    return $r;
}
sub prepare {
    my ($repository,$binary,$run,$case,$mode,$model,$max_calls,$replicate_seed)=@_;
    my $preparation_started=time;
    die "existing run $run" if -e $run;
    make_path("$run/agent","$run/store","$run/logs");
    my $parent=require_ok(capture($repository,undef,'git','rev-parse',"$case->{revision}^"),'parent'); chomp $parent;
    archive($repository,$parent,"$run/source");
    archive($repository,$case->{revision},"$run/desired");
    open my $random,'<:raw','/dev/urandom' or die $!;
    my $count=read($random,my $key,32); die "short entropy read" unless $count==32; close $random;
    write_bytes("$run/key",$key); chmod 0600,"$run/key";
    my %baseline=map {$_=>sha256_hex(read_bytes("$run/source/$_"))} @{source_files("$run/source")};
    my $state={version=>1,case=>$case,mode=>$mode,model=>$model,reasoning_effort=>'medium',parent=>$parent,
        binary=>$binary,binary_sha256=>sha256_hex(read_bytes($binary)),harness_sha256=>sha256_hex(read_bytes($script)),
        calls=>0,payload_bytes=>0,response_bytes=>0,gates=>[],max_calls=>$max_calls,
        setup_started=>time,baseline=>\%baseline,full_repository_gate=>"not-run"};
    $state->{replicate_seed}=$replicate_seed if defined $replicate_seed;
    save_json("$run/state.json",$state);
    if ($mode eq 'commands' || $mode eq 'hybrid' || defined $replicate_seed) {
        my $r=compiler_run($run,$state,'build','--index','-o',"$run/index-image",'--stats');
        save_json("$run/logs/setup-index.json",$r);
        if (!$r->{exit} && $r->{stdout}=~/VELVALIA_SNAPSHOT ([0-9a-f]{64})/) {$state->{initial_snapshot}=$1;}
        else {$state->{setup_error}="index failed";$state->{setup_result}=$r;}
    }
    $state->{setup_seconds}=time-$state->{setup_started};
    $state->{preparation_seconds}=time-$preparation_started;
    $state->{started}=time;
    save_json("$run/state.json",$state);
    return $state;
}
sub candidate_changes {
    my ($run,$state)=@_;my %changed;
    for my $path (@{source_files("$run/source")}) {
        my $bytes=read_bytes("$run/source/$path");
        $changed{$path}=decode('UTF-8',$bytes,FB_CROAK)
            if !exists $state->{baseline}{$path} || sha256_hex(read_bytes("$run/source/$path")) ne $state->{baseline}{$path};
    }
    for my $path (keys %{$state->{baseline}}) {$changed{$path}=undef unless -e "$run/source/$path";}
    return \%changed;
}
sub gate {
    my ($run,$state)=@_;
    my $check=compiler_run($run,$state,'check');
    my $result={checker_pass=>$check->{exit}==0?JSON::PP::true:JSON::PP::false,
        checker=>$check,canonical_target_pass=>undef,full_repository_gate=>"not-run",
        scope=>"current producer checks complete historical selected root; canonical target equality is stricter than behavior"};
    if (!$check->{exit}) {
        my $compare=compiler_run($run,$state,'compare','--against','src/main.vva',
            '--against-source-dir',"$run/desired",'--against-library-dir',"$run/desired/library",'--limit','8');
        $result->{comparison}=$compare;
        $result->{canonical_target_pass}=JSON::PP::false if !$compare->{exit};
        if (!$compare->{exit} && $compare->{stdout}=~/identity-domain=velvalia-checked-meaning-1 before=([0-9a-f]{64}) after=([0-9a-f]{64})/ && $1 eq $2) {
            $result->{canonical_target_pass}=JSON::PP::true;
        }
    }
    push @{$state->{gates}},$result;
    return $result;
}
sub perform {
    my ($run,$state,$tool,$a)=@_;
    die "experiment tool-call allowance exhausted ($state->{max_calls})" if $state->{calls}>$state->{max_calls};
    if ($tool eq 'gate') {return gate($run,$state);}
    if ($tool eq 'finish') {$state->{finished}=time;$state->{reason}=$a->{reason}//'';return {finished=>JSON::PP::true};}
    if ($tool eq 'compiler') {
        die "compiler commands unavailable in files arm" unless $state->{mode} eq 'commands' || $state->{mode} eq 'hybrid';
        my @args=@{$a->{argv}//[]};
        my $command=shift(@args)//'--help';
        if ($state->{mode} eq 'hybrid' && $command eq 'build') {
            die "only build --index is available" unless @args==1 && $args[0] eq '--index' && !exists $a->{request};
            return compiler_run($run,$state,'build','--index','-o',"$run/index-image",'--stats');
        }
        die "only --help, query and edit are available" unless $command=~/^(--help|query|edit)$/;
        if ($command eq '--help') {die "help takes no arguments" if @args; return compiler_run($run,$state,'--help');}
        my %values=map {$_=>1} qw(--kind --id --snapshot --cursor --depth --limit --bytes);
        my %flags=map {$_=>1} qw(--help --dry-run --recover --stats);
        for (my $i=0;$i<@args;$i++) {
            if ($values{$args[$i]}) {die "missing option value" if ++$i>=@args; next;}
            die "option outside experiment: $args[$i]" unless $flags{$args[$i]};
        }
        if (exists $a->{request}) {
            die "request only applies to edit" unless $command eq 'edit';
            my $raw=ref($a->{request})?$text_json->encode($a->{request}):$a->{request};
            write_text("$run/request.json",$raw);
            push @args,'--request',"$run/request.json";
        }
        my $r=compiler_run($run,$state,$command,@args);
        if ($command eq 'edit') {push @{$state->{edit_exits}},$r->{exit};}
        return $r;
    }
    die "file tools unavailable in commands arm" unless $state->{mode} eq 'files' || $state->{mode} eq 'hybrid';
    if ($tool eq 'list') {
        my $prefix=$a->{prefix}//'';
        return {paths=>[grep {index($_,$prefix)==0} @{source_files("$run/source")}]};
    }
    if ($tool eq 'read') {
        my $bytes=read_bytes(source_path($run,$a->{path}));
        my $offset=$a->{offset}//0; my $length=$a->{length}//length($bytes);
        die "invalid range" if $offset<0 || $length<0;
        return {path=>$a->{path},offset=>$offset,total_bytes=>length($bytes),text=>decode('UTF-8',substr($bytes,$offset,$length),FB_CROAK)};
    }
    if ($tool eq 'search') {
        my $needle=$a->{literal}//'';die "empty search" if !length($needle);
        my $limit=$a->{limit}//40;die "invalid limit" if $limit<1;
        my @hits;my $prefix=$a->{prefix}//'';
        FILE: for my $path (@{source_files("$run/source")}) {
            next if index($path,$prefix)!=0;
            my @lines=split /\n/,read_text("$run/source/$path"),-1;
            for my $i (0..$#lines) {
                next if index($lines[$i],$needle)<0;
                push @hits,{path=>$path,line=>$i+1,text=>$lines[$i]};
                last FILE if @hits >= $limit;
            }
        }
        return {hits=>\@hits,limit=>$limit};
    }
    if ($tool eq 'replace' || $tool eq 'write') {die "writes are limited to the src/library task scope" unless ($a->{path}//'') =~ m{^(src|library)/};}
    if ($tool eq 'replace') {
        my $path=source_path($run,$a->{path});
        my $text=read_text($path); my $old=$a->{old}//'';my $new=$a->{new}//'';
        die "replacement requires nonempty exact old text" unless length($old);
        my $at=index($text,$old);die "old text absent" if $at<0;
        die "old text is ambiguous" if index($text,$old,$at+length($old))>=0;
        substr($text,$at,length($old),$new);
        write_text($path,$text);
        return {path=>$a->{path},written_bytes=>length(encode('UTF-8',$text))};
    }
    if ($tool eq 'write') {
        my $path=source_path($run,$a->{path});
        my $parent=$path;$parent=~s{/[^/]+$}{};
        die "parent directory absent" unless -d $parent;
        my $text=$a->{text}//'';
        write_text($path,$text);
        return {path=>$a->{path},written_bytes=>length(encode('UTF-8',$text))};
    }
    die "unknown experiment tool";
}
sub schema {
    my ($properties,@required)=@_;
    return {type=>'object',properties=>$properties,required=>\@required,additionalProperties=>JSON::PP::false};
}
sub tool_definitions {
    my ($state)=@_;
    my $s={type=>'string'}; my $n={type=>'integer',minimum=>0};
    my @tools=(
        {name=>'gate',description=>'Check the current candidate and compare its canonical checked meaning to the hidden historical target. This is a historical case check, not the full repository gate.',inputSchema=>schema({})},
        {name=>'finish',description=>'Finish this attempt, explaining what succeeded or blocked you.',inputSchema=>schema({reason=>$s},'reason')});
    if ($state->{mode} eq 'commands' || $state->{mode} eq 'hybrid') {
        unshift @tools,{name=>'compiler',description=>'Run the supplied binary with raw --help, query, or edit arguments. The source selector, library, store and private key are injected. request, if supplied, is the complete raw request file content passed to --request; its schema is determined only by the binary. No source files are accessible by other means.',
            inputSchema=>schema({argv=>{type=>'array',items=>$s},request=>$s},'argv')};
        if ($state->{mode} eq 'hybrid') {
            $tools[0]{description}='Run the supplied compiler with --help, query or edit; the source/library/store selectors are injected. The request field is raw JSON for edit. Use build --index to refresh the query index after file edits. Queries do not assert source freshness.';
        }
    }
    if ($state->{mode} eq 'files' || $state->{mode} eq 'hybrid') {
        unshift @tools,
            {name=>'list',description=>'List source file paths with an optional prefix.',inputSchema=>schema({prefix=>$s})},
            {name=>'read',description=>'Read exact file text, optionally selecting a byte range.',inputSchema=>schema({path=>$s,offset=>$n,length=>$n},'path')},
            {name=>'search',description=>'Search source lines for a literal string.',inputSchema=>schema({literal=>$s,prefix=>$s,limit=>{type=>'integer',minimum=>1}},'literal')},
            {name=>'replace',description=>'Replace one exact unique piece of file text.',inputSchema=>schema({path=>$s,old=>$s,new=>$s},qw(path old new))},
            {name=>'write',description=>'Write the complete text of a source file beneath an existing directory.',inputSchema=>schema({path=>$s,text=>$s},qw(path text))};
    }
    return \@tools;
}
sub serve {
    my ($run)=@_;
    my $adapter_sha256=sha256_hex(read_bytes($script));
    $|=1;
    while (my $line=<STDIN>) {
        my $request=eval {$json->decode($line)};next unless $request && exists $request->{id};
        my $id=$request->{id};my $method=$request->{method}//'';
        my $state=load_json("$run/state.json");
        my $response;
        if ($method eq 'initialize') {
            $response={protocolVersion=>'2024-11-05',capabilities=>{tools=>{}},serverInfo=>{name=>'velvalia-stranger',version=>'1'}};
        } elsif ($method eq 'ping') {$response={};}
        elsif ($method eq 'tools/list') {$response={tools=>tool_definitions($state)};}
        elsif ($method eq 'tools/call') {
            $state->{calls}++;
            my $t0=time;my $tool=$request->{params}{name};my $args=$request->{params}{arguments}//{};
            my $candidate_path;
            my $result=eval {
                if ($tool eq 'gate') {
                    $state->{gate_attempts}=($state->{gate_attempts}//scalar(@{$state->{gates}}))+1;
                    $candidate_path=sprintf("$run/gate-%02d-files.json",$state->{gate_attempts});
                    die "candidate snapshot already exists" if -e $candidate_path;
                    save_json($candidate_path,candidate_changes($run,$state));
                }
                perform($run,$state,$tool,$args);
            };
            my $error=$@;
            $result={error=>$error} if $error;
            my $payload=$text_json->encode($result);
            my $payload_bytes=length(encode('UTF-8',$payload));
            $response={content=>[{type=>'text',text=>$payload}],isError=>$error?JSON::PP::true:JSON::PP::false};
            my $response_bytes=length($json->encode($response));
            $state->{payload_bytes}+=$payload_bytes;
            $state->{response_bytes}+=$response_bytes;
            my $record={number=>$state->{calls},tool=>$tool,arguments=>$args,result=>$result,seconds=>time-$t0,
                payload_bytes=>$payload_bytes,response_bytes=>$response_bytes,adapter_sha256=>$adapter_sha256};
            $record->{candidate_snapshot_sha256}=sha256_hex(read_bytes($candidate_path))
                if defined($candidate_path) && -f $candidate_path;
            save_json(sprintf("$run/logs/tool-%03d.json",$state->{calls}),$record);
            save_json("$run/state.json",$state);
        } else {
            print $json->encode({jsonrpc=>'2.0',id=>$id,error=>{code=>-32601,message=>'method not found'}}),"\n";next;
        }
        print $json->encode({jsonrpc=>'2.0',id=>$id,result=>$response}),"\n";
    }
}
sub finish_run {
    my ($run)=@_;my $state=load_json("$run/state.json");
    $state->{finished}//=time;$state->{wall_seconds}=$state->{finished}-$state->{started};
    my %changed;
    for my $path (@{source_files("$run/source")}) {
        my $bytes=read_bytes("$run/source/$path");
        $changed{$path}=decode('UTF-8',$bytes,FB_CROAK) if !exists $state->{baseline}{$path} || sha256_hex($bytes) ne $state->{baseline}{$path};
    }
    for my $path (keys %{$state->{baseline}}) {$changed{$path}=undef unless -e "$run/source/$path";}
    save_json("$run/final-files.json",\%changed);
    $state->{changed_files}=[sort keys %changed];
    if (-f "$run/agent-trace.jsonl") {
        my $raw=read_bytes("$run/agent-trace.jsonl");my ($attempted,$outside)=(0,0);
        for my $line (split /\n/,$raw) {
            my $event=eval {$json->decode($line)};next unless $event && ($event->{type}//'') eq 'item.started';
            my $item=$event->{item}//{};
            if (($item->{type}//'') eq 'mcp_tool_call') {$attempted++;$outside++ if ($item->{server}//'') ne 'stranger';}
            elsif (($item->{type}//'') =~ /^(command_execution|file_change|web_search)$/) {$outside++;}
        }
        $state->{attempted_tool_calls}=$attempted;
        $state->{outside_tool_calls}=$outside;
    }
    delete $state->{baseline};
    save_json("$run/state.json",$state);
    return $state;
}
sub prompt {
    my ($state)=@_;
    my $c=$state->{case};my $paths=join(', ',@{$c->{paths}});
    if (defined $state->{replicate_seed} || $state->{mode} eq 'hybrid') {
        return "You are an independent programmer seeing this program and language for the first time. Complete this real historical change.\n\nTASK: $c->{task}\nLikely affected files: $paths\n\nUse only the listed stranger MCP tools; source/library selectors are already set and no desired implementation is visible. Submit your first complete candidate using gate; checker and exact historical equality are distinct, and exact equality is stricter than behavior. Corrections after a failed gate are recorded separately. The full repository gate is not run. Finish with a concise reason. Limit: $state->{max_calls} calls and an external wall allowance. No shell, filesystem, web, external documentation, prior project context or other agents. Do not ask for hints or invent success.\n";
    }
    my $access=$state->{mode} eq 'commands'
        ? "Only the compiler MCP tool is available for reading/changing the program. Learn from what the binary itself prints; no documentation or source filesystem tools are available. Initial indexed snapshot: ".($state->{initial_snapshot}//'unavailable')."."
        : "Only ordinary file listing, reading, searching and text editing MCP tools are available for the program. Do not use structural query/edit commands.";
    return "You are an independent programmer seeing this program and language for the first time. Complete this real historical change.\n\nTASK: $c->{task}\nLikely affected files: $paths\n\n$access\nThe surrounding source tree and library have already been selected. Their configuration is infrastructure, not a hint about the edit. No desired implementation is visible.\nUse the common gate tool when your first complete candidate is ready; its checker result and exact historical target equality are separate measurements. Exact equality is stricter than behavioral equivalence. You may make a correction after a failed check, but every attempt is recorded. The full tools/check.sh repository gate is a separate not-run metric unless the coordinator runs it.\nCall finish with a concise reason when done or blocked. Do not ask anyone for hints. This experiment grants at most $state->{max_calls} tool calls and a finite external wall-time allowance. Use no tools other than this experiment's MCP tools. Do not use filesystem, shell, web, other agents, prior project instructions or external documentation. A blocked attempt is useful evidence; do not invent success.\n";
}
sub run_agent {
    my ($run,$state,$seconds)=@_;
    my $text=prompt($state);write_text("$run/prompt.txt",$text);
    $state->{agent_allowance_seconds}=$seconds;
    $state->{task_bytes}=length(encode('UTF-8',$text));
    $state->{tool_schema_bytes}=length($json->encode(tool_definitions($state)));
    if (defined $state->{replicate_seed} || $state->{mode} eq 'hybrid') {
        my %files=(%$state,mode=>'files'); delete $files{replicate_seed};
        $state->{startup_budget_bytes}=length(encode('UTF-8',prompt(\%files)))+length($json->encode(tool_definitions(\%files)));
        die "startup prompt and schemas exceed files-only budget" if $state->{task_bytes}+$state->{tool_schema_bytes}>$state->{startup_budget_bytes};
    }
    save_json("$run/state.json",$state);
    my $pid=fork();die "fork: $!" unless defined $pid;
    if (!$pid) {
        eval {
            setsid()>=0 or die "setsid: $!";
            open STDIN,'<:raw',"$run/prompt.txt" or die $!;
            open STDOUT,'>:raw',"$run/agent-trace.jsonl" or die $!;
            open STDERR,'>:raw',"$run/agent-stderr.txt" or die $!;
            exec 'codex','exec','--ephemeral','--skip-git-repo-check',
                '--model',$state->{model},'-c','model_reasoning_effort="medium"',
                '--approve-for-me','--cd',"$run/agent",'--trust','--json','--color','never',
                '--disable','shell_tool','--disable','unified_exec','--disable','apps',
                '--disable','browser_use','--disable','computer_use','--disable','skill_search',
                '--enable','skip_host_skill_discovery','-c','web_search="disabled"',
                '-c','mcp_servers.stranger.command="perl"',
                '-c','mcp_servers.stranger.args='.$json->encode([$script,'serve',$run]),
                '-c','mcp_servers.stranger.tool_timeout_sec=900',
                '-o',"$run/agent-final.txt",'-';
            die "exec codex: $!";
        };
        print STDERR $@;
        POSIX::_exit(127);
    }
    my $started=time;my $timed_out=0;my $status;
    while (1) {
        my $wait=waitpid($pid,WNOHANG);
        if ($wait==$pid) {$status=$?;last;}
        die "wait for agent: $!" if $wait<0;
        if (-f "$run/adapter-failure.json" || time-$started>$seconds) {
            $timed_out=1 unless -f "$run/adapter-failure.json";
            kill 'TERM',-$pid,$pid;sleep 1;kill 'KILL',-$pid,$pid;
            waitpid($pid,0)==$pid or die "reap agent: $!";
            $status=$?;last;
        }
        sleep 0.25;
    }
    my $exit=$status&127 ? 128+($status&127) : $status>>8;
    $state=load_json("$run/state.json");
    $state->{agent_exit}=$exit;$state->{timed_out}=($timed_out || $state->{pause_timeout})?JSON::PP::true:JSON::PP::false;
    save_json("$run/state.json",$state);
    # Allowance exhaustion is an experiment outcome; a failed CLI or
    # unavailable fixture is not. Even a partial proposal cannot make it one.
    my $error;
    if (-f "$run/adapter-failure.json") {
        $error=load_json("$run/adapter-failure.json")->{error};
    } elsif (!$state->{timed_out} && $exit) {
        $error="agent launch/exec or process failure (exit $exit)";
    } else {
        my $trace=-f "$run/agent-trace.jsonl"?read_bytes("$run/agent-trace.jsonl"):'';
        my $stderr=-f "$run/agent-stderr.txt"?read_bytes("$run/agent-stderr.txt"):'';
        my @events=map {my $event=eval {$json->decode($_)}; ref($event) eq 'HASH' ? ($event) : ()} split /\n/,$trace;
        my @diagnostics=($stderr);
        for my $event (@events) {
            my $type=$event->{type}//'';
            if ($type eq 'error' || $type eq 'turn.failed') {push @diagnostics,$json->encode($event);}
            elsif ($type eq 'item.completed' && ($event->{item}{type}//'') eq 'mcp_tool_call' &&
                ($event->{item}{server}//'') eq 'stranger' && defined($event->{item}{error})) {
                my $detail=$json->encode($event->{item}{error});
                push @diagnostics,$detail;
                $error="experiment MCP transport failed" if $detail =~ /(?:transport|connection) (?:closed|error)|broken pipe/i;
            }
        }
        if (grep {/MCP tool call requires approval|MCP startup (?:failed|incomplete)|MCP client for .stranger. failed to start/i} @diagnostics) {
            $error="experiment MCP approval or startup failed";
        } elsif (!$state->{timed_out} && !defined($error)) {
            if (grep {($_->{type}//'') eq 'turn.failed'} @events) {
                $error="agent reported a failed turn";
            } elsif (!grep {($_->{type}//'') eq 'turn.completed'} @events) {
                $error="agent exited without a completed turn";
            }
        }
    }
    if (defined $error) {
        # Reap the agent group, including any surviving MCP adapter.
        if (kill 0,-$pid) {kill 'TERM',-$pid;sleep 1;kill 'KILL',-$pid;}
        die "$error; see $run/agent-stderr.txt and agent-trace.jsonl\n";
    }
    return finish_run($run);
}
sub edit_metrics {
    my ($run)=@_;my @invocations;my @requests;my $gate_requests;my $gate_calls=0;
    for my $path (sort glob("$run/logs/tool-*.json")) {
        my $r=load_json($path);
        if ($r->{tool} eq 'gate') {$gate_calls++;$gate_requests//=scalar @requests;next;}
        next unless $r->{tool} eq 'compiler';
        my $a=$r->{arguments};my @argv=@{$a->{argv}//[]};
        next unless @argv && $argv[0] eq 'edit';
        my $help=grep {$_ eq '--help' || $_ eq '-h'} @argv;
        my $dry=grep {$_ eq '--dry-run'} @argv;
        my $recovery=grep {$_ eq '--recover'} @argv;
        my $diagnostic=($r->{result}{stderr}//'')=~/\b(E_[A-Z0-9_]+)\b/?$1:undef;
        my $kind=$help?'help':$recovery?'recovery':exists($a->{request})?($dry?'request-dry-run':'request'):'usage';
        my $event={tool_record=>$r->{number},kind=>$kind,exit=>$r->{result}{exit},diagnostic=>$diagnostic};
        push @invocations,$event;
        next unless exists($a->{request}) && !$help && !$recovery;
        my $request=ref($a->{request}) eq 'HASH'?$a->{request}:eval {$text_json->decode($a->{request})};
        $event->{operations}=[map {ref($_) eq 'HASH'?$_->{op}:undef} @{$request->{operations}}]
            if ref($request) eq 'HASH' && ref($request->{operations}) eq 'ARRAY';
        push @requests,$event;
    }
    return {first_edit_invocation=>$invocations[0],first_edit_request=>$requests[0],
        edit_invocation_count=>scalar(@invocations),edit_request_count=>scalar(@requests),
        requests_before_first_gate=>$gate_requests,gate_invocation_count=>$gate_calls};
}
sub submission_metadata {
    my ($run)=@_;my @refusals;my $finish;
    for my $path (sort glob("$run/logs/tool-*.json")) {
        my $r=load_json($path);
        push @refusals,{tool_record=>$r->{number},tool=>$r->{tool}}
            if ($r->{result}{error}//'') =~ /^experiment tool-call allowance exhausted/;
        $finish={tool_record=>$r->{number},reason=>$r->{arguments}{reason},
            accepted=>exists($r->{result}{error})?JSON::PP::false:JSON::PP::true}
            if $r->{tool} eq 'finish';
    }
    my $snapshot="$run/gate-01-files.json";my $proposal;
    if (-f $snapshot) {
        my $files=load_json($snapshot);my @paths=sort keys %$files;
        $proposal={snapshot_sha256=>sha256_hex(read_bytes($snapshot)),paths=>\@paths,
            empty=>@paths?JSON::PP::false:JSON::PP::true};
    }
    return {first_proposal=>$proposal,allowance_refusals=>\@refusals,last_finish_request=>$finish};
}
sub report {
    my ($out)=@_;
    my @rows;
    for my $path (sort glob("$out/*/state.json")) {
        my $s=load_json($path);my $g=$s->{gates}[0]//{};
        (my $run=$path)=~s{/state\.json$}{};
        my $pauses=-f "$run/coordinator-pauses.json"?load_json("$run/coordinator-pauses.json"):[];
        my $setup_pause=0;for my $pause (@$pauses) {$setup_pause+=$pause->{seconds} if $pause->{stage} eq 'setup';}
        my $target=$g->{comparison} && $g->{comparison}{exit} ? undef : $g->{canonical_target_pass};
        push @rows,{case=>$s->{case}{id},mode=>$s->{mode},model=>$s->{model},reasoning_effort=>'medium',calls=>$s->{calls},agent_exit=>$s->{agent_exit},
            task_bytes=>$s->{task_bytes}//0,tool_schema_bytes=>$s->{tool_schema_bytes},startup_budget_bytes=>$s->{startup_budget_bytes},replicate_seed=>$s->{replicate_seed},payload_bytes=>$s->{payload_bytes},response_bytes=>$s->{response_bytes},
            wall_seconds=>$s->{wall_seconds}//0,setup_seconds=>$s->{setup_seconds},preparation_seconds=>$s->{preparation_seconds},
            setup_pause_seconds=>$setup_pause,setup_active_seconds=>defined($s->{setup_seconds})?$s->{setup_seconds}-$setup_pause:undef,
            preparation_active_seconds=>defined($s->{preparation_seconds})?$s->{preparation_seconds}-$setup_pause:undef,
            checker_first=>$g->{checker_pass},target_first=>$target,
            attempted_tool_calls=>$s->{attempted_tool_calls},outside_tool_calls=>$s->{outside_tool_calls},setup_error=>$s->{setup_error},
            gate_called=>@{$s->{gates}}?JSON::PP::true:JSON::PP::false,full_repository_gate=>$s->{full_repository_gate},
            full_gate_evidence=>$s->{full_gate_evidence},full_gate_shared=>$s->{full_gate_shared},
            full_gate_executed_for=>$s->{full_gate_executed_for},full_gate_seconds=>$s->{full_gate_seconds},
            edit_metrics=>edit_metrics($run),submission=>submission_metadata($run),candidate_kind=>'first-explicit-gate-submission',
            reason=>$s->{reason}//'',timed_out=>($s->{timed_out} || $s->{pause_timeout})?JSON::PP::true:JSON::PP::false,
            path=>$path};
    }
    save_json("$out/results.json",\@rows);
    print $json->encode(\@rows),"\n";
}
sub recover_first_candidate {
    my ($repository,$run,$state)=@_;
    my $path="$run/gate-01-files.json";
    return load_json($path) if -f $path;
    die "missing command-arm snapshot requires inspection" unless $state->{mode} eq 'files';
    my %files;my @used;my $saw_gate=0;my $gate_number;
    for my $log (sort glob("$run/logs/tool-*.json")) {
        my $record=load_json($log);
        if ($record->{tool} eq 'gate') {$saw_gate=1;$gate_number=$record->{number};last;}
        next unless $record->{tool} eq 'replace' || $record->{tool} eq 'write';
        next if exists $record->{result}{error};
        my $a=$record->{arguments};my $name=$a->{path};
        die "candidate change outside language scope" unless $name=~m{^(src|library)/} && $name!~m{(?:^|/)\.\.?(?:/|$)|//|/$};
        if ($record->{tool} eq 'write') {$files{$name}=$a->{text};}
        else {
            if (!exists $files{$name}) {
                my $r=capture($repository,undef,'git','show',"$state->{parent}:$name");
                $files{$name}=decode('UTF-8',require_ok($r,'recover original source'),FB_CROAK);
            }
            my $at=index($files{$name},$a->{old});
            die "recorded replacement cannot be replayed uniquely" if $at<0 || index($files{$name},$a->{old},$at+length($a->{old}))>=0;
            substr($files{$name},$at,length($a->{old}),$a->{new});
        }
        push @used,$record->{number};
    }
    die "first gate record is missing" unless $saw_gate;
    save_json($path,\%files);
    save_json("$run/gate-01-recovery.json",{method=>'deterministic replay of recorded successful text edits up to first gate',
        parent=>$state->{parent},tool_records=>\@used,first_gate_tool_record=>$gate_number,
        explicit_checker_executed=>@{$state->{gates}}?JSON::PP::true:JSON::PP::false,
        snapshot_sha256=>sha256_hex(read_bytes($path))});
    return \%files;
}
sub gate_input_identity {
    my ($repository,$state,$files)=@_;my @delta;
    for my $path (sort keys %$files) {
        die "candidate change outside language scope" unless $path=~m{^(src|library)/} && $path!~m{(?:^|/)\.\.?(?:/|$)|//|/$};
        my $after=defined($files->{$path})?sha256_hex(encode('UTF-8',$files->{$path})):undef;
        my $original=capture($repository,undef,'git','show',"$state->{parent}:$path");
        my $before=$original->{exit}?undef:sha256_hex($original->{stdout});
        next if !defined($before) && !defined($after);
        next if defined($before) && defined($after) && $before eq $after;
        push @delta,{path=>$path,sha256=>$after};
    }
    my $inputs={version=>1,source_parent=>$state->{parent},test_revision=>$state->{case}{revision},
        source_delta=>\@delta,gate=>['env','VELVALIA_GATE_JOBS=4','bash','tools/check.sh'],
        cache_policy=>'normal authenticated cache; shared infrastructure location does not bypass producer, runner, sealed artifact or closed-input validation'};
    return (sha256_hex($json->encode($inputs)),$inputs);
}
sub gate_inputs {
    my ($repository,$output,@cohorts)=@_;
    die "gate-inputs needs at least one cohort" unless @cohorts;
    my %groups;my @unsubmitted;my @unfinished;
    for my $cohort (@cohorts) {
        for my $path (sort glob("$cohort/*/state.json")) {
            my $s=load_json($path);(my $run=$path)=~s{/state\.json$}{};
            my $proposal={case=>$s->{case}{id},model=>$s->{model},mode=>$s->{mode},run=>$run};
            if (!exists($s->{wall_seconds})) {push @unfinished,$proposal;next;}
            my $candidate="$run/gate-01-files.json";
            if (!-f $candidate) {push @unsubmitted,$proposal;next;}
            my ($identity,$inputs)=gate_input_identity($repository,$s,load_json($candidate));
            $proposal->{candidate_snapshot_sha256}=sha256_hex(read_bytes($candidate));
            $proposal->{changed_source_files}=scalar(@{$inputs->{source_delta}});
            my $first=$s->{gates}[0]//{};
            $proposal->{checker_first}=$first->{checker_pass};
            $proposal->{explicit_checker_executed}=@{$s->{gates}}?JSON::PP::true:JSON::PP::false;
            $proposal->{full_repository_gate}=$s->{full_repository_gate};
            if (!exists $groups{$identity}) {
                $groups{$identity}={gate_inputs_sha256=>$identity,inputs=>$inputs,proposals=>[],
                    command=>[$^X,$script,'full-gate',$repository,$run,"$output.runs/$identity"]};
            }
            push @{$groups{$identity}{proposals}},$proposal;
        }
    }
    my @groups=map {$groups{$_}} sort keys %groups;
    my $plan={version=>1,created=>time,
        scope=>'exact candidate language sources plus historical test/seed/tools revision; no semantic or gate result is inferred from this identity',
        shared_store=>"$repository/target/stranger-history-store",key_policy=>'normal tools/store-key.sh, or an explicit external private key',
        groups=>\@groups,without_submitted_source=>\@unsubmitted,unfinished=>\@unfinished};
    save_json($output,$plan);
    my $proposals=0;for my $group (@groups) {$proposals+=@{$group->{proposals}};}
    print $json->encode({unique_gate_inputs=>scalar(@groups),proposals=>$proposals,
        without_submitted_source=>scalar(@unsubmitted),unfinished=>scalar(@unfinished),plan=>$output}),"\n";
}
sub full_gate {
    my ($repository,$run,$out,$gate_store,$gate_key)=@_;
    my $state=load_json("$run/state.json");
    my $files=recover_first_candidate($repository,$run,$state);
    my ($gate_inputs_sha256)=gate_input_identity($repository,$state,$files);
    die "full-gate output already exists" if -e $out;
    make_path($out);$out=abs_path($out);
    my $tree="$out/worktree";
    $gate_store//="$repository/target/stranger-history-store";
    make_path($gate_store);$gate_store=abs_path($gate_store);
    if (!defined $gate_key) {
        $gate_key=require_ok(capture($repository,undef,'sh','tools/store-key.sh'),'normal authenticated store key');
        chomp $gate_key;
    }
    $gate_key=abs_path($gate_key)//die "store-key path does not exist";
    die "persistent store must be outside the ephemeral gate worktree" if index($gate_store,"$tree/")==0 || $gate_store eq $tree;
    die "store key must be outside source and store grants" if index($gate_key,"$tree/")==0 || index($gate_key,"$gate_store/")==0;
    require_ok(capture($repository,undef,'git','worktree','add','--detach',$tree,$state->{case}{revision}),'create historical gate tree');
    require_ok(capture($tree,undef,'git','restore','--source',$state->{parent},'--worktree','--','src','library'),'restore pre-change language sources');
    for my $path (sort keys %$files) {
        die "candidate change outside language scope" unless $path=~m{^(src|library)/} && $path!~m{(?:^|/)\.\.?(?:/|$)|//|/$};
        my $file="$tree/$path";
        if (!defined $files->{$path}) {unlink $file or die "$file: $!" if -e $file;next;}
        my $parent=$file;$parent=~s{/[^/]+$}{};make_path($parent);
        die "candidate symlink refused" if -l $file;
        write_text($file,$files->{$path});
    }
    my $started=time;
    my $result=capture($tree,undef,'env','VELVALIA_GATE_JOBS=4',"VELVALIA_STORE=$gate_store","VELVALIA_STORE_KEY=$gate_key",'bash','tools/check.sh');
    my $evidence={version=>1,case=>$state->{case}{id},arm=>$state->{mode},candidate=>1,candidate_kind=>'first-explicit-gate-submission',
        trial_run=>$run,source_parent=>$state->{parent},test_revision=>$state->{case}{revision},gate_inputs_sha256=>$gate_inputs_sha256,
        candidate_snapshot_sha256=>sha256_hex(read_bytes("$run/gate-01-files.json")),
        started=>$started,seconds=>time-$started,exit=>$result->{exit},
        stdout=>$result->{stdout},stderr=>$result->{stderr},store_directory=>$gate_store,store_key_path=>$gate_key,
        compiler_policy=>'historical tools/check.sh bootstraps the saved candidate compiler and runs its own tests/fixed point/mutants; frozen trial executor is not used'};
    if (-f "$tree/target/velvalia") {$evidence->{candidate_compiler_sha256}=sha256_hex(read_bytes("$tree/target/velvalia"));}
    save_json("$out/gate.json",$evidence);
    $state->{full_repository_gate}=$result->{exit}?'failed':'passed';
    $state->{full_gate_evidence}="$out/gate.json";
    $state->{full_gate_seconds}=$evidence->{seconds};
    save_json("$run/state.json",$state);
    require_ok(capture($repository,undef,'git','worktree','remove','--force',$tree),'remove owned historical gate tree');
    print $json->encode({case=>$state->{case}{id},arm=>$state->{mode},candidate=>1,
        full_repository_gate=>$state->{full_repository_gate},seconds=>$evidence->{seconds},evidence=>"$out/gate.json"}),"\n";
}


# Execute a completed proposal population serially. Identical saved language
# inputs and historical test/tool/seed revisions share one explicitly linked
# result; no checker result is promoted into repository-gate evidence.
sub full_gates {
    my ($repository,$plan_path,$output,$gate_store,$gate_key)=@_;
    die "full-gates needs a plan and output directory" unless defined $output;
    my $plan_bytes=read_bytes($plan_path);
    my $plan=$json->decode($plan_bytes);
    die "invalid gate plan" unless ref($plan) eq 'HASH' && ($plan->{version}//0)==1
        && ref($plan->{groups}) eq 'ARRAY' && ref($plan->{unfinished}) eq 'ARRAY';
    die "gate plan contains unfinished agents" if @{$plan->{unfinished}};
    die "gate output is a symlink" if -l $output;
    make_path($output);$output=abs_path($output);
    open my $lock,'>>',"$output/lock" or die "gate lock: $!";
    flock($lock,2|4) or die "another gate population owns this output";
    my %seen;my @selected;
    for my $group (@{$plan->{groups}}) {
        my $identity=$group->{gate_inputs_sha256}//'';
        die "invalid or duplicate gate identity" unless $identity=~/^[0-9a-f]{64}$/ && !$seen{$identity}++;
        die "gate input declaration changed" unless ref($group->{inputs}) eq 'HASH'
            && sha256_hex($json->encode($group->{inputs})) eq $identity;
        die "gate group has no proposals" unless ref($group->{proposals}) eq 'ARRAY' && @{$group->{proposals}};
        for my $proposal (@{$group->{proposals}}) {
            my $run=abs_path($proposal->{run})//die "proposal directory missing";
            my $state=load_json("$run/state.json");
            die "proposal agent is unfinished" unless exists $state->{wall_seconds};
            my $snapshot=read_bytes("$run/gate-01-files.json");
            die "first candidate snapshot changed" unless sha256_hex($snapshot) eq $proposal->{candidate_snapshot_sha256};
            my ($actual)=gate_input_identity($repository,$state,$json->decode($snapshot));
            die "proposal no longer matches planned gate input" unless $actual eq $identity;
            die "proposal labels changed" unless $state->{case}{id}==$proposal->{case}
                && $state->{mode} eq $proposal->{mode} && $state->{model} eq $proposal->{model};
        }
        my $directory="$output/$identity";
        my $evidence;
        if (-e $directory) {
            die "incomplete gate output requires inspection: $directory"
                unless -d $directory && !-l $directory && -f "$directory/gate.json" && !-e "$directory/worktree";
            $evidence=load_json("$directory/gate.json");
            die "stored gate evidence does not match the exact input"
                unless ($evidence->{version}//0)==1 && ($evidence->{gate_inputs_sha256}//'') eq $identity
                && ($evidence->{source_parent}//'') eq $group->{inputs}{source_parent}
                && ($evidence->{test_revision}//'') eq $group->{inputs}{test_revision}
                && ($evidence->{candidate_kind}//'') eq 'first-explicit-gate-submission'
                && defined($evidence->{exit}) && $evidence->{exit}=~/^\d+$/ && $evidence->{exit}<=255
                && defined($evidence->{seconds}) && $evidence->{seconds}>=0
                && defined($evidence->{trial_run});
        }
        push @selected,[$group,$directory,$evidence];
    }
    my @results;my $new=0;my $reused=0;
    $|=1;
    my $summary="$output/summary-".sha256_hex($plan_bytes).".json";
    for my $selected (@selected) {
        if (-e "$output/pause") {
            save_json($summary,{version=>1,plan=>$plan_path,plan_sha256=>sha256_hex($plan_bytes),
                new_executions=>$new,reused_proofs=>$reused,complete=>JSON::PP::false,
                paused_between_gates=>JSON::PP::true,results=>\@results});
            print $json->encode({paused_between_gates=>JSON::PP::true,completed_groups=>scalar(@results),
                total_groups=>scalar(@selected),summary=>$summary}),"\n";
            return;
        }
        my ($group,$directory,$evidence)=@$selected;
        my $was_reused=defined($evidence);
        if (!$was_reused) {
            full_gate($repository,abs_path($group->{proposals}[0]{run}),$directory,$gate_store,$gate_key);
            $evidence=load_json("$directory/gate.json");$new++;
            die "executed gate input differs from plan" unless $evidence->{gate_inputs_sha256} eq $group->{gate_inputs_sha256};
        } else {$reused++;}
        my $outcome=$evidence->{exit}?'failed':'passed';
        my @proposals;
        for my $proposal (@{$group->{proposals}}) {
            my $run=abs_path($proposal->{run});my $state=load_json("$run/state.json");
            my ($identity)=gate_input_identity($repository,$state,load_json("$run/gate-01-files.json"));
            die "proposal changed before evidence association" unless $identity eq $group->{gate_inputs_sha256};
            my $shared=$run ne $evidence->{trial_run}?JSON::PP::true:JSON::PP::false;
            $state->{full_repository_gate}=$outcome;
            $state->{full_gate_evidence}="$directory/gate.json";
            $state->{full_gate_seconds}=$evidence->{seconds};
            $state->{full_gate_shared}=$shared;
            $state->{full_gate_executed_for}=$evidence->{trial_run};
            save_json("$run/state.json",$state);
            push @proposals,{run=>$run,case=>$state->{case}{id},mode=>$state->{mode},model=>$state->{model},shared=>$shared};
        }
        push @results,{gate_inputs_sha256=>$group->{gate_inputs_sha256},outcome=>$outcome,
            evidence=>"$directory/gate.json",evidence_sha256=>sha256_hex(read_bytes("$directory/gate.json")),
            gate_seconds=>$evidence->{seconds},reused_proof=>$was_reused?JSON::PP::true:JSON::PP::false,
            changed_source_files=>scalar(@{$group->{inputs}{source_delta}}),proposals=>\@proposals};
        save_json($summary,{version=>1,plan=>$plan_path,plan_sha256=>sha256_hex($plan_bytes),
            new_executions=>$new,reused_proofs=>$reused,complete=>@results==@selected?JSON::PP::true:JSON::PP::false,
            results=>\@results});
        print $json->encode({gate_inputs_sha256=>$group->{gate_inputs_sha256},outcome=>$outcome,
            completed_groups=>scalar(@results),total_groups=>scalar(@selected),summary=>$summary}),"\n";
    }
    if (!@selected) {
        save_json($summary,{version=>1,plan=>$plan_path,plan_sha256=>sha256_hex($plan_bytes),
            new_executions=>0,reused_proofs=>0,complete=>JSON::PP::true,results=>[]});
        print $json->encode({completed_groups=>0,total_groups=>0,summary=>$summary}),"\n";
    }
}

sub process_info {
    my ($pid)=@_;
    my $raw=eval {read_bytes("/proc/$pid/stat")};return unless defined $raw;
    return unless $raw =~ /^\d+ \((.*)\) (.*)$/s;
    my ($name,$rest)=($1,$2);my @parts=split / /,$rest;
    return {pid=>$pid,name=>$name,state=>$parts[0],start=>$parts[19]};
}
sub coordinator {
    my ($out)=@_;
    my @pids;
    if (-f "$out/coordinator.pid") {my $pid=read_bytes("$out/coordinator.pid");chomp $pid;push @pids,$pid if $pid=~/^\d+$/;}
    else {
        for my $path (glob('/proc/[0-9]*/cmdline')) {
            my $raw=eval {read_bytes($path)};next unless defined $raw;
            my @args=split /\0/,$raw;
            next unless grep {$_ eq $out} @args;
            next unless grep {$_ eq 'campaign'} @args;
            next unless grep {m{(?:^|/)compiler-stranger\.pl$}} @args;
            $path=~m{/proc/(\d+)/};push @pids,$1;
        }
    }
    die "expected one live campaign coordinator" unless @pids==1;
    my $raw=read_bytes("/proc/$pids[0]/cmdline");my @args=split /\0/,$raw;
    die "coordinator identity mismatch" unless grep {$_ eq $out} @args;
    write_bytes("$out/coordinator.pid","$pids[0]\n");
    return ($pids[0],\@args);
}
sub children {
    my ($pid)=@_;
    my $raw=eval {read_bytes("/proc/$pid/task/$pid/children")}//'';
    return grep {/^\d+$/} split /\s+/,$raw;
}
sub pause_campaign {
    my ($out)=@_;my ($pid,$args)=coordinator($out);
    write_bytes("$out/pause","requested ".time."\n");
    my %known;
    while (1) {
        my @children=children($pid);
        my @live=grep {my $p=process_info($_);$p && $p->{state} ne 'Z'} @children;
        my $busy=grep {my $p=process_info($_);$p && $p->{name} !~ /^(compiler|codex)$/} @live;
        if (!$busy) {
            kill 'STOP',$pid or die "stop coordinator: $!";
            @children=children($pid);
            $busy=grep {my $p=process_info($_);$p && $p->{state} ne 'Z' && $p->{name} !~ /^(compiler|codex)$/} @children;
            if (!$busy) {for my $child (@children) {$known{$child}=process_info($child);}last;}
            kill 'CONT',$pid or die "resume coordinator: $!";
        }
        sleep 0.1;
    }
    my $seconds=$args->[-2];
    while (1) {
        for my $parent (keys %known) {
            for my $child (children($parent)) {$known{$child}//=process_info($child);}
        }
        my @live=grep {my $p=process_info($_);$p && $known{$_} && $p->{start} eq $known{$_}{start} && $p->{state} ne 'Z'} keys %known;
        last unless @live;
        for my $child (@live) {
            next unless $known{$child}{name} eq 'codex';
            my @states=sort {(-M $a)<=> (-M $b)} glob("$out/*/state.json");
            my $s=@states?load_json($states[0]):{};
            if ($s->{started} && $seconds=~/^\d+$/ && time-$s->{started}>$seconds) {
                kill 'TERM',-$child;sleep 1;kill 'KILL',-$child;
                $s->{pause_timeout}=JSON::PP::true;$s->{finished}=time;
                save_json($states[0],$s);
            }
        }
        sleep 0.25;
    }
    # A CLI that exhausted its allowance may exit without a successful finish.
    # Persist the observed exit now, before the coordinator waits for resume.
    my $saw_agent=grep {$known{$_} && $known{$_}{name} eq 'codex'} keys %known;
    my @unfinished;
    for my $path (glob("$out/*/state.json")) {
        my $s=load_json($path);
        push @unfinished,[$path,$s] if $s->{started} && !exists($s->{wall_seconds}) && !$s->{finished}
            && ($saw_agent || exists($s->{agent_exit}));
    }
    die "more than one unfinished agent after drain" if @unfinished>1;
    if (@unfinished) {
        my ($path,$s)=@{$unfinished[0]};
        $s->{finished}=time;$s->{finish_observation}='pause observed drained agent exit';
        save_json($path,$s);
    }
    save_json("$out/pause-state.json",{coordinator=>$pid,paused=>JSON::PP::true,drained=>JSON::PP::true,at=>time});
    print $json->encode({paused=>JSON::PP::true,drained=>JSON::PP::true,flag=>"$out/pause",coordinator=>$pid}),"\n";
}
sub resume_campaign {
    my ($out)=@_;my ($pid)=coordinator($out);
    my $pause=load_json("$out/pause-state.json");
    die "campaign was not drained by pause" unless $pause->{paused} && $pause->{drained} && $pause->{coordinator}==$pid;
    my @setup;
    for my $path (glob("$out/*/state.json")) {
        my $s=load_json($path);
        push @setup,$path if $s->{setup_started} && !$s->{started} && !exists($s->{wall_seconds});
    }
    die "more than one unfinished setup after drain" if @setup>1;
    my $resumed=time;
    my $interval={stage=>@setup?'setup':'after-agent-or-between-cases',drained_at=>$pause->{at},
        resume_requested_at=>$resumed,seconds=>$resumed-$pause->{at},
        scope=>'idle coordinator interval after active children drained; raw historical timing is retained'};
    if (@setup) {
        (my $run=$setup[0])=~s{/state\.json$}{};
        $interval->{run}=$run;
        my $path="$run/coordinator-pauses.json";
        my $history=-f $path?load_json($path):[];
        push @$history,$interval;save_json($path,$history);
    }
    my $history_path="$out/pause-history.json";
    my $history=-f $history_path?load_json($history_path):[];
    push @$history,$interval;save_json($history_path,$history);
    unlink "$out/pause";
    kill 'CONT',$pid or die "resume coordinator: $!";
    save_json("$out/pause-state.json",{coordinator=>$pid,paused=>JSON::PP::false,at=>$resumed});
    print $json->encode({paused=>JSON::PP::false,coordinator=>$pid,idle_pause_seconds=>$interval->{seconds},stage=>$interval->{stage}}),"\n";
}

my $action=shift(@ARGV)//'help';
if ($action eq 'gate-inputs') {my ($repository,$output,@cohorts)=@ARGV;gate_inputs(abs_path($repository),$output,map {abs_path($_)} @cohorts);exit;}
if ($action eq 'full-gate') {full_gate(abs_path($ARGV[0]),abs_path($ARGV[1]),$ARGV[2],$ARGV[3],$ARGV[4]);exit;}
if ($action eq 'full-gates') {full_gates(abs_path($ARGV[0]),abs_path($ARGV[1]),$ARGV[2],$ARGV[3],$ARGV[4]);exit;}
if ($action eq 'recover-candidate') {my $s=load_json("$ARGV[1]/state.json");recover_first_candidate(abs_path($ARGV[0]),abs_path($ARGV[1]),$s);exit;}
if ($action eq 'pause') {pause_campaign(abs_path($ARGV[0]));exit;}
if ($action eq 'resume') {resume_campaign(abs_path($ARGV[0]));exit;}
if ($action eq 'serve') {serve($ARGV[0]);exit;}
if ($action eq 'probe') {
    my ($binary,$run,$model)=@ARGV;
    die "probe path exists" if -e $run;
    make_path("$run/agent","$run/source","$run/desired","$run/store","$run/logs");
    my $state={version=>1,case=>{id=>0,paths=>[],task=>'Read the compiler help once and then finish. Do not edit or run the gate.'},
        mode=>'commands',model=>$model,reasoning_effort=>'medium',binary=>abs_path($binary),calls=>0,payload_bytes=>0,response_bytes=>0,
        gates=>[],max_calls=>2,baseline=>{},started=>time,setup_seconds=>0,full_repository_gate=>'not-run'};
    save_json("$run/state.json",$state);
    print $json->encode(run_agent($run,$state,120)),"\n";exit;
}
if ($action eq 'report') {report(abs_path($ARGV[0]));exit;}
if ($action eq 'campaign') {
    my ($repository,$binary,$out,$model,$selection,$modes,$seconds,$calls,$replicate_seed)=@ARGV;
    die "usage: $0 campaign REPOSITORY BINARY OUTPUT MODEL CASES|all files,commands,hybrid SECONDS CALLS [REPLICATE_SEED]\n" unless defined $calls;
    die "replicate seed must be 64 lowercase hex digits" if defined($replicate_seed) && $replicate_seed!~/^[0-9a-f]{64}$/;
    die "hybrid requires a replicate seed" if grep {$_ eq 'hybrid'} split(/,/, $modes) and !defined $replicate_seed;
    $repository=abs_path($repository);$binary=abs_path($binary);
    die "missing binary" unless -x $binary;
    make_path($out);$out=abs_path($out);
    write_bytes("$out/coordinator.pid","$$\n");
    my $frozen="$out/compiler";
    if (!-e $frozen) {copy($binary,$frozen) or die $!;chmod 0755,$frozen;}
    die "compiler differs from frozen campaign" unless sha256_hex(read_bytes($binary)) eq sha256_hex(read_bytes($frozen));
    my %selected=map {$_=>1} split /,/,$selection;
    my $manifest=load_json("$root/bench/compiler-stranger-cases.json");
    my @cases=@{$manifest->{cases}};
    if (defined $replicate_seed) {
        @cases=sort {sha256_hex("$replicate_seed:$a->{id}") cmp sha256_hex("$replicate_seed:$b->{id}")} @cases;
    }
    CASE: for my $case (@cases) {
        next if $selection ne 'all' && !$selected{$case->{id}};
        my @modes=split /,/,$modes;
        if (defined $replicate_seed) {
            @modes=sort {sha256_hex("$replicate_seed:$case->{id}:$a") cmp sha256_hex("$replicate_seed:$case->{id}:$b")} @modes;
        }
        for my $mode (@modes) {
            last CASE if -e "$out/stop-after-current";
            while (-e "$out/pause") {last CASE if -e "$out/stop-after-current";sleep 0.25;}
            die "unknown arm" unless $mode eq 'files' || $mode eq 'commands' || $mode eq 'hybrid';
            my $run=sprintf("%s/%02d-%s",$out,$case->{id},$mode);
            die "infrastructure-failed prior attempt requires inspection: $run\n" if -f "$run/infrastructure-failure.json";
            if (-e "$run/state.json") {
                my $old=load_json("$run/state.json");
                die "replicate seed differs from prior run: $run" unless ($old->{replicate_seed}//'') eq ($replicate_seed//'');
                die "unfinished or infrastructure-failed prior run requires inspection: $run" unless exists($old->{wall_seconds}) && !$old->{setup_error};
                next;
            }
            die "existing run requires inspection: $run\n" if -e $run;
            my $s=eval {
                my $prepared=prepare($repository,$frozen,$run,$case,$mode,$model,$calls,$replicate_seed);
                die "trial setup failed: $prepared->{setup_error}\n" if $prepared->{setup_error};
                run_agent($run,$prepared,$seconds);
            };
            if ($@) {
                my $error=$@;
                # Keep diagnostics and the partial state, but do not expose a
                # state.json to the report/scorer or advance to another trial.
                my $failed=-f "$run/state.json"?load_json("$run/state.json"):{case=>$case,mode=>$mode};
                $failed->{infrastructure_error}=$error;$failed->{aborted_at}=time;
                make_path($run);
                save_json("$run/infrastructure-failure.json",$failed);
                if (-e "$run/state.json") {unlink "$run/state.json" or die "remove aborted trial state: $!";}
                die "campaign infrastructure failure (case $case->{id}, $mode): $error";
            }
            print $json->encode({case=>$case->{id},mode=>$mode,calls=>$s->{calls},reason=>$s->{reason}//'',wall_seconds=>$s->{wall_seconds}}),"\n";
            remove_tree("$run/source","$run/desired","$run/store");
            unlink "$run/key","$run/index-image","$run/request.json";
        }
    }
    report($out);exit;
}
die "usage: $0 campaign REPOSITORY BINARY OUTPUT MODEL CASES|all files,commands,hybrid SECONDS CALLS [REPLICATE_SEED]\n       $0 report OUTPUT\n       $0 pause|resume OUTPUT\n       $0 gate-inputs REPOSITORY OUTPUT COHORT...\n       $0 full-gate REPOSITORY RUN OUTPUT [STORE [KEY]]\n       $0 full-gates REPOSITORY PLAN OUTPUT [STORE [KEY]]\n       $0 recover-candidate REPOSITORY RUN\n";
