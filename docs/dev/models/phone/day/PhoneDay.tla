---------------------------- MODULE PhoneDay ----------------------------
(* ONE phone from the talk to the next game: the ready and vote lanes of    *)
(* the Outbox, /me/ and /me/table/, the results, play again.                *)
(* Modelled from protocol_two_game.dart (_submit, _send, _next, refresh,    *)
(* _accept, _armHealing, _loadOutcome, apply), outbox.dart, table_screen.   *)
(* dart (tableScreen), screen_table.dart (screenFor), where_am_i_provider.  *)
(* Game 1: 0 talk, 1 vote, 2 results; then play again (table waiting) and   *)
(* game 2 dealt (its first stage only: "night").                            *)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS MaxFaults, MaxTaps, FIX_HEAL,
          HOST_MOVES_ON, \* the host eventually plays again and deals (else the table may stay at the results)
          FIX_ASKED, \* a ready or a vote carries the time of its tap (`asked`) and the server answers
                    \* 409 stale_request to one older than the newest it applied for that lane (#16)
          RESEND, \* a tap without an answer goes again by itself, while the older copy may still
                  \* arrive; a queued tap takes the place of one that hangs; a read that shows the
                  \* tap stored ends it (TapSending)
          UNTIMED, \* no clock ends the talk or the vote: only this player's Ready and given vote
          MOVES, \* a given vote is moved to the other name (without a pick before it)
          FIX_NOTE, \* the server keeps the tap time of a given vote that repeats the stored one
          FIX_ASKLESS, \* branch ask-less: a stage change carries this phone's own view (`me`, sent
                    \* before the table's event, the results with it at the end): applied when its
                    \* stage is later, nothing read; the event reads /me/ only when the phone is
                    \* behind it. A taken ready or lock's answer is put on the held /me/. An event
                    \* is lost only with the socket (a drop), which comes back and reads /me/ and
                    \* /me/table/; the slow table poll runs only while it is down.
          ZOMBIE, \* the socket can die without closing (a phone that slept, a network changed
                  \* under it): it looks up, delivers nothing, and the poll stays off
          FIX_BEAT, \* the server's beat: every socket hears a frame each heartbeat; one silent
                   \* for 2.5 beats is dropped by the phone (and opened again, as any drop)
          LOSE, \* a frame lost on a socket that stays alive (a full or expired channel queue):
                \* the beat proves the link, not delivery
          FIX_TOLD, \* a socket's opening says the stage its phone is at (`at=`): one behind is sent
                   \* its own view on it, before the first beat; at the results without them
          FIX_TOKEN \* the beat carries the table's token (the game's stage, whether its table
                    \* moved on): a phone holding less reads once (/me/, the results, the table)

Lanes == {"ready", "vote"}
NoTab == [status |-> "none", game |-> 0, phase |-> 0]
NoReq == [lane |-> "-", st |-> 9, val |-> "-", lock |-> FALSE, tap |-> 0]

