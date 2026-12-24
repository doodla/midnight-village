# The app loop's log

What is open in the app at a real table: lines, phones that sleep, sign-in, downloads. How a round is run:
[`loop.md`](loop.md). Finished rounds: `git log --grep loop`, pull requests #467 to #516 (rounds 3 to 9, 11);
round 10 is the pull request that shortened this file.
Nothing here was tried on a real phone.

## Know this

- Over HTTP/2 every request shares one connection. Chrome gives a dead one up after 10 s (a request with a body: 20 s,
  `dio_web_adapter` 2.2.2); a new socket has its own at once. So news comes by the socket (`at=`), never by more reads.
- A repeat needs a server that takes copies as one: `chosen`, `asked`.
- A phone may be told late of its game, and a lobby read can be older than the word it crossed.
- A copy may meet another table than the one tapped on, and a phone can sleep in the middle of one: ask the clock and
  the table right before the write (`TableSendings`). A copy already out cannot be called back.
- Drive Safari with Playwright's WebKit; Chromium always allows keeping awake, Safari only after a touch.
- `just phone-frames` cannot see `askAhead`: Playwright answers the browser's question itself.

Tried, do not try again: asking every read again on waking (a healthy one goes twice); asking for fonts and the opening
picture early (no quicker); staying signed in while a new name is out (the old sign-in is renewed over the new one);
the app and its API on one address without a plan for #66 (it broke the live app; #270).

## Open, worst first

1. **First download**: 3.0 MB before join can be used, 3.9 s at 9 Mbit/s, 15.5 s at 1.6. `skwasm.wasm` 1.43 MB,
   `main.dart.wasm` 1.16. Only fewer bytes help: split off what join does not need, a lighter `Icon-192.png`.
2. **A repeat goes the same dead way**, up to 10 s, twice for a vote after a pick. Another credentials mode without
   `Authorization` got through in 0.01 s, but on a bench where page and API shared nothing; the server loop measures it.
3. **A silent dead line** is noticed after 8 to 13 s (two and a half beats); one that dies before its first beat, never.
4. **Back after a minute without network**: 7.4 s at the table though the game is on; `askWhere` joins a read waiting
   for its next try. The network's return should end that wait.
5. **Two tabs, a new name in each**: the later replaces the other's account; `tryRestoreSession` can save an old
   account's tokens over a new one.
6. **Sign-in running out** costs a tap three trips; renew while idle. Requests behind a failed renewal each try their own.
7. **Reload with no network on the first evening**: the browser's error page; the worker keeps `/` from the second opening.
8. **After a deploy at 1.6 Mbit/s** the old build opens, then reloads.
9. **The Android app hears nothing of the network** (`network_returns_stub.dart`): needs a plugin.
10. **Crossed answers**, rare: a second, different choose shown as taken; Leave, then back from a second phone; "Play
    again" heard while `/me/table/` is out; a second deal with a server that ignores `at`.
11. 02 shows no waiting while only reads tell of a deal; the end board needs a read after a cut.
12. **Leave, then back at the same table while a copy of the Leave is out**, takes the player out again: the server would
    have to know which sitting a Leave is for. Settings changed on a dropped line wait for "Try again".
13. **Left the end board, and the host plays again before `/me/table/` answers**: the phone can stand on 02 at a table it
    left (`_seatBackAtTable`). Waiting for a read already out breaks `table_moves_on_test.dart`.
14. A 429 is the server's no in the game, "Not sent." in the lobby.

No test holds: `askAhead` switched off; `_playingAgain`, `!_named` and a deal heard first in `_seatBackAtTable`.
Not looked at: memory over several games, a screen reader, Join on a link opened after the deal.
