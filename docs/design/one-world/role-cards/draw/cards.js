// The role cards, drawn from the game's own pieces: portraits, moon backs, dashed "look", two-arrow "swap", black ribbon for a death.
const R={werewolf:'Werewolf',minion:'Minion',mason:'Mason',seer:'Seer',robber:'Robber',troublemaker:'Troublemaker',drunk:'Drunk',insomniac:'Insomniac',hunter:'Hunter',tanner:'Tanner',villager:'Villager',doppelganger:'Doppelganger'};
const RED=['werewolf','minion'];
// one small card: role or null (moon back), its strip, dead
const c=(role,name,o={})=>`<i class="mc ${role?(RED.includes(role)?'red':''):'back'} ${o.k||''}" style="${o.s||''}"><u>${name||'&nbsp;'}</u><b style="background-image:url(a/${role||'card_back_moon'}.webp)"></b>${o.dead?'<em></em>':''}</i>`;
const head='<svg viewBox="0 0 9 9"><path d="M0 0L9 4.5L0 9L2 4.5Z"/></svg>';
const look=`<s class="look">${head}</s>`;
const swap=`<s class="swap"><q>${head}</q><q class="r">${head}</q></s>`;
const center=(face)=>`<i class="three">${[0,1,2].map(()=>c(null,'',{k:'s'})).join('')}</i>`;

const pl=(r,o)=>c(r,'Player',o),dead={dead:1};
const V=[pl('werewolf',dead),'You win if','A Werewolf dies. Or nobody dies, if no player is a Werewolf.'];
const M='Someone may swap your card. Then you are your new card, and win as it does. Nobody tells you.';
const NB='You sleep.',moon='<i class="moon"></i>',me=(r,o)=>c(r,'You',o);
const thread='<s class="thread"><svg viewBox="0 0 34 26"><path d="M0 8C10 30 20 -6 34 14" fill="none" stroke="#14172f" stroke-width="2"/></svg></s>';
const ANY='It may be Village, Werewolf or Tanner.';
const D={
 seer:['Village',look+pl('robber')+'<i class="slash">or</i><i class="three">'+c('villager','',{k:'s'})+c('mason','',{k:'s'})+c(null,'',{k:'s'})+'</i>','You may look at 1 player\'s card, or 2 center cards.',V,M],
 drunk:['Village',swap+center(),'Swap your card with 1 center card. You don\'t see your new card.',[me(null),'You win','As your new card wins. '+ANY],'You are the card from the center, not the Drunk, whoever else swaps. Nobody tells you which card it is.'],
 minion:['Werewolf team',look+pl('werewolf'),'See who the Werewolves are. They don\'t see you.',[pl('werewolf'),'You win','If a player is a Werewolf: when no Werewolf and no Tanner dies. Your own death doesn\'t matter.','If nobody is: when someone else dies. The Tanner doesn\'t count.'],M],
 werewolf:['Werewolf team',look+pl('werewolf'),'See who the other Werewolves are. Alone? You may look at 1 center card.',[me('werewolf'),'You win if','No Werewolf dies, and no Tanner dies.'],M],
 hunter:['Village',moon,NB,V,M,[pl(null,dead),'If the vote kills you','The player you voted for dies too.']],
 tanner:['Alone',moon,NB,[me('tanner',dead),'You win if','You die. So get the others to vote for you.'],M],
 villager:['Village',moon,NB,V,M],
 mason:['Village',look+pl('mason'),'See who the other Masons are. None? The other card went to the center. You don\'t look.',V,M],
 troublemaker:['Village',pl(null)+swap+pl(null),'You may swap the cards of 2 other players. You don\'t see them.',V,M],
 robber:['Village',swap+pl('troublemaker'),'You may swap cards with a player. Then you see your new card.',[me('troublemaker'),'You win','As the card you end with wins. '+ANY],'You are the card you took, if you took one. Someone may swap your card. Then you are that new card. Nobody tells you.'],
 insomniac:['Village',look+c('villager','You'),'You wake last and look at your own card. Has it been swapped?',V,'You win as the card you saw. It won\'t change again.'],
 doppelganger:['Copies',look+pl('seer'),'Look at 1 player\'s card. You become that role and do tonight what it does.',[me('seer'),'You win','As that role wins. Your phone shows you its card, with all it does.'],'Someone may swap your card. Then you are your new card, and win as it does. Nobody tells you, unless you copied the Insomniac.'],
};

D.wolves=['Werewolf team',look+c('werewolf','Cleo')+c('werewolf','Maximiliane'),'The other Werewolves.',D.werewolf[3],M];
D.minion3=['Werewolf team',look+c('werewolf','Cleo')+c('werewolf','Maximiliane')+c('werewolf','Fin'),'They don\'t see you.',D.minion[3],M];
D.now=[...D.seer];
const BASE={wolves:'werewolf',minion3:'minion',now:'seer'};
function card(k){const d=D[k],r=BASE[k]||k,w=d[3],x=d[5],t=d[0],tag=t[0]=='W'?'red':t=='Village'?'':'plain',zz=d[2]==NB;
const row=(p,cl)=>`<div class="win ${cl}"><div class="p">${p[0]}</div><div class="say"><h2>${p[1]}</h2>${p.slice(2).map(t=>`<p>${t}</p>`).join('')}</div></div>`;
return `<svg width="0" height="0" style="position:absolute"><filter id="torn" x="-3%" y="-3%" width="106%" height="106%"><feTurbulence type="fractalNoise" baseFrequency=".035" numOctaves="4" seed="7"/><feDisplacementMap in="SourceGraphic" scale="9" xChannelSelector="R" yChannelSelector="G"/></filter><filter id="grain"><feTurbulence type="fractalNoise" baseFrequency=".5" numOctaves="2" seed="3"/><feColorMatrix values="0 0 0 0 .45  0 0 0 0 .4  0 0 0 0 .28  0 0 0 -3.2 1.62"/></filter></svg>
<section class="card k-${k} ${x?'x':''}"><i class="paper"></i><i class="grain"></i><header><h1 class="${r.length>10?'long':''}">${k=='now'?'<small>You are now</small>':''}${R[r]}</h1><span class="tag ${tag}"><i></i>${t}</span></header><div class="act"><b class="por ${RED.includes(r)?'red':''}"><u>You</u><i style="background-image:url(a/${r}.webp)"></i></b><div class="side ${zz?'zz':''}"><div class="to ${r}">${d[1]}</div><div class="say"><h2>Tonight</h2><p>${d[2]}</p>${zz?'<p class="no">You see nothing.</p>':''}</div></div></div>${x?row(x,'shot'):''}${row(w,'w')}<footer><h2>By morning</h2><p>${d[4]}</p></footer></section>`}
