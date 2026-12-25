const WIN={"411x915": [[12.6, 138.9, 15.9, 15.6], [53.1, 141.0, 17.2, 16.2], [93.5, 134.9, 18.4, 18.6], [135.9, 141.9, 15.9, 15.6], [176.4, 138.0, 17.2, 16.2], [216.8, 139.6, 18.4, 17.4], [259.2, 137.9, 15.9, 16.1], [299.7, 140.5, 17.2, 16.8], [340.1, 136.6, 18.4, 17.4], [382.5, 140.9, 15.9, 16.1]], "360x640": [[11.7, 74.8, 12.6, 12.3], [47.2, 77.0, 13.5, 12.8], [82.7, 71.5, 14.5, 14.7], [119.7, 77.8, 12.6, 12.3], [155.2, 74.0, 13.5, 12.8], [190.7, 75.9, 14.5, 13.7], [227.7, 73.9, 12.6, 12.7], [263.2, 76.6, 13.5, 13.3], [298.7, 72.9, 14.5, 13.7], [335.7, 76.9, 12.6, 12.7]], "360x560": [[11.7, 64.8, 12.6, 12.3], [47.2, 67.0, 13.5, 12.8], [82.7, 61.5, 14.5, 14.7], [119.7, 67.8, 12.6, 12.3], [155.2, 64.0, 13.5, 12.8], [190.7, 65.9, 14.5, 13.7], [227.7, 63.9, 12.6, 12.7], [263.2, 66.6, 13.5, 13.3], [298.7, 62.9, 14.5, 13.7], [335.7, 66.9, 12.6, 12.7]]};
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
