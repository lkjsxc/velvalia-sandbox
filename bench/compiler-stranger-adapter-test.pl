#!/usr/bin/env perl
# Adapter/accounting regressions only; no model or compiler is invoked.
use strict;
use warnings;
use JSON::PP;
use Encode qw(encode decode);
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Copy qw(copy);
use Cwd qw(abs_path);
use FindBin;
use IPC::Open3;
use Symbol qw(gensym);
use Time::HiRes qw(time sleep);
use POSIX qw(WNOHANG);

my $json=JSON::PP->new->canonical->utf8;
my $text_json=JSON::PP->new->canonical;
my $harness=abs_path("$FindBin::Bin/compiler-stranger.pl");
my $fixture=tempdir('velvalia-stranger-adapter.XXXXXX',TMPDIR=>1,CLEANUP=>1);
sub bytes {open my $f,'<:raw',$_[0] or die $!;local $/;return <$f>;}
sub write_bytes {open my $f,'>:raw',$_[0] or die $!;print $f $_[1];close $f or die $!;}
sub put {write_bytes($_[0],$json->encode($_[1])."\n");}
sub get {return $json->decode(bytes($_[0]));}
sub run {
    my ($input,@argv)=@_;my ($in,$out);my $err=gensym;
    my $pid=open3($in,$out,$err,@argv);binmode $in;binmode $out;binmode $err;
    print $in $input;close $in;
    local $/;my $stdout=<$out>//'';my $stderr=<$err>//'';
    close $out;close $err;waitpid($pid,0);
    die "child failed: $stderr" if $?;
    return $stdout;
}
sub require_true {die "$_[1]\n" unless $_[0];}
my $run="$fixture/utf8";
make_path("$run/source/src","$run/logs");
put("$run/state.json",{mode=>'files',calls=>0,max_calls=>2,payload_bytes=>0,response_bytes=>0,gates=>[],baseline=>{}});
my $sample=pack('U*',0x3c0,0x1f642)."\n";
write_bytes("$run/source/src/main.vva",encode('UTF-8',$sample));
my @requests=(
    {jsonrpc=>'2.0',id=>1,method=>'tools/call',params=>{name=>'read',arguments=>{path=>'src/main.vva'}}},
    {jsonrpc=>'2.0',id=>2,method=>'tools/call',params=>{name=>'write',arguments=>{path=>'src/main.vva',text=>$sample}}},
    {jsonrpc=>'2.0',id=>3,method=>'tools/call',params=>{name=>'gate',arguments=>{}}},
);
my $wire=run(join('',map {$json->encode($_)."\n"} @requests),$^X,$harness,'serve',$run);
my @replies=map {$json->decode($_)} grep {length} split /\n/,$wire;
require_true(@replies==3,'response count');
my $read=$text_json->decode($replies[0]{result}{content}[0]{text});
my $write=$text_json->decode($replies[1]{result}{content}[0]{text});
require_true($read->{text} eq $sample,'non-ASCII source changed in MCP transit');
require_true($write->{written_bytes}==length(encode('UTF-8',$sample)),'written byte count');
require_true($replies[2]{result}{isError},'exhausted gate must remain refused');
require_true($text_json->decode($replies[2]{result}{content}[0]{text})->{error}=~/allowance exhausted/,'gate refusal reason');
require_true(get("$run/gate-01-files.json")->{'src/main.vva'} eq $sample,'first attempted gate candidate lost after budget refusal');
for my $i (0..2) {
    my $record=get(sprintf("$run/logs/tool-%03d.json",$i+1));
    require_true($record->{payload_bytes}==length(encode('UTF-8',$replies[$i]{result}{content}[0]{text})),'payload byte count');
    require_true($record->{response_bytes}==length($json->encode($replies[$i]{result})),'MCP result byte count');
    require_true($record->{adapter_sha256}=~/^[0-9a-f]{64}$/,'adapter identity missing');
}

# A hybrid trial exposes both tool sets against one source tree. The fixed
# build-index route is the only new compiler command and has no free selectors.
my $fake="$fixture/compiler";
write_bytes($fake,<<'FAKE');
#!/bin/sh
if [ "$1" = --help ]; then printf 'fake help\n'; exit 0; fi
if [ "$1" = build ] && [ "$2" = src/main.vva ]; then
    for arg do if [ "$arg" = --index ]; then printf 'VELVALIA_SNAPSHOT %064d\n' 0; exit 0; fi; done
