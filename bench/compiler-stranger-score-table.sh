#!/usr/bin/env bash
# Render recorded outcomes without executing or rerunning any proposal.
set -euo pipefail
out=$(realpath "$1")
while IFS=$'\t' read -r id label checker exact key bytes trial; do
    behavioral=U
    if [[ $key = none ]]; then behavioral=N
    elif grep -q "^$id"$'\t' "$out/covered.tsv"; then
        if [[ $key = parent ]]; then
            result="$out/controls/$id-parent/result.json"
        else result="$out/candidates/$id-$key/result.json"; fi
        if [[ -f $result ]]; then
            case $(jq -r .result "$result") in pass) behavioral=P;; fail) behavioral=F;; *) behavioral=U;; esac
        fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$label" "$behavioral" "$checker" "$exact" "$bytes"
done < "$out/trials.tsv" > "$out/scores.tsv"
awk -F '\t' '
{
    if (!known[$2]++) {label[++n]=$2}
    if (seen[$1,$2]++) {print "duplicate case/arm " $1 "/" $2 > "/dev/stderr";bad=1}
    cell[$1,$2]=$3 "/" $4 "/" $5
    total[$2]++; if($3=="P") bp[$2]++; if($4=="P") cp[$2]++; if($5=="P") ep[$2]++;
    if($3=="P" || $3=="F") scored[$2]++
    bytes[$2]+=$6
}
END {
    if(bad) exit 1
    printf "| Case";for(i=1;i<=n;i++)printf " | %s",label[i]; print " |"
    printf "| ---";for(i=1;i<=n;i++)printf " | ---"; print " |"
    for(c=1;c<=20;c++){printf "| %02d",c;for(i=1;i<=n;i++)printf " | %s", (cell[c,label[i]]=="" ? "—" : cell[c,label[i]]); print " |"}
    printf "| **Passes / trials**";for(i=1;i<=n;i++){l=label[i];printf " | %d/%d/%d (%d)",bp[l],cp[l],ep[l],total[l]};print " |"
    printf "| Behavior scored";for(i=1;i<=n;i++){l=label[i];printf " | %d/%d",scored[l],total[l]};print " |"
    printf "| Payload bytes / behavior pass";for(i=1;i<=n;i++){l=label[i];if(bp[l])printf " | %d / %d",bytes[l],bp[l];else printf " | %d / 0",bytes[l]};print " |"
}' "$out/scores.tsv" > "$out/table.md"
cat "$out/table.md"
