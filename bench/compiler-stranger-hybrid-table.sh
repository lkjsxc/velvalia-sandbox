#!/usr/bin/env bash
# Report all 84 planned trials, without treating missing runs as failures.
# OUT is an output of compiler-stranger-score.sh --explicit-only. Its labels
# must be files-1..3 and hybrid-1..3, assigned using the mode filter.
set -euo pipefail
out=$(realpath "$1")
declare -A trial_state
while IFS=$'\t' read -r id label checker exact key bytes trial; do
    [[ $label =~ ^(files|hybrid)-[123]$ ]]
    [[ -z ${trial_state[$id/$label]+exists} ]]
    trial_state[$id/$label]="$trial/state.json"
done < "$out/trials.tsv"
while IFS=$'\t' read -r id label behavior checker exact bytes; do
    state=${trial_state[$id/$label]}
    # The scorer records absence of a first snapshot as N. Distinguish
    # infrastructure refusals and incomplete attempts in the comparison.
    completed=$(jq -r 'has("wall_seconds")' "$state")
    if [[ $completed = false ]]; then
        printf '%s\t%s\tU\t-\t-\t-\t-\t0\n' "$id" "$label"
        continue
    fi
    wall=$(jq -r 'if .setup_error != null then "-" else .wall_seconds end' "$state")
    if [[ $(jq -r '(.setup_error != null) or ((.outside_tool_calls // 0) > 0)' "$state") = true ]]; then
        behavior=U
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t1\n' "$id" "$label" "$behavior" "$checker" "$exact" "$bytes" "$wall"
done < "$out/scores.tsv" > "$out/hybrid-rows.tsv"
awk -F '\t' '
BEGIN {
    split("1 2 3 5 7 8 9 10 13 14 15 16 18 19",cases," ")
    for (i=1;i<=3;i++) {labels[2*i-1]="files-" i; labels[2*i]="hybrid-" i}
    for (i in cases) eligible[cases[i]]=1
}
{
    if (!eligible[$1] || seen[$1,$2]++) {bad=1;next}
    completed[$2]+=$8
    c[$1,$2]=$3 "/" $4 "/" $5 "; " $6 "; " ($7=="-"?"—":sprintf("%.3f",$7))
    if ($3=="P") p[$2]++; else if($3=="F") f[$2]++; else if($3=="N") n[$2]++; else if($3=="U") u[$2]++; else bad=1
    if ($6!="-") b[$2]+=$6
}
END {
    if (bad) exit 1
    printf "| Case"; for (j=1;j<=6;j++) printf " | %s",labels[j]; print " |"
    printf "| ---"; for (j=1;j<=6;j++) printf " | ---"; print " |"
    for (i=1;i<=14;i++) {
        id=cases[i]; printf "| %02d%s",id,(id==8 || id==9?" †":"")
        for (j=1;j<=6;j++) {l=labels[j]; if (!seen[id,l]) {u[l]++; c[id,l]="U/-/-; —; —"}; printf " | %s",c[id,l]}
        print " |"
    }
    printf "| **Behavior P/F/U/N**"; for(j=1;j<=6;j++){l=labels[j];printf " | %d/%d/%d/%d",p[l],f[l],u[l],n[l]};print " |"
    printf "| **Completed / planned**"; for(j=1;j<=6;j++)printf " | %d/14",completed[labels[j]];print " |"
    printf "| **Recorded bytes / pass**";for(j=1;j<=6;j++){l=labels[j];if(p[l])printf " | %.2f",b[l]/p[l];else printf " | undefined (%d passes)",p[l]};print " |"
    for(i=1;i<=3;i++){
        a="files-" i; h="hybrid-" i
        # Zero successes give no finite bytes-per-success ratio; a positive
        # success count is strictly better than that unbounded cost.
        if(completed[a]==14 && completed[h]==14){
            complete_replicates++
            if(p[h]>p[a] && (!p[a] || b[h]*p[a]<b[a]*p[h])) wins++
        }
        fp+=p[a];ff+=f[a];fu+=u[a];fn+=n[a];fb+=b[a];fc+=completed[a]
        hp+=p[h];hf+=f[h];hu+=u[h];hn+=n[h];hb+=b[h];hc+=completed[h]
    }
    print ""
    print "| Arm | Behavioral passes / planned | Behavioral failures | Unavailable | No first submission | Completed | Recorded bytes / behavioral pass |"
    print "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"
    printf "| Files | %d/42 | %d | %d | %d | %d/42 | %s |\n",fp,ff,fu,fn,fc,(fp?sprintf("%.2f",fb/fp):"undefined")
    printf "| Hybrid | %d/42 | %d | %d | %d | %d/42 | %s |\n",hp,hf,hu,hn,hc,(hp?sprintf("%.2f",hb/hp):"undefined")
    print ""
    printf "hybrid beats files on behavioral passes at lower bytes per pass in at least 2 of 3 replicates: %s (%d/3 complete replicates, %d observed wins).\n",(complete_replicates!=3?"unavailable":wins>=2?"yes":"no"),complete_replicates,wins
}' "$out/hybrid-rows.tsv" > "$out/hybrid-table.md"
cat "$out/hybrid-table.md"