fi
exit 7
FAKE
chmod 0755,$fake;
for my $mode ('files','commands','hybrid') {
    my $trial="$fixture/access-$mode";
    make_path("$trial/source/src","$trial/logs");
    write_bytes("$trial/source/src/main.vva","original");
    put("$trial/state.json",{mode=>$mode,binary=>$fake,calls=>0,max_calls=>10,payload_bytes=>0,response_bytes=>0,gates=>[],baseline=>{}});
    my @calls=(
        ['list',{}],
        ['replace',{path=>'src/main.vva',old=>'original',new=>'changed'}],
        ['read',{path=>'src/main.vva'}],
        ['compiler',{argv=>['--help']}],
        ['compiler',{argv=>['build','--index']}],
        ['compiler',{argv=>['build','--index','--source-dir','/elsewhere']}],
        ['write',{path=>'tests/hidden.vva',text=>'bad'}],
    );
    my @rpc=({jsonrpc=>'2.0',id=>0,method=>'tools/list'});
    for my $i (0..$#calls) {
        push @rpc,{jsonrpc=>'2.0',id=>$i+1,method=>'tools/call',params=>{name=>$calls[$i][0],arguments=>$calls[$i][1]}};
    }
    my @reply=map {$json->decode($_)->{result}} split /\n/,run(join('',map {$json->encode($_)."\n"} @rpc),$^X,$harness,'serve',$trial);
    my %tools=map {$_->{name}=>1} @{$reply[0]{tools}};
    require_true(!!$tools{read}==($mode ne 'commands') && !!$tools{compiler}==($mode ne 'files'),'arm tool definitions');
    for my $i (1..3) {require_true(!!$reply[$i]{isError}==($mode eq 'commands'),'file access policy');}
    require_true(!!$reply[4]{isError}==($mode eq 'files'),'compiler access policy');
    require_true(!!$reply[5]{isError}==($mode ne 'hybrid'),'index refresh access policy');
    require_true($reply[6]{isError} && $reply[7]{isError},'scope escaped through compiler or files');
    require_true(bytes("$trial/source/src/main.vva") eq ($mode eq 'commands'?'original':'changed'),'arm source mutation');
    require_true(get("$trial/state.json")->{calls}==7,'hybrid calls share one allowance');
}

# Successful help must not become successful edit acceptance in the report.
my $cohort="$fixture/report";my $arm="$cohort/01-commands";
make_path("$arm/logs");
put("$arm/state.json",{case=>{id=>1},mode=>'commands',model=>'synthetic-adapter-test',
    calls=>5,max_calls=>3,gates=>[],wall_seconds=>1,setup_seconds=>2,payload_bytes=>0,response_bytes=>0,
    timed_out=>JSON::PP::false,pause_timeout=>JSON::PP::true,full_repository_gate=>'not-run'});
my @events=(
    {number=>1,tool=>'compiler',arguments=>{argv=>['edit','--help']},result=>{exit=>0,stdout=>'help'}},
    {number=>2,tool=>'compiler',arguments=>{argv=>['edit'],request=>'{}'},result=>{exit=>1,stderr=>'E_EDIT_VERSION expected version 1'}},
    {number=>3,tool=>'compiler',arguments=>{argv=>['edit','--dry-run'],request=>'{"version":1,"operations":[{"op":"replace-body","id":"f","source":"{ 1 }"}]}'},result=>{exit=>0}},
    {number=>4,tool=>'gate',arguments=>{},result=>{error=>'experiment tool-call allowance exhausted (3)'}},
    {number=>5,tool=>'finish',arguments=>{reason=>'Could not complete the task.'},result=>{error=>'experiment tool-call allowance exhausted (3)'}},
);
for my $event (@events) {put(sprintf("$arm/logs/tool-%03d.json",$event->{number}),$event);}
put("$arm/gate-01-files.json",{});
put("$arm/coordinator-pauses.json",[{stage=>'setup',seconds=>0.25}]);
my $rows=$json->decode(run('',$^X,$harness,'report',$cohort));
my $metrics=$rows->[0]{edit_metrics};
require_true($metrics->{first_edit_invocation}{kind} eq 'help' && $metrics->{first_edit_invocation}{exit}==0,'help attribution');
require_true($metrics->{first_edit_request}{exit}==1 && $metrics->{first_edit_request}{diagnostic} eq 'E_EDIT_VERSION','request attribution');
require_true($metrics->{edit_request_count}==2 && $metrics->{requests_before_first_gate}==2,'request counts');
require_true($metrics->{gate_invocation_count}==1 && !$rows->[0]{gate_called},'refused gate attribution');
require_true($rows->[0]{timed_out},'pause timeout lost from report');
require_true($rows->[0]{setup_seconds}==2 && $rows->[0]{setup_pause_seconds}==0.25 && $rows->[0]{setup_active_seconds}==1.75,'raw setup and idle pause were conflated');
require_true(!defined($rows->[0]{preparation_active_seconds}),'missing complete preparation became a measured value');
my $submission=$rows->[0]{submission};
require_true($submission->{first_proposal}{empty} && !@{$submission->{first_proposal}{paths}},'unchanged submission became an implementation');
require_true(@{$submission->{allowance_refusals}}==2,'allowance refusals missing');
require_true(!$submission->{last_finish_request}{accepted} && $submission->{last_finish_request}{reason} eq 'Could not complete the task.','refused finish explanation lost');

