// Which hand to force: the wolves are the planned pair, every other card is dealt from a written seed.
const crypto = require('crypto');
const SIX = { Werewolf: 2, Villager: 3, Seer: 1, Robber: 1, Troublemaker: 1, Insomniac: 1 }; // the server's own set for six (every game of evenings 2 and 3)
function rng(seed) { let i = 0; return () => crypto.createHash('sha256').update(seed + ':' + i++).digest().readUInt32BE(0) / 2 ** 32; }
module.exports = function deal(lobby, pair, seed) {
  const r = rng(seed), roles = lobby.settings.roles || SIX, cards = [];
  for (const [n, c] of Object.entries(roles)) for (let i = 0; i < c; i++) if (n !== 'Werewolf') cards.push(n);
  let spareWolves = (roles.Werewolf || 0) - pair.length;
  if (spareWolves < 0) throw new Error('not enough wolves in the deck');
  for (let i = cards.length - 1; i > 0; i--) { const j = Math.floor(r() * (i + 1)); [cards[i], cards[j]] = [cards[j], cards[i]]; }
  const player_roles = {};
  for (const p of lobby.players) {
    const id = p.user_id ?? p.id ?? p.user?.id, name = p.display_name ?? p.name ?? p.user?.display_name;
    player_roles[id] = pair.includes(name) ? 'Werewolf' : cards.pop();
  }
  const center = [...cards, ...Array(spareWolves).fill('Werewolf')];
  return { player_roles, center };
};
