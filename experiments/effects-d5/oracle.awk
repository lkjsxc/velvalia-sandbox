# Independent event-history oracle. It reads observations, never program source/IR.
# A successful replay is finite execution evidence, not a universal source proof.
function fail(message) {
    print "E_D5_PROTOCOL line " NR ": " message > "/dev/stderr"
    failed = 1
    exit 1
}
function need(condition, message) { if (!condition) fail(message) }
function eq(a, b) { return ("x" a) == ("x" b) }
function identity(q, recipient, serial,    r) {
    need(eq(q, request), "wrong request identity")
    need(eq(recipient, "1") || (resources == 2 && eq(recipient, "2")), "wrong recipient identity")
    r = recipient + 0
    need(eq(serial, serials[r]), "wrong handle serial")
    return r
}
function ready_for_disposition(r) {
    need(!terminal, "disposition after terminal")
    need(state[r] == "pending", "disposition does not own pending handle")
}
BEGIN {
    if (profile == "delivery") { request = "701"; resources = 2; serials[1] = "11"; serials[2] = "22" }
    else if (profile == "race") { request = "702"; resources = 2; serials[1] = "21"; serials[2] = "22" }
    else if (profile == "generator") { request = "703"; resources = 1; serials[1] = "31" }
    else if (profile == "abort") { request = "704"; resources = 1; serials[1] = "41" }
    else if (profile == "suspension") { request = "705"; resources = 1; serials[1] = "51" }
    else if (profile == "cleanup") { request = "706"; resources = 1; serials[1] = "61" }
    else if (profile != "scalar" && profile != "callback") { fail("unknown oracle profile") }
    for (r = 1; r <= resources; r++) { state[r] = "uncreated"; acquired[r] = 0; dropped[r] = 0 }
}
{
    need(!ended, "event after end")
    if (profile == "scalar") {
        need(NR == 1 && eq($0, expected), "wrong scalar output")
        terminal = 1
        next
    }
    if (profile == "callback") {
        if (NR == 1) need(eq($0, "callback"), "missing callback effect")
        else if (NR == 2) { need(eq($0, "result 41 41"), "wrong callback results"); terminal = 1 }
        else fail("extra callback output")
        next
    }
    event = $1
    if (event == "new") {
        need(NF == 4 && !terminal && !cut, "malformed or late creation")
        r = identity($2, $3, $4)
        need(state[r] == "uncreated", "duplicate creation")
        state[r] = "pending"
    } else if (event == "acquire") {
        need(profile == "delivery" && NF == 4 && !terminal, "malformed acquisition")
        r = identity($2, $3, $4)
        need(state[r] == "pending" && acquired[r] == 0, "handle is not transferable")
        need((r == 1 && !cut) || (r == 2 && cut), "acquisition at wrong side of cut")
        state[r] = "held"
        acquired[r]++
    } else if (event == "cut") {
        need(profile == "delivery" && NF == 2 && eq($2, request), "malformed cut")
        need(!cut && !terminal && state[1] == "held" && state[2] == "pending", "wrong cancellation cut")
        cut = 1
    } else if (event == "rollback") {
        need(profile == "delivery" && NF == 4 && cut && !terminal, "malformed rollback")
        r = identity($2, $3, $4)
        need(r == 1 && state[r] == "held", "rollback did not consume recipient 1 handle")
        state[r] = "released"
        reason[r] = "rollback"
    } else if (event == "cancel-pending") {
        need(profile == "delivery" && NF == 4 && cut && !terminal, "malformed pending cancellation")
        r = identity($2, $3, $4)
        need(r == 2 && state[r] == "pending" && !acquired[r], "cancellation did not consume pending recipient 2 handle")
        state[r] = "released"
        reason[r] = "cancel-pending"
    } else if (event == "consume") {
        need(profile == "delivery" && NF == 4 && terminal && observed[1] && observed[2], "consumption before joint observation")
        need(outcome == "joined", "cancelled request consumed an uncompensated handle")
        r = identity($2, $3, $4)
        need(state[r] == "held", "consumption does not own recipient handle")
        state[r] = "released"
        reason[r] = "consume"
    } else if (event == "complete" || event == "cancel") {
        need((profile == "race" || profile == "generator" || profile == "suspension") && NF == 4, "unexpected disposition")
        r = identity($2, $3, $4)
        ready_for_disposition(r)
        if (profile == "generator") {
            if (event == "complete") need(yields == 3, "generator completed before its yields")
            else need(yields == 1, "generator cancelled at wrong yield")
        }
        state[r] = "released"
        reason[r] = event
    } else if (event == "drop") {
        need(NF == 4, "malformed destruction")
        r = identity($2, $3, $4)
        if (profile == "abort" || profile == "cleanup") need(state[r] == "pending" && !terminal, "wrong automatic cleanup")
        else need(state[r] == "released", "destruction without terminal disposition")
        need(dropped[r] == 0, "duplicate destruction")
        state[r] = "dead"
        dropped[r]++
    } else if (event == "terminal") {
        need(profile == "delivery" && NF == 3 && eq($2, request) && cut && !terminal, "malformed terminal")
        outcome = $3
        need(eq(outcome, expected), "wrong caller terminal result")
        if (outcome == "joined") {
            need(state[1] == "held" && state[2] == "held" && acquired[1] == 1 && acquired[2] == 1,
                "joined result disagrees with recipient handles")
            need(reason[1] == "" && reason[2] == "", "joined result has cancellation disposition")
        } else if (outcome == "cancelled") {
            need(state[1] == "dead" && state[2] == "dead" && acquired[1] == 1 && acquired[2] == 0 &&
                reason[1] == "rollback" && reason[2] == "cancel-pending",
                "cancelled result disagrees with rollback, recipient handles or cleanup")
        } else fail("unknown terminal result")
        terminal = 1
        snapshot[1] = state[1]
        snapshot[2] = state[2]
    } else if (event == "held") {
        need(profile == "delivery" && NF == 6 && terminal && eq($2, request), "malformed held observation")
        need(eq($3, "1") || eq($3, "2"), "wrong observed recipient")
        r = $3 + 0
        need(!observed[r], "duplicate recipient observation")
        if (snapshot[r] == "held") {
            need(identity($4, $5, $6) == r, "observed handle belongs to another recipient")
        } else need(eq($4, "0") && eq($5, "0") && eq($6, "0"), "cancelled recipient still holds a handle")
        observed[r] = 1
    } else if (event == "end") {
        need(profile == "delivery" && NF == 2 && eq($2, request) && terminal && observed[1] && observed[2], "incomplete joint observation")
        need(state[1] == "dead" && state[2] == "dead", "end has a live handle")
        ended = 1
    } else if (event == "race") {
        need(profile == "race" && NF == 4 && eq($2, request) && !terminal, "malformed race result")
        need(eq($3, expected) && eq($4, "0"), "race returned with wrong winner or pending loser")
        need(state[1] == "dead" && state[2] == "dead", "race returned before loser cleanup")
        winner = expected == "work" ? 1 : 2
        loser = 3 - winner
        need(reason[winner] == "complete" && reason[loser] == "cancel", "wrong race disposition")
        terminal = 1
        ended = 1
    } else if (event == "yield") {
        need(profile == "generator" && NF == 3 && eq($2, request) && !terminal && state[1] == "pending", "yield without live frame")
        yields++
        need(yields <= 3 && eq($3, "" yields), "wrong yielded value/order")
        total += $3
    } else if (event == "generator") {
        need(profile == "generator" && NF == 3 && eq($2, request) && !terminal && state[1] == "dead", "generator finished before cleanup")
        need(eq($3, expected), "wrong generator result")
        if (expected == "6") need(yields == 3 && total == 6 && reason[1] == "complete", "wrong completed generator history")
        else need(expected == "cancelled" && yields == 1 && reason[1] == "cancel", "wrong cancelled generator history")
        terminal = 1
        ended = 1
    } else if (event == "abort") {
        need(profile == "abort" && NF == 3 && eq($2, request) && eq($3, "timeout") && !terminal, "wrong abort result")
        need(state[1] == "dead", "abort returned before cleanup")
        terminal = 1
        ended = 1
    } else if (event == "cleanup") {
        need(profile == "cleanup" && NF == 2 && eq($2, request) && !terminal && state[1] == "dead", "callback drop effect missing")
        terminal = 1
        ended = 1
    } else if (event == "suspended") {
        need(profile == "suspension" && NF == 3 && eq($2, request) && eq($3, "cancelled") && !terminal, "wrong suspension result")
        need(state[1] == "dead" && reason[1] == "cancel", "abandonment omitted cancellation")
        terminal = 1
        ended = 1
    } else fail("unknown event")
}
END {
    if (failed) exit 1
    need(terminal, "missing terminal result")
    if (profile != "scalar" && profile != "callback") {
        need(ended, "missing end")
        for (r = 1; r <= resources; r++) need(dropped[r] == 1 && state[r] == "dead", "handle not destroyed exactly once")
    }
}
