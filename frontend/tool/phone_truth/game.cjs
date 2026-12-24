// Packs the made-up game out of a recorded one, ten_seats.json: Ben's seat, the Robber, who is not the
// host, so the deal comes by itself. `just samples` records it and test_contract_samples.py holds it to
// the server. The table before it is a recorded lobby body with this game's people, code and cards.
// It plays from the talk, a few seconds before the vote, so that two versions are soon compared; or whole.
'use strict';
const fs = require('node:fs');
const path = require('node:path');

const SAMPLES = path.join(__dirname, '../../../contract_samples');
const read = (name) => JSON.parse(fs.readFileSync(path.join(SAMPLES, `${name}.json`), 'utf8'));

const NAME = 'Ben';
const HERE_AT_FIRST = 3;
const CARDS_BESIDE_THE_PLAYERS = 3;

function pack(from) {
  const seat = require('./ten_seats.json');
  const opening = seat.find((item) => item.answer?.method === 'GET').answer.body;
  const events = seat.filter((item) => item.event).map((item) => item.event);
  const stage = (phase) => events.filter((e) => e.type === 'me' && e.me.phase === phase).at(-1);
  const heard = (type, match = () => true) => events.find((e) => e.type === type && match(e));
  const progress = (name) => events.filter((e) => e.type === 'progress' && e.stage === name);
  const said = (say, phase, more = []) => {
    const event = stage(phase);
    return { say, me: event.me, results: event.results, events: [event, ...more] };
  };
  const waits = (name, all) => progress(name).filter((e) => e.done > 0 && e.done < e.needed)
    .map((event, _, { length }) => ({ after: Math.round(all / length), events: [event] }));

  const toTheEnd = [
    { after: 2000, ...said('vote', 'voting', [heard('phase_change', (e) => e.phase === 'voting')]) },
    ...waits('vote', 10000),
    { after: 2000, ...said('end', 'results', [heard('vote_reveal'), heard('game_results')]) },
    { after: 12000, say: 'over' },
  ];
  const whole = [
    { after: 3000, say: 'table' },
    ...opening.players.slice(HERE_AT_FIRST).map((_, i) => ({ after: 1000, lobby: i + 1 })),
    {
      after: 4000,
      say: 'deal',
      me: opening,
      lobby_event: { ...read('ws/lobby/game_started'), game_id: opening.game_id },
    },
    { after: 8000, say: 'hold' },
    ...waits('look', 7500),
    { after: 1500, ...said('night', 'night', [heard('night_window')]) },
    { after: 12000, ...said('talk', 'discussion', [heard('phase_change', (e) => e.phase === 'discussion')]) },
    ...waits('talk', 10000),
    ...toTheEnd,
  ];
  const parts = {
    talk: { opens_in: stage('discussion').me, script: [{ after: 0, say: 'open' }, ...waits('talk', 4000), ...toTheEnd] },
    whole: { script: whole },
  };
  if (!parts[from]) throw new Error(`from where: ${Object.keys(parts).join(' or ')}, not ${from}`);

  return {
    name: NAME,
    user_id: opening.player_id,
    code: opening.lobby_code,
    game_id: opening.game_id,
    online: read('http/core/online_stats'),
    recent: read('http/game/recent_games_none'),
    lobbies: from === 'whole' ? lobbies(opening) : lobbies(opening).slice(-1),
    tables: tables(opening),
    answers: answers(seat),
    ...parts[from],
  };
}

function lobbies(opening) {
  const sample = read('http/lobby/detail_auto_deck_5');
  const cards = opening.roles_in_game.flatMap(({ role, count }) => Array(count).fill(role));
  const host = opening.players.find((p) => p.player_id === opening.host_id);
  const bodies = [];
  for (let here = HERE_AT_FIRST; here <= opening.players.length; here++) {
    const deck = {};
    const dealt = here + CARDS_BESIDE_THE_PLAYERS;
    for (const role of cards.slice(0, dealt)) deck[role] = (deck[role] ?? 0) + 1;
    bodies.push({
      ...sample,
      code: opening.lobby_code,
      host: { id: host.player_id, display_name: host.display_name },
      original_host_id: host.player_id,
      players: opening.players.slice(0, here).map((player) => ({
        ...sample.players[0],
        user: { id: player.player_id, display_name: player.display_name },
        token: player.token,
        connected: true,
      })),
      rev: here,
      deck_preview: deck,
      deck_cards: deck,
      deal: { ...sample.deal, need: dealt, have: dealt },
    });
  }
  return bodies;
}

function tables(opening) {
  const me = opening.players.find((p) => p.player_id === opening.player_id);
  const body = (sample) => {
    const { table } = read(`http/lobby/${sample}`);
    return {
      table: {
        ...table,
        lobby_code: opening.lobby_code,
        token: me.token,
        game: table.game && { ...table.game, game_id: opening.game_id },
      },
    };
  };
  return {
    waiting: body('my_table_waiting'),
    night: body('my_table_night'),
    discussion: body('my_table_discussion'),
    voting: body('my_table_voting'),
    results: body('my_table_results'),
  };
}

function answers(seat) {
  const all = {};
  let asked = null;
  for (const { request, answer } of seat) {
    if (request) asked = request;
    if (!answer || answer.method === 'GET') continue;
    const key = `${answer.method} ${answer.path.split('/').filter(Boolean).slice(3).join('/')}`;
    (all[key] ??= []).push({
      stage: asked.sent?.stage?.split('.')[0] ?? null,
      lock: asked.sent?.lock ?? null,
      body: answer.body,
    });
  }
  return all;
}

module.exports = { pack };