# Pause synthetic coordinators during an agent and an index setup. No real
# compiler, agent or campaign is signalled. Preserve agent exit time and record
# setup idle time separately before the coordinator resumes.
my $coordinator_code=<<'COORDINATOR';
use strict;use warnings;use Time::HiRes qw(time);
my ($out,$child)=@ARGV;
open my $pid,'>',"$out/coordinator.pid" or die $!;print $pid "$$\n";close $pid;
my $p=fork();die $! unless defined $p;if (!$p) {exec $child,'0.8';die $!;}
open my $ready,'>',"$out/ready" or die $!;print $ready "$p\n";close $ready;
waitpid($p,0);
open my $done,'>',"$out/resumed" or die $!;print $done time;close $done;
COORDINATOR
my $own_coordinator;
END {
    if ($own_coordinator && waitpid($own_coordinator,WNOHANG)==0) {
        kill 'CONT',$own_coordinator;kill 'TERM',$own_coordinator;waitpid($own_coordinator,0);
    }
}
for my $stage ('agent','setup') {
    my $pause_cohort="$fixture/pause-$stage";my $pause_arm="$pause_cohort/01-files";
    make_path($pause_arm);
    put("$pause_arm/state.json",$stage eq 'agent'?{started=>time,calls=>1}:{setup_started=>time,calls=>0});
    my $child="$fixture/".($stage eq 'agent'?'codex':'compiler');
    copy('/bin/sleep',$child) or die $!;chmod 0755,$child;
    my ($coordinator_in,$coordinator_out);my $coordinator_err=gensym;
    my $coordinator_pid=open3($coordinator_in,$coordinator_out,$coordinator_err,
        $^X,'-e',$coordinator_code,$pause_cohort,$child,10,24);
    close $coordinator_in;$own_coordinator=$coordinator_pid;
    my $deadline=time+5;
    while (!-f "$pause_cohort/ready") {die "synthetic coordinator not ready" if time>$deadline;sleep 0.01;}
    my $paused=$json->decode(run('',$^X,$harness,'pause',$pause_cohort));
    require_true($paused->{drained},'pause did not drain');
    my $paused_state=get("$pause_arm/state.json");
    my $observed=$paused_state->{finished};
    if ($stage eq 'agent') {require_true($observed && $paused_state->{finish_observation},'drained exit timestamp missing');}
    else {require_true(!defined($observed),'setup was mistaken for a finished agent');}
    sleep 0.1;
    run('',$^X,$harness,'resume',$pause_cohort);
    waitpid($coordinator_pid,0);$own_coordinator=undef;
    require_true(!$?,'synthetic coordinator failed');
    if ($stage eq 'agent') {
        require_true(get("$pause_arm/state.json")->{finished}==$observed,'resume changed observed finish time');
        require_true(bytes("$pause_cohort/resumed")>$observed,'finish was timestamped at resume');
    } else {
        my $intervals=get("$pause_arm/coordinator-pauses.json");
        require_true(@$intervals==1 && $intervals->[0]{stage} eq 'setup' && $intervals->[0]{seconds}>=0.09,'setup idle interval missing');
        require_true(!get("$pause_arm/state.json")->{started},'resume invented an agent start');
    }
    close $coordinator_out;close $coordinator_err;
}
# Campaign startup/transport failures are not experiment trials. Use a small
# disposable Git history and a PATH that cannot fall through to a real agent.
my $history="$fixture/history";
my $driver="$fixture/driver/bench";
my $bin="$fixture/bin";
make_path($driver,$bin,map {"$history/$_"} qw(src library tools tests));
copy($harness,"$driver/compiler-stranger.pl") or die $!;
my $driver_harness="$driver/compiler-stranger.pl";
run('','git','init','-q',$history);
for my $name (qw(src library tools tests)) {write_bytes("$history/$name/item.vva","parent\n");}
run('','git','-C',$history,'add','.');
run('','git','-C',$history,'-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','-qm','parent');
write_bytes("$history/src/item.vva","target\n");
run('','git','-C',$history,'-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','-qam','target');
my $revision=run('','git','-C',$history,'rev-parse','HEAD');chomp $revision;
put("$driver/compiler-stranger-cases.json",{cases=>[map {{id=>$_,revision=>$revision,paths=>['src/item.vva'],task=>'fixture'}} (1,2)]});
for my $name (qw(git tar perl)) {
    my ($path)=grep {-x $_ && -f $_} map {"$_/$name"} split /:/,$ENV{PATH};
    die "missing fixture dependency $name" unless defined $path;
    symlink(abs_path($path),"$bin/$name") or die $!;
}
my $agent="$bin/codex";
my $fixture_compiler="$fixture/campaign-compiler";
write_bytes($fixture_compiler,"#!/bin/sh\nexit 7\n");
chmod 0755,$fixture_compiler or die $!;
sub campaign_fixture {
    my ($label,$program,$executable,$selection,$mode,$seconds)=@_;
    write_bytes($agent,$program);chmod($executable?0755:0644,$agent) or die $!;
    my $output="$fixture/campaign-$label";
    local $ENV{PATH}=$bin;
    my ($in,$out);my $err=gensym;
    my $pid=open3($in,$out,$err,$^X,$driver_harness,'campaign',$history,$fixture_compiler,$output,
        'synthetic',$selection,$mode,$seconds,2);
    close $in;
    local $/;my $stdout=<$out>//'';my $stderr=<$err>//'';
    close $out;close $err;waitpid($pid,0);
    return ($output,$?,$stderr,$stdout);
}
my $adapter_agent=<<'AGENT';
#!/bin/sh
while [ "$#" -gt 1 ]; do
    if [ "$1" = --cd ]; then run=${2%/agent}; break; fi
    shift