VARIABLES
  sv, sReady, sVote, sLocked, sLast, badOrder, table,   \* server
  reqs, reps,                                          \* lane requests and answers in flight
  snap, cur, que, conts,                               \* phone: /me/ of game 1, outbox, awaits
  fq, fv, again,  \* /me/ fetch loop of game 1; again: one more read after the one that is out,
                  \* 0 no, 1 or 2 if that one is older than this stage (a beat's), 3 whatever it says
  tq, tv, tab,                                         \* /me/table/: in flight, read value, held value
  oq, outcome,                                         \* GET results/
  ev, tev, taps, faults,
  evView, sock,                                        \* FIX_ASKLESS: the view with ev; the socket
  old, sTop  \* an older tap of the lane never had an answer; the newest tap answered "taken"

vars == <<sv, sReady, sVote, sLocked, sLast, badOrder, table, reqs, reps, snap, cur, que, conts,
          fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, taps, faults, evView, sock, old, sTop>>
srvVars == <<sv, sReady, sVote, sLocked, sLast, badOrder, table, sTop>>
phoneVars == <<snap, cur, que, old, conts, fq, fv, again, tq, tv, tab, oq, outcome>>

\* what /me/ says; what /me/table/ says
MeView == [st |-> sv, ready |-> sReady, vote |-> sVote, locked |-> sLocked]
TableView == table

(* Outbox.on, for the vote and ready lanes: the latest tap of its stage *)
Shown(l) == IF que[l] # NoReq THEN que[l] ELSE cur[l].req
Me ==
  LET r == Shown("ready") v == Shown("vote") IN
  [st |-> snap.st,
   ready |-> IF r # NoReq /\ r.st = snap.st THEN r.val = "on" ELSE snap.ready,
   vote |-> IF v # NoReq /\ v.st = snap.st THEN v.val ELSE snap.vote,
   locked |-> IF v # NoReq /\ v.st = snap.st THEN v.lock ELSE snap.locked]

(* screenFor: table first, then /me/ of the table's game *)
Screen ==
  IF tab = NoTab THEN "loading"
  ELSE IF tab.status = "waiting" THEN "02 table"
  ELSE IF tab.game = 2 THEN "06 night (game 2)"
  ELSE LET ph == IF snap.st >= tab.phase THEN snap.st ELSE tab.phase IN
       CASE ph = 0 -> "08 talk" [] ph = 1 -> "09 vote" [] OTHER -> "10 count"
Truth ==
  IF table.status = "waiting" THEN "02 table"
  ELSE IF table.game = 2 THEN "06 night (game 2)"
  ELSE CASE sv = 0 -> "08 talk" [] sv = 1 -> "09 vote" [] OTHER -> "10 count"

Refresh == IF fq # "none" THEN again' = 3 /\ UNCHANGED fq ELSE fq' = "sent" /\ again' = 0
\* ref.invalidate(myTableProvider): a new fetch; an older one's answer is ignored
InvalidateTable == tq' = "sent"

(* ---------------- server ---------------- *)
\* the talk / vote ends on its timer (or everyone is ready / locked)
SAdvance ==
  /\ table.game = 1 /\ sv < 2 /\ (UNTIMED => IF sv = 0 THEN sReady ELSE sLocked) /\ sv' = sv + 1 /\ ev' = TRUE
  /\ table' = [table EXCEPT !.phase = sv + 1, !.status = IF sv + 1 = 2 THEN "finished" ELSE "game"]
  /\ IF sv = 0 THEN sVote' = "none" /\ sLocked' = FALSE ELSE UNCHANGED <<sVote, sLocked>>
  /\ UNCHANGED <<sReady, sLast, sTop, badOrder, reqs, reps, phoneVars, tev, taps, faults>>
\* the host plays again (table waiting), then deals game 2
SPlayAgain ==
  /\ sv = 2 /\ table.status = "finished" /\ table' = [table EXCEPT !.status = "waiting"] /\ tev' = TRUE
  /\ UNCHANGED <<sv, sReady, sVote, sLocked, sLast, sTop, badOrder, reqs, reps, phoneVars, ev, taps, faults>>
SDeal ==
  /\ table.status = "waiting" /\ table' = [status |-> "game", game |-> 2, phase |-> 0] /\ tev' = TRUE
  /\ UNCHANGED <<sv, sReady, sVote, sLocked, sLast, sTop, badOrder, reqs, reps, phoneVars, ev, taps, faults>>

SProcess(r) ==
  LET resent == r.lane = "vote" /\ sLocked /\ r.lock /\ r.val = sVote
      ok == r.st = sv /\ table.game = 1 /\ (resent \/ ~(FIX_ASKED /\ r.tap < sLast[r.lane]))
      ans == IF ~ok THEN "stale"
             ELSE IF r.lane = "vote" /\ sLocked /\ ~r.lock THEN "stale"
             ELSE "taken"
      store == ok /\ ~(r.lane = "vote" /\ sLocked /\ (~r.lock \/ r.val = sVote))
  IN /\ reqs' = reqs \ {r}
     /\ IF store /\ r.lane = "ready" THEN sReady' = (r.val = "on") ELSE UNCHANGED sReady
     /\ IF store /\ r.lane = "vote" THEN sVote' = r.val /\ sLocked' = r.lock ELSE UNCHANGED <<sVote, sLocked>>
     /\ sLast' = [sLast EXCEPT ![r.lane] = IF (store \/ (FIX_NOTE /\ ok /\ resent)) /\ r.tap > @ THEN r.tap ELSE @]
     /\ sTop' = [sTop EXCEPT ![r.lane] = IF ans = "taken" /\ r.tap > @ THEN r.tap ELSE @]
     /\ badOrder' = (badOrder \/ (store /\ r.tap < sTop[r.lane]))
     /\ reps' = IF r.live THEN reps \cup {[lane |-> r.lane, tap |-> r.tap, ans |-> ans]} ELSE reps
     /\ UNCHANGED <<sv, table, phoneVars, ev, tev, taps, faults>>

(* ---------------- phone: fetches ---------------- *)
FetchServe == fq = "sent" /\ fq' = "served" /\ fv' = MeView
              /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, again, tq, tv, tab, oq, outcome, ev, tev, taps, faults>>
\* _accept: drop an older stage; afterFetch drops taps of other stages and
\* confirmed ones; the results load the outcome; queued taps go
Stored(r, v) == IF r.lane = "ready" THEN v.ready = (r.val = "on") ELSE v.vote = r.val /\ v.locked = r.lock
ShownStored(l, c, v) == RESEND /\ c.leg \in {"flight", "unsent"} /\ ~old[l] /\ Stored(c.req, v)
AfterFetch(c, v) == IF c.req # NoReq /\ (c.req.st # v.st \/ c.leg = "conf") THEN [req |-> NoReq, leg |-> "none"] ELSE c
FetchApply ==
  /\ fq = "served"
  /\ IF fv.st < snap.st THEN UNCHANGED <<snap, cur, que, old, oq>>
     ELSE /\ snap' = fv
          /\ cur' = [l \in Lanes |-> IF cur[l].req # NoReq /\ ShownStored(l, cur[l], fv)
                                      THEN [req |-> NoReq, leg |-> "none"] ELSE AfterFetch(cur[l], fv)]
          /\ old' = [l \in Lanes |-> old[l] /\ cur'[l].req # NoReq]
          /\ que' = [l \in Lanes |-> IF que[l] # NoReq /\ que[l].st # fv.st THEN NoReq ELSE que[l]]
          /\ oq' = IF fv.st = 2 /\ outcome = "none" /\ oq = "none" THEN "sent" ELSE oq
  /\ again' = 0 /\ fq' = IF again > snap'.st THEN "sent" ELSE "none"
  /\ UNCHANGED <<srvVars, reqs, reps, conts, fv, tq, tv, tab, outcome, ev, tev, taps, faults>>
FetchFail ==
  /\ fq # "none" /\ faults < MaxFaults /\ faults' = faults + 1
  /\ again' = 0 /\ fq' = IF again = 3 THEN "sent" ELSE "none"
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tq, tv, tab, oq, outcome, ev, tev, taps>>
\* _armHealing: after the stage's deadline (talk and vote have one; the results none)
Heal ==
  /\ snap.st < 2 /\ snap.st < sv /\ fq = "none" /\ Refresh
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tq, tv, tab, oq, outcome, ev, tev, taps, faults>>
\* proposed: while at the results (no deadline), poll /me/table/ slowly
PollTable ==
  /\ FIX_HEAL /\ tab # NoTab /\ (snap.st = 2 \/ tab.status = "waiting")
  /\ tq = "none" /\ tab # table /\ InvalidateTable
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fq, fv, again, tv, tab, oq, outcome, ev, tev, taps, faults>>
EvDeliver ==   \* phase_change / progress etc. of game 1: fetch
  /\ ev /\ ev' = FALSE /\ Refresh
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tq, tv, tab, oq, outcome, tev, taps, faults>>
TevDeliver ==  \* table_moved / play again: /me/table/ again (and /me/)
  /\ tev /\ tev' = FALSE /\ InvalidateTable /\ Refresh
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tv, tab, oq, outcome, ev, taps, faults>>
EvDrop == \/ ev /\ ev' = FALSE /\ UNCHANGED <<srvVars, reqs, reps, phoneVars, tev, taps, faults>>
          \/ tev /\ tev' = FALSE /\ UNCHANGED <<srvVars, reqs, reps, phoneVars, ev, taps, faults>>
TableServe == tq = "sent" /\ tq' = "served" /\ tv' = TableView
              /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fq, fv, again, tab, oq, outcome, ev, tev, taps, faults>>
\* the held value is kept while it is fetched again (tableScreen)
TableApply ==
  /\ tq = "served" /\ tq' = "none" /\ tab' = tv /\ tv' = NoTab
  \* _compareTable: the table is ahead of /me/: fetch /me/ once
  /\ IF tv.game = 1 /\ tv.phase > snap.st THEN Refresh ELSE UNCHANGED <<fq, again>>
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, oq, outcome, ev, tev, taps, faults>>
\* a failed /me/table/ read; with FIX_ASKLESS it is read again (myTable's retryForever, the
\* app's own, whatever the socket: with no poll standing in for it, the model says so)
TableFail == tq # "none" /\ faults < MaxFaults /\ faults' = faults + 1 /\ tv' = NoTab
             /\ tq' = (IF FIX_ASKLESS THEN "sent" ELSE "none")
             /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fq, fv, again, tab, oq, outcome, ev, tev, taps>>
OutcomeOk == oq = "sent" /\ sv = 2 /\ oq' = "none" /\ outcome' = "loaded"
             /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fq, fv, again, tq, tv, tab, ev, tev, taps, faults>>
OutcomeFail == oq = "sent" /\ faults < MaxFaults /\ faults' = faults + 1 /\ oq' = (IF FIX_HEAL THEN "sent" ELSE "none")
               /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fq, fv, again, tq, tv, tab, outcome, ev, tev, taps>>

(* ---------------- phone: taps through the outbox ---------------- *)
\* a tap takes the place of one without an answer: that one may still arrive (a pick after a
\* given vote is refused, so it cannot undo one)
OldAfter(l, r) == \/ cur[l].leg \in {"flight", "unsent"} /\ ~(r.lock /\ ~cur[l].req.lock)
                  \/ old[l] /\ cur[l].leg \in {"flight", "unsent"}
Copy(r, n) == r @@ [live |-> TRUE, n |-> n]
Send(l, r) == /\ cur' = [cur EXCEPT ![l] = [req |-> r, leg |-> "flight"]]
              /\ old' = [old EXCEPT ![l] = RESEND /\ OldAfter(l, r)]
              /\ reqs' = reqs \cup {Copy(r, 1)}
Submit(l, r) ==
  IF cur[l].leg = "flight"
  THEN que' = [que EXCEPT ![l] = r] /\ UNCHANGED <<cur, old, reqs>>
  ELSE Send(l, r) /\ que' = [que EXCEPT ![l] = NoReq]

TapReady ==   \* 08 "Ready to vote", a toggle
  /\ tab # NoTab /\ Screen = "08 talk" /\ snap.st = 0 /\ taps < MaxTaps /\ taps' = taps + 1
  /\ Submit("ready", [lane |-> "ready", st |-> 0, val |-> IF Me.ready THEN "off" ELSE "on", lock |-> FALSE, tap |-> taps + 1])
  /\ UNCHANGED <<srvVars, reps, snap, conts, fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, faults>>
TapVote(val, lock) ==   \* 09: pick a row, or lock in the one shown
  /\ tab # NoTab /\ Screen = "09 vote" /\ snap.st = 1 /\ ~Me.locked /\ taps < MaxTaps /\ taps' = taps + 1
  /\ lock => Me.vote # "none"
  /\ Submit("vote", [lane |-> "vote", st |-> 1, val |-> IF lock THEN Me.vote ELSE val, lock |-> lock, tap |-> taps + 1])
  /\ UNCHANGED <<srvVars, reps, snap, conts, fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, faults>>
TapMove(val) ==   \* 09: "Change to {name}"
  /\ MOVES /\ tab # NoTab /\ Screen = "09 vote" /\ snap.st = 1 /\ Me.vote # val /\ taps < MaxTaps /\ taps' = taps + 1
  /\ Submit("vote", [lane |-> "vote", st |-> 1, val |-> val, lock |-> TRUE, tap |-> taps + 1])
  /\ UNCHANGED <<srvVars, reps, snap, conts, fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, faults>>
TapVoteStep == \/ TapMove("A") \/ TapMove("B")
               \/ TapVote("A", FALSE) \/ TapVote("B", FALSE) \/ TapVote("-", TRUE)

\* _send's answer; then _next sends the queued tap (unless it asks for what
\* was just confirmed)
Next1(l, c2) ==
  IF que[l] # NoReq /\ c2.leg # "flight"
  THEN IF c2.leg = "conf" /\ c2.req = que[l]
       THEN que' = [que EXCEPT ![l] = NoReq] /\ cur' = [cur EXCEPT ![l] = c2] /\ old' = [old EXCEPT ![l] = FALSE] /\ UNCHANGED reqs
       ELSE /\ old' = [old EXCEPT ![l] = RESEND /\ c2.leg = "unsent" /\ OldAfter(l, que[l])]
            /\ cur' = [cur EXCEPT ![l] = [req |-> que[l], leg |-> "flight"]] /\ que' = [que EXCEPT ![l] = NoReq]
            /\ reqs' = reqs \cup {Copy(que[l], 1)}
  ELSE cur' = [cur EXCEPT ![l] = c2] /\ old' = [old EXCEPT ![l] = @ /\ c2.leg # "conf"] /\ UNCHANGED <<que, reqs>>
Answer(l, tap, ans) ==
  LET match == cur[l].req # NoReq /\ cur[l].req.tap = tap /\ (cur[l].leg = "flight" \/ (RESEND /\ cur[l].leg = "unsent"))
      c2 == IF ~match THEN cur[l]
            ELSE CASE ans \in {"taken", "stale"} -> [cur[l] EXCEPT !.leg = "conf"]
                   [] OTHER -> [cur[l] EXCEPT !.leg = "unsent"]
  IN /\ Next1(l, c2)
     /\ IF match /\ ans = "stale" THEN Refresh ELSE UNCHANGED <<fq, again>>
Reply ==
  \E r \in reps : /\ reps' = reps \ {r} /\ Answer(r.lane, r.tap, r.ans)
                  /\ UNCHANGED <<srvVars, snap, conts, fv, tq, tv, tab, oq, outcome, ev, tev, taps, faults>>
\* no answer in time: notSent ("Try again"); the request may still arrive later
Timeout ==
  \E l \in Lanes :
    /\ cur[l].leg = "flight" /\ faults < MaxFaults /\ faults' = faults + 1
    /\ LET t == cur[l].req.tap IN
       /\ reps' = {x \in reps : ~(x.lane = l /\ x.tap = t)}
       /\ Answer(l, t, "notSent")
       /\ \* the request's answer, if it ever comes, goes nowhere
          TRUE
    /\ UNCHANGED <<srvVars, snap, conts, fv, tq, tv, tab, oq, outcome, ev, tev, taps>>
\* (a timed-out request still in reqs keeps live = TRUE here; its answer
\* matches no item in flight and changes nothing, as in _send)

(* ---------------- RESEND (TapSending) ---------------- *)
Again == \* the same tap goes again; its first copy may still be on its way
  \E l \in Lanes :
    /\ RESEND /\ cur[l].leg \in {"flight", "unsent"} /\ que[l] = NoReq
    /\ Copy(cur[l].req, 2) \notin reqs /\ \A x \in reps : ~(x.lane = l /\ x.tap = cur[l].req.tap)
    /\ cur' = [cur EXCEPT ![l].leg = "flight"] /\ reqs' = reqs \cup {Copy(cur[l].req, 2)}
    /\ UNCHANGED <<srvVars, reps, snap, que, old, conts, fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, taps, faults>>
TakesOver == \* the tap behind one that hangs goes in its place
  \E l \in Lanes :
    /\ RESEND /\ que[l] # NoReq /\ Send(l, que[l]) /\ que' = [que EXCEPT ![l] = NoReq]
    /\ UNCHANGED <<srvVars, reps, snap, conts, fq, fv, again, tq, tv, tab, oq, outcome, ev, tev, taps, faults>>
LoseTap == \* a request that never reaches the server
  /\ (RESEND \/ UNTIMED) /\ faults < MaxFaults /\ faults' = faults + 1 /\ \E r \in reqs : reqs' = reqs \ {r}
  /\ UNCHANGED <<srvVars, reps, phoneVars, ev, tev, taps>>

(* ---------------- FIX_ASKLESS (branch ask-less) ---------------- *)
\* the server's stage change carries this phone's own view (the state just after it)
SAdvanceA == SAdvance /\ evView' = MeView' /\ UNCHANGED sock
\* the view first, then the table's event: applied when of a later stage (the
\* afterFetch of a push: taps of an ended stage go, confirming ones stay); the
\* results come in the same batch (on game_results); the event itself then reads
\* nothing (the view is as new)
AfterView(c, v) == IF c.req # NoReq /\ c.req.st # v.st THEN [req |-> NoReq, leg |-> "none"] ELSE c
\* (FIX_TOLD's view, `bare`, has no results with it: a read or the beat brings them)
Bare(v) == "bare" \in DOMAIN v
Plain(v) == [st |-> v.st, ready |-> v.ready, vote |-> v.vote, locked |-> v.locked]
EvDeliverA ==
  /\ ev /\ sock = "up" /\ ev' = FALSE
  /\ IF evView.st > snap.st
     THEN /\ snap' = Plain(evView)
          /\ cur' = [l \in Lanes |-> AfterView(cur[l], evView)]
          /\ que' = [l \in Lanes |-> IF que[l] # NoReq /\ que[l].st # evView.st THEN NoReq ELSE que[l]]
          /\ old' = [l \in Lanes |-> old[l] /\ cur'[l].req # NoReq]
          /\ outcome' = IF evView.st = 2 /\ ~Bare(evView) THEN "loaded" ELSE outcome
     ELSE UNCHANGED <<snap, cur, que, old, outcome>>
  /\ UNCHANGED <<srvVars, reqs, reps, conts, fq, fv, again, tq, tv, tab, oq, tev, taps, faults, evView, sock>>
TevDeliverA == sock = "up" /\ TevDeliver /\ UNCHANGED <<evView, sock>>
\* an event is lost only with its socket: down until it comes back
EvDropA == sock # "dead" /\ EvDrop /\ sock' = "down" /\ UNCHANGED evView
\* ZOMBIE: the socket dies open ("dead"): the phone still counts it up, so nothing reads
Zombie == ZOMBIE /\ sock = "up" /\ faults < MaxFaults /\ faults' = faults + 1 /\ sock' = "dead"
          /\ UNCHANGED <<srvVars, reqs, reps, phoneVars, ev, tev, taps, evView>>
\* FIX_BEAT: no frame for 2.5 beats, so the phone drops it (then Reconnect, as for any drop)
Beat == FIX_BEAT /\ sock = "dead" /\ sock' = "down"
        /\ UNCHANGED <<srvVars, reqs, reps, phoneVars, ev, tev, taps, faults, evView>>
\* LOSE: an event (the stage's batch, or the table's) lost, the socket alive and up
Lose == /\ LOSE /\ sock = "up" /\ faults < MaxFaults /\ faults' = faults + 1
        /\ \/ ev /\ ev' = FALSE /\ UNCHANGED tev
           \/ tev /\ tev' = FALSE /\ UNCHANGED ev
        /\ UNCHANGED <<srvVars, reqs, reps, phoneVars, taps, evView, sock>>
\* FIX_TOKEN: a beat on a live socket, once the events before it are delivered or lost (its
\* token is read beside the beat, so it is never ahead of them). Behind the game's stage:
\* /me/, or, a read being out, once more after it if it lands older; at the results without
\* them: the results; a table that moved on from the one held: /me/table/.
TokenBeat ==
  /\ FIX_TOKEN /\ sock = "up" /\ ~ev /\ ~tev
  /\ \/ /\ table.game = 1 /\ sv > snap.st
        /\ IF fq = "none" THEN Refresh ELSE again < sv /\ again' = sv /\ UNCHANGED fq
        /\ UNCHANGED <<tq, oq>>
     \/ /\ snap.st = 2 /\ sv = 2 /\ outcome = "none" /\ oq = "none" /\ oq' = "sent"
        /\ UNCHANGED <<fq, again, tq>>
     \/ /\ tab # NoTab /\ tab # table /\ tq = "none" /\ InvalidateTable
        /\ UNCHANGED <<fq, again, oq>>
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tv, tab, outcome, ev, tev, taps,
                 faults, evView, sock>>
\* back: everything is read again (_healEverything: /me/table/ and /me/)
Reconnect ==
  /\ sock = "down" /\ sock' = "up" /\ tev' = FALSE /\ InvalidateTable /\ Refresh
  /\ IF FIX_TOLD /\ sv > snap.st THEN ev' = TRUE /\ evView' = MeView @@ [bare |-> TRUE]
     ELSE ev' = FALSE /\ UNCHANGED evView
  /\ UNCHANGED <<srvVars, reqs, reps, snap, cur, que, old, conts, fv, tv, tab, oq, outcome, taps, faults>>
\* the slow table poll heals a socket that is down, never a healthy one
PollTableA == sock = "down" /\ PollTable /\ UNCHANGED <<evView, sock>>
\* a taken ready or lock's answer says what was stored: put on the held /me/
Fold(l, tap, ans) ==
  LET c == cur[l].req IN
  IF ans = "taken" /\ c # NoReq /\ c.tap = tap /\ cur[l].leg = "flight" /\ c.st = snap.st
  THEN CASE l = "ready" -> [snap EXCEPT !.ready = (c.val = "on")]
         [] c.lock -> [snap EXCEPT !.vote = c.val, !.locked = TRUE]
         [] OTHER -> snap
  ELSE snap
ReplyA ==
  \E r \in reps : /\ reps' = reps \ {r} /\ Answer(r.lane, r.tap, r.ans)
                  /\ snap' = Fold(r.lane, r.tap, r.ans)
                  /\ UNCHANGED <<srvVars, conts, fv, tq, tv, tab, oq, outcome, ev, tev, taps, faults, evView, sock>>

Done == table.game = 2 /\ tab # NoTab /\ tab.game = 2 /\ reqs = {} /\ reps = {} /\ fq = "none" /\ tq = "none"
        /\ oq = "none" /\ ~ev /\ ~tev /\ UNCHANGED vars

Init ==
  /\ sv = 0 /\ sReady = FALSE /\ sVote = "none" /\ sLocked = FALSE
  /\ sLast = [l \in Lanes |-> 0] /\ badOrder = FALSE
  /\ table = [status |-> "game", game |-> 1, phase |-> 0]
  /\ reqs = {} /\ reps = {}
  /\ snap = MeView /\ cur = [l \in Lanes |-> [req |-> NoReq, leg |-> "none"]] /\ que = [l \in Lanes |-> NoReq]
  /\ conts = {} /\ fq = "none" /\ fv = MeView /\ again = 0
  /\ tq = "none" /\ tv = NoTab /\ tab = table
  /\ oq = "none" /\ outcome = "none" /\ ev = FALSE /\ tev = FALSE /\ taps = 0 /\ faults = 0
  /\ evView = MeView /\ sock = "up"
  /\ old = [l \in Lanes |-> FALSE] /\ sTop = [l \in Lanes |-> 0]

SProcessStep == \E r \in reqs : SProcess(r)
SPlayAgainF == SPlayAgain
\* the actions both phones share (they leave the ask-less variables alone)
Shared ==
  \/ SPlayAgain \/ SDeal \/ SProcessStep
  \/ FetchServe \/ FetchApply \/ FetchFail \/ Heal
  \/ TableServe \/ TableApply \/ TableFail \/ OutcomeOk \/ OutcomeFail
  \/ TapReady \/ TapVoteStep \/ Timeout \/ Done
  \/ Again \/ TakesOver \/ LoseTap
Next ==
  \/ Shared /\ UNCHANGED <<evView, sock>>
  \/ ~FIX_ASKLESS /\ (SAdvance \/ PollTable \/ EvDeliver \/ TevDeliver \/ EvDrop \/ Reply)
                  /\ UNCHANGED <<evView, sock>>
  \/ FIX_ASKLESS /\ (SAdvanceA \/ PollTableA \/ EvDeliverA \/ TevDeliverA \/ EvDropA
                     \/ Reconnect \/ ReplyA \/ Zombie \/ Beat \/ Lose \/ TokenBeat)
\* an action that leaves the ask-less variables alone, and the phone's own
\* version of the three that differ
S(A) == A /\ UNCHANGED <<evView, sock>>
AdvanceF == IF FIX_ASKLESS THEN SAdvanceA ELSE S(SAdvance)
PollF == IF FIX_ASKLESS THEN PollTableA ELSE S(PollTable)
ReplyF == IF FIX_ASKLESS THEN ReplyA ELSE S(Reply)

\* the server's own timers and the host move the game on; phone internals are fair;
\* with FIX_ASKLESS a socket that is up delivers, and one that is down comes back;
\* with FIX_BEAT a dead one is noticed (without it, nothing brings a dead one back)
Spec == Init /\ [][Next]_vars
        /\ WF_vars(AdvanceF) /\ (HOST_MOVES_ON => WF_vars(S(SPlayAgain)) /\ WF_vars(S(SDeal)))
        /\ WF_vars(S(SProcessStep))
        /\ WF_vars(S(FetchServe)) /\ WF_vars(S(FetchApply)) /\ WF_vars(S(Heal)) /\ WF_vars(PollF)
        /\ WF_vars(S(TableServe)) /\ WF_vars(S(TableApply)) /\ WF_vars(S(OutcomeOk)) /\ WF_vars(ReplyF)
        /\ (FIX_ASKLESS => WF_vars(EvDeliverA) /\ WF_vars(TevDeliverA) /\ WF_vars(Reconnect))
        /\ (FIX_BEAT => WF_vars(Beat))
        /\ (FIX_TOKEN => WF_vars(TokenBeat))
        /\ (RESEND => WF_vars(S(Again)) /\ WF_vars(S(TakesOver)))

(* ---------------- rules ---------------- *)
\* the server stores this phone's taps of a lane in tap order (a lock never overtakes its pick)
TapOrder == ~badOrder
\* the screen ends where the server is, and the count has its results
ScreenConverges == <>[](Screen = Truth)
OutcomeLoads == (snap.st = 2 /\ table.game = 1 /\ table.status = "finished") ~> (outcome = "loaded" \/ table.status # "finished" \/ table.game # 1)
\* a lane's taps are stored by then: a run that asks only for their order stops here
BeforeResults == sv < 2
\* one Ready, one pick, the vote given: the taps an evening without a clock needs (no tap is
\* fair, so leaving the others out hides nothing of what must happen)
OnePick == taps' # taps =>
  /\ snap.st = 0 => ~Me.ready
  /\ snap.st = 1 /\ Me.vote # "none" => \E r \in {cur'["vote"].req, que'["vote"]} : r # NoReq /\ r.lock
\* no tap that a table without a clock waits for is lost: the game goes on by itself
GivenVoteEnds == (snap.st = 1 /\ Me.locked) ~> (sv = 2)
ReadyEnds == (snap.st = 0 /\ Me.ready) ~> (sv >= 1 \/ ~Me.ready)
=============================================================================
