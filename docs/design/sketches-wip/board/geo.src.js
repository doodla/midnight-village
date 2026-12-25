// The one place, for any number of friends and any phone on the bold board.
const SZ={'411x915':[152,237,796,88],'360x640':[84,143,556,62],'360x560':[74,125,482,56]};
function geo(W,H,n,ts=1,len=11){const [sky,inT,inB,foot]=SZ[W+'x'+H]||SZ['411x915'],big=H>720,top=sky+(big?53:34),bot=H-foot,L=Math.ceil((n-1)/2),R=n-1-L,few=L<3&&big,side=few?38:big?23:12;
 // a name grows with the reader's text until the longest one fills half the board
 const ns=Math.max(13,Math.min((n<=7?(big?20:16):big?16:14)*Math.min(ts,1.25),(W/2-29)/(len*.555))),nh=ns+(big?11:9),step=few?152:Math.min(big?152:999,(inB-inT)/L);
 const cwMax=few?98:(W-2*side-(big?186:170))/2,ch=Math.min(few?122:cwMax/.76,step-nh+1),cw=Math.min(ch*(ch<56?1:.8),cwMax),lx=side+cw/2+2,rx=W-side-cw/2;
 const y0=inT+ch/2+(big?4:1),col=(k,x)=>Array.from({length:k},(_,i)=>[x,y0+step*i]),you=[len>14&&L>R?(lx+cw/2+W-side)/2+(big?0:12):W/2,inB-nh-ch/2+(big?4:2)],gap=rx-lx-cw;
 const w=few?cw*.66:Math.min(cw*.9,(gap-(big?36:26))/3),cs=w/cw,d=few?w+16:w+(big?8:5);
 // the center cards stand beside the lowest row of cards that clears your own card
 let cy=y0+step*L-ch/2+ch*cs/2+2;if(!few&&L<3)cy=you[1]-ch/2-ch*cs/2-10;else if(!few)for(let i=0;i<L;i++)if(y0+step*i+ch*cs/2<you[1]-ch/2-4)cy=y0+step*i;
 return{W,H,n,sky,foot,top,bot,inT,inB,step,ch,cw,ns,nh,cs,few,big,place:[...col(L,lx),...col(R,rx),you],cen:[-1,0,1].map(k=>[W/2+k*d,cy]),rs:few?14.5:12,nail:[W/2,inT+(big?79:42)]}}
const HOUSES=10,house=(g,i)=>({win:WIN[g.W+'x'+g.H][i]});