done
/bin/chmod 0644 "$run/../compiler"
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"gate","arguments":{}}}' |
    perl "$FIXTURE_HARNESS" serve "$run" >/dev/null
exec /bin/sleep 30
AGENT
local $ENV{FIXTURE_HARNESS}=$driver_harness;
for my $scenario (
    ['adapter-exec',$adapter_agent,1,'files','compiler launch/capture'],
    ['transport',"#!/bin/sh\nprintf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"mcp_tool_call\",\"server\":\"stranger\",\"error\":{\"message\":\"transport closed\"}}}' '{\"type\":\"turn.completed\"}'\n",1,'files','MCP transport failed'],
    ['noexec',"#!/bin/sh\nexit 0\n",0,'files','agent launch/exec'],
    ['failed-exit',"#!/bin/sh\nexit 9\n",1,'files','process failure'],
    ['failed-turn',"#!/bin/sh\nprintf '%s\\n' '{\"type\":\"turn.failed\"}'\n",1,'files','failed turn'],
    ['no-turn',"#!/bin/sh\nexit 0\n",1,'files','without a completed turn'],
    ['startup',"#!/bin/sh\nprintf '%s\\n' 'MCP startup incomplete' >&2\nprintf '%s\\n' '{\"type\":\"turn.completed\"}'\n",1,'files','MCP approval or startup'],
    ['setup',"#!/bin/sh\nexit 0\n",1,'commands','trial setup failed'],
) {
    my ($label,$program,$executable,$mode,$message)=@$scenario;
    my ($output,$status,$stderr)=campaign_fixture($label,$program,$executable,'1,2',$mode,5);
    my $trial="$output/01-$mode";
    require_true($status && $stderr =~ /campaign infrastructure failure.*\Q$message\E/,'campaign did not stop: '.$label);
    require_true(-f "$trial/infrastructure-failure.json" && !-e "$trial/state.json" &&
        !-e "$output/02-$mode" && !-e "$output/results.json",'infrastructure attempt became a trial: '.$label);
    my $receipt=get("$trial/infrastructure-failure.json");
    require_true($receipt->{case}{id}==1 && $receipt->{infrastructure_error}=~/\Q$message\E/,'failure receipt lost: '.$label);
    require_true(!@{$json->decode(run('',$^X,$driver_harness,'report',$output))},'explicit report counted infrastructure attempt');
}
my ($completed,$completed_status)=campaign_fixture('normal',"#!/bin/sh\nprintf '%s\\n' '{\"type\":\"turn.completed\"}'\n",1,'1','files',5);
require_true(!$completed_status && @{get("$completed/results.json")}==1 &&
    !get("$completed/01-files/state.json")->{timed_out},'completed turn without submission became infrastructure failure');
my ($limited,$limited_status)=campaign_fixture('allowance',"#!/bin/sh\nexec /bin/sleep 30\n",1,'1','files',0.5);
require_true(!$limited_status && @{get("$limited/results.json")}==1 &&
    get("$limited/01-files/state.json")->{timed_out},'intentional timeout became infrastructure failure');
print "ok stranger adapter: UTF-8 bytes, request/help attribution, budget-refused candidate, drained wall clock, setup idle, timeout report and campaign infrastructure fail-fast\n";
