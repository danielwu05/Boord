/* Extra screens and overlays for the study app wireframe:
   exam mode, stats, topic map, study plan, widgets and watch,
   quick capture, search, notifications, app lock and calendar files.
   Uses the helpers that index.html exposes on window.__wf. */
(()=>{
const W=window.__wf;if(!W)return;
const {N,esc,fmt,full,cap,pick,rnd,recall,mastery,more,dayStr,addD,ca,TOP,TOPL,EV,EVL,HAB,HABL,TASK,BOOK,WRD,WOTD,DAYN}=W;
const $=i=>document.getElementById(i);
const R=()=>W.render();
const sv=(k,d)=>W.set&&W.set[k]!=null?W.set[k]:d;

/* ---------- state (kept in this browser) ---------- */
let X={ov:"",qcT:"task",inbox:[],qcMsg:"",srchQ:"",srchI:0,srchN:0,statsR:"30",mapSel:"th",examI:0,examOn:{0:true},examTgt:"95",cram:true,
 planOn:false,planH:6,planDays:[0,1,2,3,4],planLen:50,planTime:"eve",planT:[0,1,2],planAdded:false,locked:false,diaryOk:false,pinBuf:"",
 calTab:"import",calF:null,calCat:"class",calMsg:"",calXS:"all",calR:"1",calExp:false,
 subs:[{n:"University timetable",on:true,u:"webcal://timetable.example.edu/student.ics"},{n:"Public holidays",on:true,u:"https://calendar.example.org/holidays.ics"}],
 notifRead:false,snz:[],watchRev:false,wInit:false,
 rvMeth:{},rvDone:[],rvGr:{},rvCur:-1,rvStep:"prompt",rvTxt:"",rvMsg:"",pst:"timeline",tdDone:[],tdLater:[],tdH:"all",tdDay:"",sty:"wire",cAcc:"",cFont:"",cRad:"1",wInit2:false,
 mdI:0,mdW:"",mdSaved:[],mdSt:"both",mdSp:"1",mdLoop:false,mdPause:false,mdHl:true,mdLang:"fr",mdMsg:"",mdFile:"",ocrOn:false,ocrUrl:"",ocrName:"",ocrTr:false,ocrMsg:"",stt:"s",gpu:true};
const KEEP=["noNav","mdSaved","mdSt","mdSp","mdPause","mdHl","mdLang","stt","gpu","rvMeth","pst","tdDone","tdLater","tdH","tdDay","sty","cAcc","cFont","cRad","wInit2","qcT","inbox","statsR","mapSel","examI","examOn","examTgt","cram","planOn","planH","planDays","planLen","planTime","planT","planAdded","calCat","subs","wInit"];
const one=(v,ok,d)=>ok.includes(v)?v:d,ints=(a,lo,hi)=>Array.isArray(a)?[...new Set(a.map(Number).filter(n=>Number.isInteger(n)&&n>=lo&&n<=hi))]:null;
try{const s=JSON.parse(localStorage.getItem("swfx")||"null");if(s&&typeof s==="object"){
 X.qcT=one(s.qcT,["task","note","card","event","diary","session"],X.qcT);
 if(Array.isArray(s.inbox))X.inbox=s.inbox.filter(x=>x&&typeof x.t==="string").slice(0,50).map(x=>({t:x.t.slice(0,200),k:one(x.k,["task","note","card","event","diary","session"],"note")}));
 X.statsR=one(s.statsR,["7","30","365"],X.statsR);X.mapSel=typeof s.mapSel==="string"?s.mapSel:X.mapSel;
 X.examI=Number.isInteger(s.examI)&&s.examI>=0?s.examI:0;if(s.examOn&&typeof s.examOn==="object")X.examOn=Object.fromEntries(Object.entries(s.examOn).filter(([k,v])=>/^[0-9]+$/.test(k)).map(([k,v])=>[k,!!v]));
 X.examTgt=one(s.examTgt,["90","95","98"],X.examTgt);X.cram=s.cram!==false;X.planOn=!!s.planOn;X.planAdded=!!s.planAdded;
 X.planH=one(Number(s.planH),[3,6,10,15],X.planH);X.planLen=one(Number(s.planLen),[25,50,90],X.planLen);X.planTime=one(s.planTime,["morn","aft","eve"],X.planTime);
 X.planDays=ints(s.planDays,0,6)||X.planDays;X.planT=ints(s.planT,0,5)||X.planT;X.calCat=one(s.calCat,["class","study","personal"],X.calCat);
 if(Array.isArray(s.subs))X.subs=s.subs.filter(x=>x&&typeof x.n==="string"&&typeof x.u==="string").slice(0,20).map(x=>({n:x.n.slice(0,80),u:x.u.slice(0,300),on:!!x.on}));
 X.wInit=!!s.wInit;X.noNav=!!s.noNav;
 if(s.rvMeth&&typeof s.rvMeth==="object")X.rvMeth=Object.fromEntries(Object.entries(s.rvMeth).filter(([k,v])=>/^[0-9]$/.test(k)&&["blurt","quiz","notes","rate"].includes(v)));
 X.pst=one(s.pst,["timeline","list","both"],X.pst);X.tdH=one(s.tdH,["30","60","120","all"],X.tdH);X.wInit2=!!s.wInit2;
 const dk=new Date().toDateString();if(s.tdDay===dk){const ids=a=>Array.isArray(a)?a.filter(x=>typeof x==="string"&&/^[a-z0-9]{1,8}$/.test(x)).slice(0,40):[];X.tdDone=ids(s.tdDone);X.tdLater=ids(s.tdLater)}X.tdDay=dk;
 X.sty=one(s.sty,["wire","minimalSlate","iosClean","techOps","warmStudio","brutalist","playful","aurora","highContrast"],X.sty);X.cAcc=typeof s.cAcc==="string"&&/^#[0-9a-f]{6}$/i.test(s.cAcc)?s.cAcc:"";
 if(Array.isArray(s.mdSaved))X.mdSaved=s.mdSaved.filter(w=>typeof w==="string"&&w.length<30).slice(0,200);X.mdSt=one(s.mdSt,["target","both","trans","off"],X.mdSt);X.mdSp=one(s.mdSp,["0.75","1","1.25"],X.mdSp);X.mdPause=!!s.mdPause;X.mdHl=s.mdHl!==false;X.mdLang=one(s.mdLang,["fr","ja","de"],X.mdLang);X.stt=one(s.stt,["s","m","l"],X.stt);X.gpu=s.gpu!==false;
 X.cFont=one(s.cFont,["Red Hat Text","Inter","Manrope","Geist","Nunito","Space Grotesk","Fredoka","Sora","Atkinson Hyperlegible","JetBrains Mono"],"");X.cRad=one(s.cRad,["0","0.6","1","1.6"],"1")}}catch(_){}
function save(){try{const o={};KEEP.forEach(k=>o[k]=X[k]);localStorage.setItem("swfx",JSON.stringify(o))}catch(_){}}

/* ---------- shared helpers ---------- */
const examD=i=>[3,9,16,27][i]??30+i*7;
const examName=i=>pick(i,TOP,TOPL);
const examReady=(i,on)=>{const b=Math.max(5,Math.min(96,recall(i+30)-Math.round(examD(i)/2)));return on?Math.min(99,Math.max(b+6,Number(X.examTgt)-2)):b};
const perD=i=>i===0?N("events"):Math.round(N("events")*(0.4+rnd(i+3)));
const fcast=n=>Array.from({length:n},(_,k)=>Math.round(N("due")*(0.5+rnd(k+200))*(k%7===5?1.6:1)));
const tnow=()=>new Date().toLocaleTimeString([],{hour:"2-digit",minute:"2-digit"});
const segX=(act,opts,cur,lab)=>`<div class="seg" role="group" aria-label="${lab}">${opts.map(([v,l])=>`<button type="button" data-x="${act}:${v}" class="${String(cur)===String(v)?"on":""}" aria-pressed="${String(cur)===String(v)}">${l}</button>`).join("")}</div>`;
const togX=(act,on,l,d)=>`<button type="button" class="opt stt" data-x="${act}" aria-pressed="${!!on}"><span class="chk ${on?"on":""}"></span><span style="flex:1">${l}${d?`<span class="n" style="display:block;white-space:normal">${d}</span>`:""}</span></button>`;
const hbar=(l,v,mark,acc)=>`<div class="hb"><span class="t" title="${esc(l)}">${esc(l)}</span><span class="tr2"><i class="${acc?"acc":""}" style="width:${Math.max(0,Math.min(100,v))}%"></i>${mark!=null?`<u style="left:${mark}%"></u>`:""}</span><span class="n" style="text-align:right">${v}%</span></div>`;
const kpi=(l,v,s)=>`<div class="kpi"><small>${l}</small><b>${esc(v)}</b><small>${esc(s)}</small></div>`;

/* ---------- Today widgets ---------- */
W.BN.examc="Exam countdown";W.BN.fcast="Review forecast";
W.BLK.examc=()=>{if(!N("exams"))return `<h3><span>Exam countdown</span></h3><div class="empty">No exams coming up.</div>`;const on=!!X.examOn[0];
 return `<h3><span>Exam countdown</span>${on?`<span class="chip rv">exam mode</span>`:""}</h3><div class="kv kv2"><div><span class="big acc">${examD(0)} d</span><small title="${esc(examName(0))}">${esc(examName(0))}</small></div><div><span class="big">${examReady(0,on)}%</span><small>expected recall</small></div></div><button class="btn sm" type="button" data-go="exam" style="margin-top:12px">Open exam mode</button>`};
W.BLK.fcast=()=>{const due=N("due"),cp=Number(sv("cap","0"))||0,fc=fcast(14),m=Math.max(...fc,cp,1);
 return `<h3><span>Review forecast</span><span class="n" style="flex:none">next 14 days</span></h3>${due?`<div class="bars" style="height:90px">${fc.map((v,k)=>`<i class="${cp&&v>cp?"acc":""}" style="height:${Math.round(v/m*100)}%" title="${esc(dayStr(addD(k),{day:"numeric",month:"short"}))}: ${v}"></i>`).join("")}</div><div class="axis"><span>Today</span><span>+7 d</span><span>+14 d</span></div>${cp?`<p class="n" style="margin:6px 0 0;white-space:normal">Pink days go over your limit of ${cp} a day.</p>`:""}<button class="btn sm" type="button" data-go="stats" style="margin-top:10px">Open stats</button>`:`<div class="empty">No reviews coming up.</div>`}`};
function initW(){let ch=false;if(!W.order.includes("todo")){W.order=X.pst==="timeline"?[...W.order,"todo"]:["todo",...W.order];ch=true}
 if(!X.wInit2&&($("varFields")?.children.length)){if(X.pst==="timeline"&&!W.hid.includes("todo")){W.hid=[...W.hid,"todo"];ch=true}X.wInit2=true;save()}
 ["examc","fcast"].forEach(b=>{if(!W.order.includes(b)){W.order=[...W.order,b];ch=true}});
 if(!X.wInit&&($("varFields")?.children.length)){["examc","fcast"].forEach(b=>{if(!W.hid.includes(b)){W.hid=[...W.hid,b];ch=true}});X.wInit=true;save()}
 if(ch)setTimeout(R,0)}

/* ---------- Stats ---------- */
W.SCR.stats=()=>{const Rg=X.statsR,D=Rg==="7"?7:Rg==="30"?30:365,due=N("due"),top=N("topics"),tgt=Number(sv("ret","90"))||90,ret=top?Math.min(99,Math.max(40,N("mastery")+9)):0,rv=top?Math.round((due*.9+8)*D):0,mins=Math.round(N("minutes")*D*.7),cp=Number(sv("cap","0"))||0;
 const hd=`<div class="hd"${ca("header","Stats header")}><span class="sub">How your memory and study time are doing</span><h2>Stats</h2><div class="acts">${segX("sr",[["7","7 days"],["30","30 days"],["365","Year"]],Rg,"Time range")}</div></div>`;
 if(!top)return hd+`<section class="blk"${ca("kpis","Key numbers")}><div class="empty">No reviews yet. Stats appear after your first few study sessions.</div></section>`;
 const per=D===365?"year":D+" days",fc=fcast(30),fm=Math.max(...fc,cp,1),hm=Array.from({length:26*7},(_,k)=>rnd(k+300));
 const cal=[["Felt sure",95,Math.min(99,ret+1)],["Fairly sure",75,Math.min(95,ret-9)],["Unsure",50,Math.max(20,ret-30)],["Guessing",25,Math.max(10,ret-52)]],over=cal[0][2]<cal[0][1]-3;
 const ans=[["Again",9,"var(--acc)"],["Hard",14,"var(--mute)"],["Good",63,"var(--ink)"],["Easy",14,"var(--line)"]];
 const hrs=Array.from({length:18},(_,k)=>Math.round(58+28*Math.exp(-(((k-4)**2)/18))+rnd(k+400)*8)),bh=hrs.indexOf(Math.max(...hrs)),hm2=Math.max(...hrs);
 return hd+`<section class="blk"${ca("kpis","Key numbers")}><div class="kpis">${kpi("Reviews",fmt(rv),"in the last "+per)}${kpi("True retention",ret+"%","target "+tgt+"%")}${kpi("Study time",mins>=60?fmt(Math.floor(mins/60))+" h":mins+" min","logged in the last "+per)}${kpi("Streak",fmt(N("streak"))+" d","best "+fmt(Math.round(N("streak")*1.4))+" d")}${kpi("Time per card","7.8 s","average answer")}${kpi("Struggling cards",fmt(Math.max(1,Math.round(top/2))),"failed 4 or more times")}</div></section>
 <div class="two"><section class="blk"${ca("heat","Review heatmap")}><h3><span>Reviews per day</span><span class="n" style="flex:none">last 6 months</span></h3><div class="heat" role="img" aria-label="Heatmap of reviews per day">${hm.map(v=>v<.15?`<i></i>`:`<i style="background:var(--ink);opacity:${(.25+v*.75).toFixed(2)}"></i>`).join("")}</div><p class="n" style="margin:8px 0 0">Darker squares are days with more reviews.</p></section>
 <section class="blk"${ca("forecast","Review forecast")}><h3><span>Coming reviews</span><span class="n" style="flex:none">next 30 days</span></h3><div class="bars" style="position:relative" role="img" aria-label="Reviews due each day for the next 30 days">${fc.map((v,k)=>`<i class="${cp&&v>cp?"acc":""}" style="height:${Math.round(v/fm*100)}%" title="${esc(dayStr(addD(k),{day:"numeric",month:"short"}))}: ${v}"></i>`).join("")}${cp?`<span class="capl" style="bottom:${Math.round(cp/fm*100)}%"></span>`:""}</div><div class="axis"><span>Today</span><span>+15 d</span><span>+30 d</span></div><p class="n" style="margin:8px 0 0;white-space:normal">${cp?`Dashed line: your limit of ${cp} a day. Pink days go over it, so some of their reviews move to lighter days.`:"No daily limit set. Add one in Settings to smooth out busy days."}</p></section></div>
 <div class="two"><section class="blk"${ca("calib","Confidence vs results")}><h3><span>Confidence vs results</span></h3>${cal.map(([l,e,a])=>hbar(l,a,e,a<e-3)).join("")}<p class="n" style="margin:8px 0 0;white-space:normal">Bar: how often you were right. Pink line: how often you'd be right if your confidence matched. ${over?"You're a little overconfident on cards you feel sure about.":"Your confidence matches your results well."}</p></section>
 <section class="blk"${ca("bytopic","Retention by topic")}><h3><span>Retention by topic</span><span class="n" style="flex:none">target ${tgt}%</span></h3>${Array.from({length:Math.min(top,6)},(_,i)=>{const r=recall(i);return hbar(pick(i,TOP,TOPL),r,tgt,r<tgt-10)}).join("")}${more(Math.min(top,6),top)}</section></div>
 <div class="two"><section class="blk"${ca("answers","Answer buttons")}><h3><span>How you answer</span></h3><div class="stack" role="img" aria-label="Share of each answer button">${ans.map(([l,p,c])=>`<i style="width:${p}%;background:${c}"></i>`).join("")}</div>${ans.map(([l,p,c])=>`<div class="row"><span class="dot" style="background:${c}"></span><span class="t">${l}</span><span class="n">${p}%</span></div>`).join("")}<p class="n" style="margin:8px 0 0;white-space:normal">A high Again rate on one deck usually means its cards need rewriting or splitting.</p></section>
 <section class="blk"${ca("hours","Best time to study")}><h3><span>Best time to study</span></h3><div class="bars" style="height:110px" role="img" aria-label="Recall by hour of the day">${hrs.map((v,k)=>`<i class="${k===bh?"acc":""}" style="height:${Math.round(v/hm2*100)}%" title="${k+6}:00 · ${v}% recall"></i>`).join("")}</div><div class="axis"><span>06:00</span><span>15:00</span><span>23:00</span></div><p class="n" style="margin:8px 0 0;white-space:normal">You remember most from sessions around ${String(bh+6).padStart(2,"0")}:00. The study plan uses this.</p></section></div>`};

/* ---------- Topic map ---------- */
const MAPN=[["alg","Algebra",[],290,20],["c1","Calculus I",["alg"],110,130],["la","Linear algebra",["alg"],290,130],["ch","General chemistry",["alg"],470,130],["c2","Calculus II",["c1"],20,240],["me","Mechanics",["c1"],200,240],["st","Statistics",["c1"],380,240],["oc","Organic chemistry",["ch"],560,240],["th","Thermodynamics",["c2","me"],110,350],["sm","Statistical mechanics",["th","st"],290,460]];
const mrc=k=>k===5?Math.min(recall(k+50),52):recall(k+50);
W.SCR.map=()=>{const hd=`<div class="hd"${ca("header","Topic map header")}><span class="sub">Which topics build on which</span><h2>Topic map</h2><div class="acts"><button class="btn" type="button">+ Link two topics</button></div></div>`;
 if(!N("topics"))return hd+`<section class="blk"${ca("graph","Topic graph")}><div class="empty">No topics yet. Add topics, then link the ones that depend on each other.</div></section>`;
 const BW=150,BH=56,ix=Object.fromEntries(MAPN.map((m,k)=>[m[0],k])),weak=k=>mrc(k)<60,wp=k=>MAPN[k][2].some(p=>weak(ix[p])),sel=ix[X.mapSel]??8;
 const ed=MAPN.flatMap((m,k)=>m[2].map(p=>{const a=MAPN[ix[p]],x1=a[3]+BW/2,y1=a[4]+BH,x2=m[3]+BW/2,y2=m[4];return `<path class="ed${k===sel||ix[p]===sel?" hot":""}" d="M${x1} ${y1} C${x1} ${y1+34} ${x2} ${y2-34} ${x2} ${y2-4}"/>`})).join("");
 const nd=MAPN.map((m,k)=>{const r=mrc(k),lab=m[1].length>19?m[1].slice(0,18)+"…":m[1];return `<g class="nd${weak(k)?" weak":""}${k===sel?" sel":""}" data-x="map:${m[0]}" role="button" tabindex="0" aria-expanded="${k===sel&&!!X.mapOpen}" aria-label="${esc(m[1])}, ${r}% recall${weak(k)?", weak":""}"><rect x="${m[3]}" y="${m[4]}" width="${BW}" height="${BH}" rx="12"/><text x="${m[3]+12}" y="${m[4]+22}">${esc(lab)}</text><text class="sub" x="${m[3]+12}" y="${m[4]+40}">${r}% recall${wp(k)?" · check basics":""}</text><rect class="fillb" x="${m[3]+12}" y="${m[4]+BH-9}" width="${Math.round((BW-24)*r/100)}" height="3" rx="1.5"/></g>`}).join("");
 const m=MAPN[sel],pre=m[2].map(p=>ix[p]),dep=MAPN.map((x,k)=>x[2].includes(m[0])?k:-1).filter(k=>k>=0),wk=pre.filter(weak);
 const pl=k=>`<button type="button" class="lnk" data-x="map:${MAPN[k][0]}">${esc(MAPN[k][1])}</button>`,nx=m[3],ny=m[4],pop=X.mapOpen?`<div class="mpop" role="dialog" aria-label="${esc(m[1])}" style="${nx>365?`right:${((730-nx-BW)/730*100).toFixed(2)}%`:`left:${(nx/730*100).toFixed(2)}%`};${ny>=240?`bottom:${((530-ny+6)/530*100).toFixed(2)}%`:`top:${((ny+BH+6)/530*100).toFixed(2)}%`}"><div class="mph"><b>${esc(m[1])}</b><button class="btn sm" type="button" data-x="mapx" aria-label="Close details">×</button></div><span class="n">${mrc(sel)}% recall · stable ~${Math.max(1,Math.round(mrc(sel)/5))} d</span>${wk.length?`<span class="mpw">Review ${wk.map(k=>esc(MAPN[k][1])).join(" and ")} first</span>`:""}<span class="n">Builds on: ${pre.length?pre.map(pl).join(", "):"nothing"}</span><span class="n">Leads to: ${dep.length?dep.map(pl).join(", "):"nothing yet"}</span><div class="acts"><button class="btn pri sm" type="button" data-go="review">Review</button><button class="btn sm" type="button" data-go="topics">Open topic</button></div></div>`:"";
 const lnk=k=>`<button type="button" class="srow" data-x="map:${MAPN[k][0]}"><span class="t">${esc(MAPN[k][1])}</span><span class="n">${mrc(k)}%</span>${weak(k)?`<span class="chip rv">weak</span>`:""}</button>`;
 return hd+`<section class="blk"${ca("graph","Topic graph")}><div class="mapw"><div class="mapin"><svg viewBox="0 0 730 530" role="group" aria-label="Topic graph"><defs><marker id="mah" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="9" markerHeight="9" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor"/></marker></defs>${ed}${nd}</svg>${pop}</div></div><p class="n" style="margin:8px 0 0;white-space:normal">Lines run from a topic down to the topics that build on it. A dashed pink outline means recall is under 60%. Tap a topic to open its details, and tap it again to close them.</p></section>
 <section class="blk"${ca("detail","Topic details")}><h3><span>${esc(m[1])}</span><span class="n" style="flex:none">${mrc(sel)}% recall · stable ~${Math.max(1,Math.round(mrc(sel)/5))} d</span></h3>${wk.length?`<div class="sync" style="border-color:var(--acc)"><span class="dot"></span><div style="flex:1;white-space:normal">Review ${wk.map(k=>esc(MAPN[k][1])).join(" and ")} first: ${esc(m[1])} builds on ${wk.length>1?"them":"it"}.</div></div>`:""}
 <div class="fld" style="margin-top:12px">Builds on${pre.length?pre.map(lnk).join(""):`<span class="n">Nothing. This is a starting topic.</span>`}</div><div class="fld">Leads to${dep.length?dep.map(lnk).join(""):`<span class="n">Nothing yet.</span>`}</div>
 <div class="acts"><button class="btn pri sm" type="button" data-go="cards" data-crev>Review this topic</button><button class="btn sm" type="button" data-go="log">Log a session</button></div></section>`};

/* ---------- Exam mode ---------- */
W.SCR.exam=()=>{const x=N("exams"),n=Math.min(x,8),hd=`<div class="hd"${ca("header","Exam mode header")}><span class="sub">Reviews pack in so recall peaks on exam day</span><h2>Exam mode</h2><div class="acts"><button class="btn" type="button" data-go="plan">Make a study plan</button><button class="btn pri" type="button">+ Exam</button></div></div>`;
 if(!x)return hd+`<section class="blk"${ca("list","Exams")}><div class="empty">No exams yet. Add one with its date and the topics it covers.</div></section>`;
 const i=Math.min(X.examI,n-1),d=examD(i),on=!!X.examOn[i],w=examReady(i,false),r=examReady(i,true),nb=Math.min(d,30),due=Math.max(N("due"),6);
 const bars=Array.from({length:nb},(_,k)=>{const b=Math.round(due*(0.6+rnd(k+70)*0.5));return on?Math.round(b*(1+k/nb*1.2+(X.cram&&k>=nb-2?1.2:0))):b}),mx=Math.max(...bars,1);
 return hd+`<div class="two"><section class="blk"${ca("list","Exams")}><h3><span>Exams</span><span class="n" style="flex:none">${fmt(x)}</span></h3>${Array.from({length:n},(_,k)=>`<button type="button" class="srow" data-x="ex:${k}" ${k===i?'aria-current="page"':""}><span class="t">${esc(examName(k))}</span><span class="n">in ${examD(k)} d</span>${X.examOn[k]?`<span class="chip rv">on</span>`:""}</button>`).join("")}${more(n,x)}</section>
 <section class="blk"${ca("detail","Exam details")}><h3><span>${esc(examName(i))}</span><span class="n" style="flex:none">${esc(dayStr(addD(d),{weekday:"short",day:"numeric",month:"short"}))} · in ${d} d</span></h3>${togX("exon:"+i,on,"Exam mode","Reviews of this exam's topics come closer together as the date gets near")}
 <div class="kv" style="margin:12px 0"><div><span class="big${on?" acc":""}">${on?r:w}%</span><small>expected recall on exam day</small></div><div><span class="big" style="font-size:1.4em">${on?w:r}%</span><small>${on?"without exam mode":"with exam mode"}</small></div></div>
 ${on?`<div class="fld">Target recall on exam day${segX("ext",[["90","90%"],["95","95%"],["98","98%"]],X.examTgt,"Target recall")}</div>${togX("cram",X.cram,"Extra pass in the last 2 days")}`:""}
 <h3 style="margin-top:14px"><span>Reviews a day until the exam</span></h3><div class="bars" role="img" aria-label="Daily reviews from today until the exam">${bars.map((b,k)=>`<i class="${on&&X.cram&&k>=nb-2?"acc":""}" style="height:${Math.round(b/mx*100)}%" title="${esc(dayStr(addD(k),{day:"numeric",month:"short"}))}: ${b}"></i>`).join("")}</div><div class="axis"><span>Today</span><span>${d>30?"+30 d":"Exam day"}</span></div>
 <p class="n" style="margin:10px 0 0;white-space:normal">${on?"After the exam, these cards go back to their normal long gaps.":"Turn exam mode on to see how the reviews would ramp up."}</p></section></div>
 <section class="blk" style="margin-top:16px"${ca("topics","Topics in this exam")}><h3><span>Topics in this exam</span></h3>${[0,1,2,3].map(k=>{const t=i*4+k;return `<div class="row"><span class="t">${esc(pick(t,TOP,TOPL))}</span>${recall(t)<60?`<span class="chip rv">weak</span>`:""}${mastery(t)}</div>`}).join("")}</section>`};

/* ---------- Study plan ---------- */
const PTIME={morn:["Morning",8],aft:["Afternoon",14],eve:["Evening",19]};
function planWeek(){const ns=Math.max(1,Math.round(X.planH*60/X.planLen)),av=[];for(let c=0;c<7;c++)if(X.planDays.includes((W.ti+c)%7))av.push(c);
 const cnt=Array(7).fill(0);for(let s=0;s<ns&&av.length;s++)cnt[av[s%av.length]]++;
 const base=PTIME[X.planTime][1],tp=X.planT.slice().sort((a,b)=>a-b),moved=[],days=[];let s=0;
 for(let c=0;c<7;c++){const w=(W.ti+c)%7,ev=Array.from({length:perD(c)},(_,j)=>({h:8+j*3,t:pick(j+c,EV,EVL)})),ses=[];
  for(let j=0;j<Math.min(cnt[c],4);j++){let h=Math.min(23,base+j*(X.planLen>=60?2:1));const hit=ev.find(e=>e.h===h);if(hit){h=Math.min(23,h+1);moved.push(`${DAYN[w]}: moved to ${h}:00 because of ${hit.t}`)}ses.push({h,t:tp.length?pick(tp[s%tp.length],TOP,TOPL):""});s++}
  days.push({c,on:X.planDays.includes(w),ev,ses})}
 return {ns,days,moved,left:Math.max(0,ns-s)}}
W.SCR.plan=()=>{const tn=X.planT.length,hd=`<div class="hd"${ca("header","Study plan header")}><span class="sub">Turns a goal into sessions in your free time</span><h2>Study plan</h2></div>`;
 const setup=`<section class="blk"${ca("setup","Plan setup")}><h3><span>Plan setup</span></h3><div class="fld">Goal<div class="in">${N("exams")?esc(examName(0))+" exam · "+esc(dayStr(addD(examD(0)),{day:"numeric",month:"short"})):"Pick a goal"} ▾</div></div>
 <div class="fld">Topics<div class="tags">${[0,1,2,3,4,5].map(k=>`<button type="button" class="tag${X.planT.includes(k)?" on":""}" data-x="pt:${k}" aria-pressed="${X.planT.includes(k)}">${esc(pick(k,TOP,TOPL))}</button>`).join("")}</div></div>
 <div class="fld">Hours a week${segX("ph",[[3,"3 h"],[6,"6 h"],[10,"10 h"],[15,"15 h"]],X.planH,"Hours a week")}</div>
 <div class="fld">Days I can study${segX("pd",DAYN.map((d,k)=>[k,esc(d)]),"",'Days')}</div>
 <div class="fld">Session length${segX("pl",[[25,"25 min"],[50,"50 min"],[90,"90 min"]],X.planLen,"Session length")}</div>
 <div class="fld">Best time${segX("ptm",Object.entries(PTIME).map(([k,v])=>[k,v[0]]),X.planTime,"Best time")}</div>
 <button class="btn pri" type="button" data-x="pgen" ${tn&&X.planDays.length?"":"disabled"} style="margin-top:6px">${X.planOn?"Regenerate plan":"Generate plan"}</button></section>`.replace(/data-x="pd:(\d)" class="" aria-pressed="false"/g,(s,k)=>X.planDays.includes(+k)?`data-x="pd:${k}" class="on" aria-pressed="true"`:s);
 let res;
 if(!X.planOn)res=`<section class="blk"${ca("result","Generated plan")}><h3><span>Your week</span></h3><div class="empty">Pick topics and how much time you have, then generate a plan. Sessions go into free slots around your calendar.</div></section>`;
 else{const p=planWeek(),wks=Math.max(1,Math.ceil((N("exams")?examD(0):28)/7)),passes=tn?Math.floor(p.ns*wks/tn):0;
  res=`<section class="blk"${ca("result","Generated plan")}><h3><span>Your week</span><span class="n" style="flex:none">${p.ns} sessions · ${X.planH} h</span></h3><div class="kpis" style="margin-bottom:12px">${kpi("Sessions a week",String(p.ns),X.planLen+" min each")}${kpi("Each topic every",(tn?Math.max(1,Math.round(7*tn/p.ns)):0)+" d","on average")}${kpi(N("exams")?"Before the exam":"In 4 weeks",passes+"×","through every topic")}</div>
  <div class="pweek">${p.days.map(d=>`<div class="pday${d.c===0?" today":""}"><b>${esc(dayStr(addD(d.c),{weekday:"short",day:"numeric"}))}</b>${X.pst==="list"?(d.ev.length?`<span class="n" title="${esc(d.ev.map(e=>e.t).join(", "))}">Fixed: ${d.ev.length}</span>`:"")+d.ses.map(e=>`<div class="ev st" title="${esc(e.t)}">${esc(e.t)} · ${X.planLen} min</div>`).join(""):[...d.ev.slice(0,3).map(e=>({...e,k:0})),...d.ses.map(e=>({...e,k:1}))].sort((a,b)=>a.h-b.h).map(e=>`<div class="ev${e.k?" st":""}" title="${esc(e.t)}">${String(e.h).padStart(2,"0")}:00 ${esc(e.t)}</div>`).join("")}${d.on?"":`<span class="n">Not studying</span>`}</div>`).join("")}</div>
  <p class="n" style="margin:10px 0 0"><span class="chip rv" style="border-style:solid">pink</span> planned study · <span class="chip">outlined</span> your events</p>
  ${p.moved.length?`<p class="n" style="margin:6px 0 0;white-space:normal">${p.moved.map(esc).join(" · ")}</p>`:""}${p.left?`<p class="n" style="margin:6px 0 0;white-space:normal">${p.left} sessions didn't fit. Add a day or lower the hours.</p>`:""}
  <div class="acts" style="margin-top:12px">${X.planAdded?`<span class="sync" style="margin:0;flex:1 1 16em"><span class="dot"></span><span style="white-space:normal">Added ${p.ns-p.left} sessions to your calendar. They move by themselves when something new is booked.</span></span>`:`<button class="btn pri" type="button" data-x="padd">Add to calendar</button>`}</div></section>`}
 return hd+`<div class="two">${setup}${res}</div>`};

/* ---------- Widgets and watch ---------- */
W.SCR.widgets=()=>{const due=N("due"),di=Math.floor(new Date()/864e5),wf=WOTD.French[di%WOTD.French.length],t=tnow(),pct=due?Math.max(8,Math.round(100-N("mastery")/2)):0,nt=notifs().slice(0,2),hb=pick(0,HAB,HABL);
 const ag=Array.from({length:Math.min(N("events"),3)},(_,i)=>`<div class="wl"><span>${String(8+(i*2)%14).padStart(2,"0")}:00</span> ${esc(pick(i,EV,EVL))}</div>`).join("")||`<div class="wl">No events today</div>`;
 return `<div class="hd"${ca("header","Widgets header")}><span class="sub">The app outside the app</span><h2>Widgets and watch</h2></div>
 <div class="two"><section class="blk"${ca("home","Home screen widgets")}><h3><span>Home screen</span></h3><div class="phone"><div class="wg s"><small>Due today</small><b style="color:var(--acc)" title="${full(due)}">${cap(due)}</b><small>cards</small></div><div class="wg s"><small>Streak</small><b title="${full(N("streak"))}">${fmt(N("streak"))}</b><small>days</small></div><div class="wg m"><small>Today</small>${ag}</div>${Array.from({length:4},()=>`<span class="papp"></span>`).join("")}<div class="wg m"><small>Word of the day · French</small><b style="font-size:1.4em">${esc(wf[0])}</b><small>${esc(wf[1])}</small></div></div><p class="n" style="margin:10px 0 0;white-space:normal">Small, medium and large sizes on iOS and Android. Tapping one opens that page.</p></section>
 <section class="blk"${ca("lockscreen","Lock screen")}><h3><span>Lock screen</span></h3><div class="phone lockp"><div class="lt">${esc(t)}</div><div class="lws"><span class="ring" style="--p:${pct}"><b title="${full(due)} due">${cap(due)}</b></span><div class="wg" style="flex:1"><small>Next</small><div class="wl">${N("events")?esc(pick(0,EV,EVL)):"Nothing today"}</div></div></div>${nt.map(([id,ti,d])=>`<div class="nt"><b>${esc(ti)}</b><div style="white-space:normal">${esc(d)}</div></div>`).join("")}</div><p class="n" style="margin:10px 0 0;white-space:normal">${sv("prev",false)?"Diary text shows in previews.":"Diary text stays hidden in previews (Settings → Privacy)."}</p></section></div>
 <div class="two"><section class="blk"${ca("watch","Watch app")}><h3><span>Watch</span></h3><div class="wgrid"><div class="watch"><b class="wt">${esc(t)}</b><span class="ring" style="--p:${pct}"><b>${cap(due)}</b></span><small>cards due</small></div>
 <div class="watch">${due?X.watchRev?`<small>Answer</small><div class="wq">Entropy of an isolated system never decreases.</div><div class="wbtns"><button type="button" data-x="wgr">Again</button><button type="button" data-x="wgr">Good</button></div>`:`<small>1 of ${cap(due)}</small><div class="wq">What does the second law say?</div><button type="button" data-x="wrev">Show</button>`:`<small>Reviews</small><div class="wq">All done for today</div>`}</div>
 <div class="watch"><small>Habits</small>${Array.from({length:Math.min(N("habits"),3)},(_,i)=>`<div class="wh"><span class="chk${i<2?" on":""}"></span>${esc(pick(i,HAB,HABL).slice(0,16))}</div>`).join("")||`<div class="wq">No habits</div>`}</div></div><p class="n" style="margin:10px 0 0;white-space:normal">Review with a tap, tick off habits and glance at what's due. Answers sync back to the phone. Apple Watch and Wear OS.</p></section>
 <section class="blk"${ca("tray","Desktop tray")}><h3><span>Menu bar and tray</span></h3><div class="tray"><div class="row"><span class="t">Due today</span><b>${fmt(due)}</b></div><div class="row"><span class="t" title="${esc(pick(0,EV,EVL))}">Next · ${esc(N("events")?pick(0,EV,EVL):"nothing today")}</span></div><div class="row"><span class="t">Focus timer</span><button class="btn sm" type="button">Start 25:00</button></div><div class="row"><span class="t">${esc(hb)}</span><span class="chk"></span></div><button type="button" class="in" data-x="ov:qc" style="width:100%;text-align:left;margin-top:8px">Quick capture…</button></div><p class="n" style="margin:10px 0 0;white-space:normal">On Windows, macOS and Linux a small window lives in the tray or menu bar and opens with a shortcut.</p></section></div>`};

/* ---------- Notifications ---------- */
function notifs(){const L=[],due=N("due");
 if(sv("nRev",true)&&due&&!X.snz.includes("rev"))L.push(["rev","Reviews due",`${fmt(due)} cards · your review session starts at 18:00`,"now",`<button class="btn pri sm" type="button" data-go="cards" data-crev>Start</button><button class="btn sm" type="button" data-x="snz:rev">In 1 hour</button>`]);
 if(sv("nEv",true)&&N("events")&&!X.snz.includes("ev"))L.push(["ev",pick(0,EV,EVL),"In 10 minutes · Room 204","5 min ago",`<button class="btn sm" type="button" data-go="calendar">Open</button><button class="btn sm" type="button" data-x="snz:ev">Dismiss</button>`]);
 if(N("exams")&&!X.snz.includes("ex"))L.push(["ex",`${examName(0)} exam in ${examD(0)} days`,`${examReady(0,!!X.examOn[0])}% expected recall${X.examOn[0]?" · exam mode is on":""}`,"1 h ago",`<button class="btn sm" type="button" data-go="exam">Open</button>`]);
 if(sv("nHab",true)&&N("habits")&&!X.snz.includes("hab"))L.push(["hab","Habit reminder",pick(1,HAB,HABL),"2 h ago",`<button class="btn sm" type="button" data-x="snz:hab">Done</button>`]);
 if(sv("nDiary",false)&&!X.snz.includes("di"))L.push(["di","Diary",sv("prev",false)?"How was your day? Yesterday you wrote about the lab.":"Time for today's entry","yesterday",`<button class="btn sm" type="button" data-go="diary">Write</button>`]);
 if(W.S.sync==="offline"&&N("pending"))L.push(["sy","Offline",`${fmt(N("pending"))} changes are saved on this device and sync later`,"3 h ago",""]);
 return L}

/* ---------- Search ---------- */
function srchItems(){const L=[];W.SCREENS.forEach(([k,l])=>L.push(["Pages",l,`data-go="${k}"`]));
 [["Start review",'data-go="cards" data-crev'],["Log a study session",'data-go="log"'],["Quick capture",'data-x="ov:qc"'],["Import a calendar file",'data-x="ov:cal"'],["Make a study plan",'data-go="plan"'],["Scan text from a photo",'data-go="media"'],["Learn from a video",'data-go="media"'],["Turn on exam mode",'data-go="exam"'],["Lock the app",'data-x="lock"'],["Notifications",'data-x="ov:notif"']].forEach(([l,a])=>L.push(["Actions",l,a]));
 TOP.forEach(t=>L.push(["Topics",t,'data-go="topics"']));
 ["What does the second law of thermodynamics say?","Define an eigenvector","Mechanism of an SN2 reaction","apprendre → to learn"].forEach(t=>L.push(["Flashcards",t,'data-go="cards"']));
 TASK.forEach(t=>L.push(["Tasks",t,'data-go="planner"']));EV.forEach(t=>L.push(["Events",t,'data-go="calendar"']));BOOK.forEach(t=>L.push(["Books",t,'data-go="reader"']));WRD.forEach(w=>L.push(["Vocabulary",w[0]+" · "+w[1],'data-go="words"']));
 X.inbox.forEach(x=>L.push(["Inbox",x.t,'data-x="ov:qc"']));Array.from({length:Math.min(N("diary"),4)},(_,i)=>L.push(["Diary","Entry · "+dayStr(addD(-i),{weekday:"short",day:"numeric",month:"short"}),'data-go="diary"']));return L}
function hl(t,q){const i=q?t.toLowerCase().indexOf(q):-1;return i<0?esc(t):esc(t.slice(0,i))+"<mark>"+esc(t.slice(i,i+q.length))+"</mark>"+esc(t.slice(i+q.length))}
function srchHtml(){const q=X.srchQ.trim().toLowerCase();let L=srchItems();L=q?L.filter(x=>x[1].toLowerCase().includes(q)):L.filter(x=>x[0]==="Actions"||(x[0]==="Pages"&&["Today","Flashcards","Calendar"].includes(x[1])));
 const G={};L.forEach(x=>(G[x[0]]=G[x[0]]||[]).push(x));let n=0;X.srchI=Math.min(X.srchI,Math.max(0,Math.min(L.length,40)-1));
 const out=Object.entries(G).map(([g,xs])=>`<div class="grp">${q?esc(g):g==="Pages"?"Recent":esc(g)}${xs.length>5?` · ${xs.length}`:""}</div>`+xs.slice(0,5).map(x=>{const i=n++;return `<button type="button" class="srow${i===X.srchI?" on":""}" ${x[2]} aria-selected="${i===X.srchI}" role="option"><span class="t">${hl(x[1],q)}</span><span class="n">${esc(g)}</span></button>`}).join("")).join("");
 X.srchN=n;return out?`<div role="listbox" aria-label="Results">${out}</div>`:`<div class="empty">Nothing matches “${esc(X.srchQ)}”.</div>`}

/* ---------- Quick capture ---------- */
const QCT=[["task","Task","Finish problem set 4 by Friday"],["note","Note","Idea for the essay intro"],["card","Flashcard","Front :: Back"],["event","Event","Group study tomorrow 15:00"],["diary","Diary","Today I finally understood entropy"],["session","Study session","Linear algebra 45 min"]];
function qcDetect(v){if(v.includes("::"))return ["card","Front and back found, so this becomes a flashcard."];
 const tm=v.match(/(^|[^0-9])([01]?[0-9]|2[0-3])[:h]([0-5][0-9])/),dy=/(today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday)/i.exec(v);
 if(tm||dy)return [X.qcT==="task"?"task":"event",X.qcT==="task"?`Due ${dy?dy[1].toLowerCase():"at "+tm[2].padStart(2,"0")+":"+tm[3]}.`:`Looks like an event${dy?" "+dy[1].toLowerCase():""}${tm?" at "+tm[2].padStart(2,"0")+":"+tm[3]:""}. It goes to the calendar.`];
 const mn=v.match(/([0-9]+) ?(min|minutes|h|hours)\b/i);if(mn)return ["session",`A ${mn[1]}-${mn[2][0].toLowerCase()==="h"?"hour":"minute"} study session for the study log.`];return null}
function qcHint(){const el=$("qcIn"),h=$("qcHint");if(!el||!h)return;const d=qcDetect(el.value);h.textContent=d?d[1]:""}
function qcSave(){const el=$("qcIn"),v=(el?.value||"").trim().slice(0,200);if(!v){el?.focus();return}const d=qcDetect(v),k=X.qcT==="note"&&d?d[0]:X.qcT;
 X.inbox=[{t:v,k},...X.inbox].slice(0,50);X.qcMsg="Saved as "+QCT.find(q=>q[0]===k)[1].toLowerCase();save();R();focus("qcIn")}

/* ---------- Calendar files ---------- */
function readIcs(f){if(!f)return;f.slice(0,3e6).text().then(t=>{const raw=t.split(/\r?\n/),L=[];raw.forEach(l=>{if(/^[ \t]/.test(l)&&L.length)L[L.length-1]+=l.slice(1);else L.push(l)});
 const ev=[];let cur=null;L.forEach(l=>{if(/^BEGIN:VEVENT/i.test(l))cur={s:"",d:""};else if(/^END:VEVENT/i.test(l)){if(cur)ev.push(cur);cur=null}else if(cur){const m=l.match(/^(SUMMARY|DTSTART)[^:]*:(.*)$/i);if(m){if(m[1].toUpperCase()==="SUMMARY")cur.s=m[2].replace(/\\([,;\\])/g,"$1").replace(/\\n/gi," ");else cur.d=m[2]}}});
 const fd=d=>{const m=d.match(/^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2}))?/);if(!m)return d;const dt=new Date(+m[1],+m[2]-1,+m[3]);return dt.toLocaleDateString(undefined,{day:"numeric",month:"short",year:"numeric"})+(m[4]?" "+m[4]+":"+m[5]:"")};
 X.calF={name:f.name,n:ev.length,prev:ev.slice(0,3).map(e=>[e.s||"(no title)",fd(e.d)])};X.calMsg="";R()}).catch(()=>{X.calF={name:f.name,n:0,prev:[]};R()})}
function subAdd(){const el=$("calUrl"),v=(el?.value||"").trim();if(!/^(webcal|https?):\/\/[^\s]+$/i.test(v)){X.calMsg="Use a webcal:// or https:// link to an .ics file.";R();focus("calUrl");return}
 let n="Calendar";try{n=new URL(v.replace(/^webcal:/i,"https:")).hostname}catch(_){}X.subs=[...X.subs,{n:n.slice(0,80),u:v.slice(0,300),on:true}];X.calMsg="Subscribed. It refreshes when the app opens.";save();R()}
function calBody(){const tabs=segX("ct",[["import","Import"],["sub","Subscribe"],["export","Export"]],X.calTab,"Calendar files");
 if(X.calTab==="import")return tabs+`<label class="dropi" for="icsFile" style="margin-top:12px"><input type="file" id="icsFile" accept=".ics,.ical,text/calendar"><b>${X.calF?esc(X.calF.name):"Choose an .ics file or drop it here"}</b><span class="n" style="white-space:normal">${X.calF?`${full(X.calF.n)} events found`:"From Google Calendar, Outlook, Apple Calendar or a university timetable. Read on this device."}</span></label>${X.calF?"":`<button type="button" class="btn sm" data-x="icssample" style="margin-bottom:10px">Try a sample file</button>`}
 ${X.calF&&X.calF.prev.length?`<div class="pvw"><table class="pv"><thead><tr><th>Event</th><th>Starts</th></tr></thead><tbody>${X.calF.prev.map(r=>`<tr><td title="${esc(r[0])}">${esc(r[0])}</td><td>${esc(r[1])}</td></tr>`).join("")}</tbody></table></div>`:""}
 <div class="fld">Show them under${segX("cic",[["class","Classes"],["study","Study"],["personal","Personal"]],X.calCat,"Category")}</div><div class="opt"><span class="chk on"></span>Skip events already in your calendar</div>
 <div class="acts" style="margin-top:12px"><button class="btn pri" type="button" data-x="calimp" ${X.calF?"":"disabled"}>${X.calF?`Import ${fmt(X.calF.n)} events`:"Import"}</button>${X.calMsg?`<span class="n" role="status" style="white-space:normal">${esc(X.calMsg)}</span>`:""}</div>`;
 if(X.calTab==="sub")return tabs+`<div style="margin-top:12px">${X.subs.length?X.subs.map((s,i)=>`<div class="row"><button type="button" class="dkb" data-x="subt:${i}" aria-pressed="${s.on}" aria-label="Show ${esc(s.n)}"><span class="chk ${s.on?"on":""}"></span></button><span class="t" title="${esc(s.u)}">${esc(s.n)}<span class="n" style="display:block;overflow:hidden;text-overflow:ellipsis">${esc(s.u)}</span></span><button type="button" class="btn sm" data-x="subd:${i}">Remove</button></div>`).join(""):`<div class="empty">No subscriptions yet.</div>`}</div>
 <div class="fld" style="margin-top:12px">Add a calendar link<div class="urlr"><input id="calUrl" class="qcin" placeholder="webcal:// or https:// link to an .ics file" aria-label="Calendar link" autocomplete="off"><button class="btn" type="button" data-x="subadd">Subscribe</button></div></div>${X.calMsg?`<p class="n" role="status" style="margin:0 0 6px;white-space:normal">${esc(X.calMsg)}</p>`:""}<p class="n" style="margin:0;white-space:normal">Your device downloads the file when the app opens and every 6 hours while it's open. No server in between.</p>`;
 const mo=X.calR==="0"?24:Number(X.calR),off=(W.calOff||[]).length,cnt=Math.round(Math.max(N("events"),1)*0.7*30*mo*(X.calXS==="study"?0.3:X.calXS==="filt"?Math.max(0.1,1-off/4):1));
 return tabs+`<div class="fld" style="margin-top:12px">What to export${segX("cxs",[["all","Everything"],["filt","What the filters show"],["study","Study sessions and reviews"]],X.calXS,"What to export")}</div><div class="fld">Dates${segX("cxr",[["1","Next month"],["3","Next 3 months"],["0","Everything"]],X.calR,"Dates")}</div><div class="opt"><span class="chk on"></span>Include reviews placed by the scheduler</div><p class="n" style="margin:8px 0 0">${full(cnt)} events</p>
 ${X.calExp?`<div class="sync"><span class="dot"></span><div style="flex:1;min-width:0"><b>calendar.ics</b><div class="n" style="white-space:normal">Ready. In the app this saves to your device or cloud drive and opens in any calendar app.</div></div></div>`:""}<div class="acts" style="margin-top:12px"><button class="btn pri" type="button" data-x="calexp">Export ${fmt(cnt)} events</button></div>`}

/* ---------- overlays, buttons and lock ---------- */
const IC={search:'<svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M15.5 15.5 21 21" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>',bell:'<svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 16v-5a6 6 0 0 1 12 0v5l1.5 2h-15z" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round"/><path d="M10 20.5a2 2 0 0 0 4 0" fill="none" stroke="currentColor" stroke-width="2.2"/></svg>'};
function fabHtml(){if(lockOn())return "";const n=X.notifRead?0:notifs().length;return `<div class="fab"><button type="button" class="pri" data-x="ov:qc" aria-label="Quick capture" title="Quick capture">+</button></div><div class="fab fabt"><button type="button" class="navt" data-x="nav" aria-pressed="${!X.noNav}" aria-label="${X.noNav?"Show side menu":"Hide side menu"}" title="${X.noNav?"Show side menu":"Hide side menu"}"><svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="3" fill="none" stroke="currentColor" stroke-width="2.2"/><path d="M9 4v16" stroke="currentColor" stroke-width="2.2"/>${X.noNav?"":'<rect x="3" y="4" width="6" height="16" rx="2" fill="currentColor" opacity=".35"/>'}</svg></button><button type="button" data-x="ov:search" aria-label="Search" title="Search · Ctrl+K">${IC.search}</button><button type="button" data-x="ov:notif" aria-label="Notifications${n?", "+n+" new":""}" title="Notifications">${IC.bell}${n?`<span class="badge">${n}</span>`:""}</button></div>`}
function ovHtml(){if(!X.ov||lockOn())return "";let b="",lab="",cls="";const close=`<button class="btn sm" type="button" data-x="close">Close</button>`;
 if(X.ov==="search"){lab="Search";cls=" pal";b=`<div class="hd" style="margin-bottom:10px"><h2 style="font-size:1.35em">Search</h2>${close}</div><input id="srchIn" class="qcin" type="search" placeholder="Pages, topics, cards, tasks, books…" value="${esc(X.srchQ)}" aria-label="Search everything" autocomplete="off"><div id="srchRes" class="srch">${srchHtml()}</div><p class="n" style="margin:10px 0 0;white-space:normal">Open with <span class="kbd">Ctrl</span> <span class="kbd">K</span> or <span class="kbd">/</span> · <span class="kbd">↑</span> <span class="kbd">↓</span> to move · <span class="kbd">Enter</span> to open</p>`}
 else if(X.ov==="qc"){lab="Quick capture";const ph=(QCT.find(q=>q[0]===X.qcT)||QCT[0])[2];b=`<div class="hd" style="margin-bottom:10px"><h2 style="font-size:1.35em">Quick capture</h2>${close}</div>${segX("qct",QCT.map(q=>[q[0],q[1]]),X.qcT,"Type")}<input id="qcIn" class="qcin" style="margin-top:10px" placeholder="${esc(ph)}" aria-label="What to capture" autocomplete="off" maxlength="200"><p class="n" id="qcHint" aria-live="polite" style="margin:6px 0 0;white-space:normal;min-height:1.5em"></p><div class="acts" style="margin-top:6px"><button class="btn pri" type="button" data-x="qcsave">Save to inbox</button>${X.qcMsg?`<span class="n" role="status">${esc(X.qcMsg)}</span>`:""}</div>
 <div class="ih"><b>Inbox</b><span class="n">${fmt(X.inbox.length)}</span>${X.inbox.length?`<button class="btn sm" type="button" data-x="qcclr">Clear</button>`:""}</div>${X.inbox.length?X.inbox.slice(0,6).map(x=>`<div class="row"><span class="chip">${esc((QCT.find(q=>q[0]===x.k)||QCT[1])[1])}</span><span class="t" title="${esc(x.t)}">${esc(x.t)}</span></div>`).join("")+more(Math.min(X.inbox.length,6),X.inbox.length):`<div class="empty">Nothing waiting. Captured items wait here until you sort them.</div>`}<p class="n" style="margin:10px 0 0;white-space:normal">Also from the share menu, a home-screen widget, the watch and <span class="kbd">Ctrl</span> <span class="kbd">Shift</span> <span class="kbd">Space</span> on desktop.</p>`}
 else if(X.ov==="notif"){lab="Notifications";const L=notifs();b=`<div class="hd" style="margin-bottom:6px"><h2 style="font-size:1.35em">Notifications</h2><div class="acts"><button class="btn sm" type="button" data-go="settings">Settings</button>${close}</div></div>${sv("quiet",true)?`<p class="n" style="margin:0 0 6px">Quiet hours 22:00–07:00: nothing makes a sound then.</p>`:""}${L.length?L.map(([id,t,d,w,a])=>`<div class="row nrow"><span class="dot"></span><div style="flex:1;min-width:10em"><b>${esc(t)}</b><div class="n" style="white-space:normal">${esc(d)}</div></div><span class="n">${w}</span>${a?`<div class="acts">${a}</div>`:""}</div>`).join(""):`<div class="empty">You're all caught up.</div>`}<p class="n" style="margin:10px 0 0;white-space:normal">Every reminder is scheduled on this device, so it arrives even offline.</p>`}
 else if(X.ov==="cal"){lab="Calendar files";b=`<div class="hd" style="margin-bottom:10px"><h2 style="font-size:1.35em">Calendar files</h2>${close}</div>${calBody()}`}
 return `<div class="scrim2" data-x="close"></div><div class="dlg ovl${cls}" role="dialog" aria-modal="true" aria-label="${lab}"${ca("ov-"+X.ov,lab)}>${b}</div>`}
const lockOn=()=>!!sv("lock",true)&&(X.locked||(sv("lockWhat","app")==="diary"&&W.screen==="diary"&&!X.diaryOk));
function lockHtml(){if(!lockOn())return "";const dia=!X.locked,la={"0":"right away","1":"1 minute","5":"5 minutes"}[sv("lockAfter","1")]||"1 minute";
 return `<div class="lock" role="dialog" aria-modal="true" aria-label="${dia?"Diary locked":"App locked"}"${ca("lock","Lock screen")}><span class="logo" style="width:48px;height:70px" role="img" aria-label="borrd logo"></span><h2 style="font-size:1.4em">${dia?"Your diary is locked":"borrd is locked"}</h2><button class="btn pri" type="button" data-x="unlock">Unlock with fingerprint or face</button><span class="n">or enter your PIN</span><div class="pind" aria-label="${X.pinBuf.length} of 4 digits">${[0,1,2,3].map(i=>`<i class="${X.pinBuf.length>i?"on":""}"></i>`).join("")}</div><div class="pinp">${["1","2","3","4","5","6","7","8","9","","0","del"].map(d=>d===""?"<span></span>":`<button type="button" data-x="pin:${d}" aria-label="${d==="del"?"Delete":d}">${d==="del"?"⌫":d}</button>`).join("")}</div>${dia?`<button class="btn sm" type="button" data-go="today">Back to Today</button>`:""}<p class="n" style="white-space:normal;max-width:24em;margin:0">Any 4 digits unlock the wireframe. The real app locks again ${la==="right away"?"as soon as it goes to the background":"after "+la+" in the background"}.</p></div>`}
window.__wfHtml=()=>{initW();applyStyle();if(W.screen!=="diary")X.diaryOk=false;return fabHtml()+ovHtml()+lockHtml()};


/* ---------- review session: cards, then topics ---------- */
const RVM=[["blurt","Write it down"],["quiz","Quiz"],["notes","Re-read notes"],["rate","Just rate it"]],RVMIN={blurt:10,quiz:8,notes:6,rate:1};
const fmtMin=m=>m>=60?Math.floor(m/60)+" h"+(m%60?" "+m%60+" min":""):m+" min";
function rvTopics(){const n=Math.min(N("topics"),Math.ceil(N("due")/3));return Array.from({length:Math.min(n,8)},(_,i)=>({i,name:pick(i+4,TOP,TOPL),ago:[1,3,7,16,2,5,9,12][i],m:X.rvMeth[i]||RVM[i%4][0],tot:n}))}
const rvNotes=t=>`<ul class="rvn">${["Key definition","Main rule or formula","A worked example","A common mistake"].map((x,j)=>`<li><b>${x}</b><span class="line" style="width:${[80,65,90,55][j]}%"></span></li>`).join("")}</ul>`;
const rvQuiz=t=>{const s=t.name.split(/[,:]/)[0];return [[`What is the main idea of ${s}?`,"Check: the key definition in your notes"],[`Give one example of ${s} in use.`,`Check: the worked example from ${dayStr(addD(-t.ago),{day:"numeric",month:"short"})}`],["What mistake did you flag last time?","Check: the common mistake in your notes"]]};
const rvGrades=t=>`<div class="grades">${[["Again","tomorrow"],["Hard","3 days"],["Good","8 days"],["Easy","3 weeks"]].map(([g,n])=>`<button type="button" data-x="rvg:${t.i}|${g}">${g}<small>${n}</small></button>`).join("")}</div>`;
function rvRun(t,T){const k=T.findIndex(x=>x.i===t.i);let b;
 if(X.rvStep==="prompt"){
  if(t.m==="blurt")b=`<p style="margin:0 0 8px">Write down everything you remember about <b>${esc(t.name)}</b>. Don't look at your notes yet.</p><textarea id="rvTa" class="qcin rvta" rows="7" placeholder="Key ideas, formulas, examples…" aria-label="What you remember">${esc(X.rvTxt)}</textarea><button class="btn pri" type="button" data-x="rvc" style="margin-top:10px">Compare with my notes</button>`;
  else if(t.m==="quiz")b=`<p style="margin:0 0 8px">Answer each one in your head, then check.</p>${rvQuiz(t).map((q,j)=>`<div class="row"><span class="n">${j+1}</span><span class="t rvw">${esc(q[0])}</span></div>`).join("")}<button class="btn pri" type="button" data-x="rvc" style="margin-top:10px">Show answers</button>`;
  else if(t.m==="notes")b=`<p style="margin:0 0 8px">Re-read your notes from ${esc(dayStr(addD(-t.ago),{day:"numeric",month:"short"}))}, then look away and say the main points out loud.</p>${rvNotes(t)}<button class="btn pri" type="button" data-x="rvc" style="margin-top:10px">I've re-read them</button>`;
  else b=`<p style="margin:0 0 8px">How well do you still know <b>${esc(t.name)}</b>?</p>`+rvGrades(t)}
 else b=(t.m==="blurt"?`<div class="rvcmp"><div><div class="n">What you wrote</div><div class="fld"><div class="in rvw" style="white-space:pre-wrap;color:var(--ink);min-height:120px">${X.rvTxt?esc(X.rvTxt):"(nothing written)"}</div></div></div><div><div class="n">Your notes</div>${rvNotes(t)}</div></div>`:t.m==="quiz"?rvQuiz(t).map((q,j)=>`<div class="row" style="flex-wrap:wrap"><span class="n">${j+1}</span><span class="t rvw">${esc(q[0])}</span><span class="n rvw" style="flex:1 1 100%;padding-left:1.4em">${esc(q[1])}</span></div>`).join(""):`<p style="margin:0">Did you get the main points?</p>`)+`<p style="margin:14px 0 4px"><b>How did it go?</b></p>`+rvGrades(t);
 return `<section class="blk"${ca("run","Topic review")}><h3><span>Topic ${k+1} of ${T.length} · ${esc(t.name)}</span><button class="btn sm" type="button" data-x="rvx">← All topics</button></h3><div class="prog"><i style="width:${(k+1)/T.length*100}%"></i></div><div class="fld">How to review it${segX("rvm",RVM.map(([v,l])=>[t.i+"|"+v,l]),t.i+"|"+t.m,"How to review it")}</div>${b}</section>`}
W.SCR.review=()=>{const due=N("due"),T=rvTopics(),left=T.filter(t=>!X.rvDone.includes(t.i)),cm=due?Math.max(1,Math.round(due*0.15)):0,tm=left.reduce((a,t)=>a+RVMIN[t.m],0),nx=left[0];
 const hd=`<div class="hd"${ca("header","Review session header")}><h2>Review session</h2><span class="n">about ${fmtMin(cm+tm)} in total</span></div>`;
 if(X.rvCur>=0){const t=T.find(x=>x.i===X.rvCur);if(t)return hd+rvRun(t,T)}
 const cards=`<section class="blk"${ca("cards","Part 1: flashcards")}><h3><span>Flashcards</span><span class="n" style="flex:none">${due?"about "+fmtMin(cm):""}</span></h3>${due?`<div class="kv"><div><span class="big acc" title="${full(due)}">${fmt(due)}</span><small>cards due</small></div><div><span class="big" title="${full(N("overdue"))}">${fmt(N("overdue"))}</span><small>overdue</small></div></div><p class="n" style="margin:10px 0 0;white-space:normal">The quick part: see the question, show the answer, grade it.</p><button class="btn pri" type="button" data-go="cards" data-crev style="margin-top:12px;width:100%;min-height:52px">Start cards</button>`:`<div class="empty">No cards due today.</div>`}</section>`;
 const topics=`<section class="blk"${ca("topics","Part 2: topics")}><h3><span>Topics you studied</span><span class="n" style="flex:none">${T.length?`${left.length} left · about ${fmtMin(tm)}`:""}</span></h3>${T.length?`<p class="n" style="margin:0 0 6px;white-space:normal">From your study log, fading now. Recall what you can, compare with your notes, then grade it like a card.</p>`+T.map(t=>{const d=X.rvDone.includes(t.i);return `<div class="row rvr${d?" done":""}"><span class="chk${d?" on":""}" aria-hidden="true"></span><span class="t" title="${esc(t.name)}">${esc(t.name)}<span class="n" style="display:block;white-space:normal">${t.ago} d ago · ${RVM.find(m=>m[0]===t.m)[1]} · ${RVMIN[t.m]} min</span></span>${d?`<span class="n">${esc(X.rvGr[t.i]||"Done")}</span>`:`<button class="btn sm${nx&&nx.i===t.i?" pri":""}" type="button" data-x="rvs:${t.i}">Start</button>`}</div>`}).join("")+more(T.length,T[0].tot):`<div class="empty">Nothing to revisit. Topics show up here when their recall starts to drop.</div>`}</section>`;
 return hd+(X.rvMsg?`<p class="sync" role="status" style="margin:0 0 14px"><span class="dot"></span>${esc(X.rvMsg)}</p>`:"")+`<div class="two">${cards}${topics}</div>`};

/* ---------- planning style and today's list ---------- */
W.BN.todo="Today's list";
function todoItems(){const L=[],due=N("due"),T=rvTopics();
 if(N("exams")&&examD(0)<=7)L.push({id:"ex0",t:`Prepare for the ${examName(0)} exam`,m:30,tag:"Exam",go:"exam"});
 if(due)L.push({id:"cards",t:`Review ${fmt(due)} flashcards`,m:Math.max(1,Math.round(due*0.15)),tag:"Review",go:"cards",crev:1});
 T.filter(t=>!X.rvDone.includes(t.i)).slice(0,2).forEach(t=>L.push({id:"tp"+t.i,t:`Revisit ${t.name}`,s:RVM.find(m=>m[0]===t.m)[1].toLowerCase(),m:RVMIN[t.m],tag:"Review",go:"review"}));
 const tk=Math.min(Math.max(0,N("tasks")-N("done")),4);for(let i=0;i<tk;i++)L.push({id:"tk"+i,t:pick(N("done")+i,TASK,W.TASKL||TASK),m:[20,10,30,15][i],tag:"Task"});
 if(X.planOn&&X.planT.length)L.push({id:"ps",t:`Study ${pick(X.planT.slice().sort((a,b)=>a-b)[0],TOP,TOPL)}`,m:X.planLen,tag:"Plan",go:"plan"});
 const h=Math.ceil(N("habits")*0.4);if(h)L.push({id:"hab",t:`${h} habit${h>1?"s":""} left today`,m:Math.max(5,h*5),tag:"Habit",go:"habits"});
 return L.filter(x=>!X.tdLater.includes(x.id))}
W.BLK.todo=()=>{const all=todoItems(),fx=Array.from({length:Math.min(perD(0),4)},(_,j)=>`${String(8+j*3).padStart(2,"0")}:00 ${pick(j,EV,EVL)}`),lim=X.tdH==="all"?1e9:+X.tdH;let acc=0;const show=[],rest=[];
 all.forEach(x=>{if(X.tdDone.includes(x.id)){show.push(x);return}if(acc+x.m<=lim){acc+=x.m;show.push(x)}else rest.push(x)});
 return `<h3><span>Today's list</span><span class="n" style="flex:none">${acc?fmtMin(acc)+" left":"all done"}</span></h3>${fx.length?`<p class="n" style="margin:0 0 8px;white-space:normal">Fixed today: ${fx.map(esc).join(" · ")}</p>`:""}<div class="fld" style="margin-bottom:4px">Time I have today${segX("tdh",[["30","30 min"],["60","1 h"],["120","2 h"],["all","All of it"]],X.tdH,"Time I have today")}</div>
 ${show.length?show.map(x=>{const d=X.tdDone.includes(x.id);return `<div class="row tdr${d?" done":""}"><button type="button" class="dkb" data-x="td:${x.id}" aria-pressed="${d}" aria-label="${d?"Not done":"Done"}: ${esc(x.t)}"><span class="chk${d?" on":""}"></span></button><div class="tdm"><span class="tdt">${x.go&&!d?`<button type="button" class="lnk" data-go="${x.go}"${x.crev?" data-crev":""}>${esc(x.t)}</button>`:esc(x.t)}</span><div class="tdx"><span class="chip">${x.tag}</span><span class="n">${x.m} min${x.s?" · "+esc(x.s):""}</span>${d?"":`<button type="button" class="btn sm" data-x="tdl:${x.id}" title="Move to tomorrow">Not today</button>`}</div></div></div>`}).join(""):`<div class="empty">Nothing on the list for today.</div>`}
 ${rest.length?`<div class="more">${rest.length} more don't fit in ${fmtMin(lim)}, so they move to tomorrow</div>`:""}${X.tdLater.length?`<button class="btn sm" type="button" data-x="tdu" style="margin-top:8px">Bring back ${X.tdLater.length} moved to tomorrow</button>`:""}`};
function setPst(v){X.pst=v;if(W.size&&!W.size.todo)W.size.todo="M";if(!W.order.includes("todo"))W.order=["todo",...W.order];
 if(v==="timeline"){if(!W.hid.includes("todo"))W.hid=[...W.hid,"todo"];W.hid=W.hid.filter(b=>b!=="agenda")}
 else{W.order=["todo",...W.order.filter(b=>b!=="todo")];W.hid=W.hid.filter(b=>b!=="todo"&&(v==="both"||b!=="agenda"));if(v==="list"&&!W.hid.includes("agenda"))W.hid=[...W.hid,"agenda"]}}

/* ---------- styles (from the Chronos replica) ---------- */
const mk=(n,desc,l,d)=>({n,desc,l,d});
const T8=(card,bg,side,mut,bd,tx,mt,pr,opr,ac,fb,fd,r1,r2,r3,bw,sh)=>({card,bg,side,mut,bd,tx,mt,pr,opr,ac,fb,fd,r:[r1,r2,r3],bw,sh});
const STY={
 wire:mk("Classic","The original navy and pink look",T8("#ffffff","#ffffff","#f2f4f8","#f2f4f8","#c9d0de","#0b1f4b","#5b6782","#e0115f","#ffffff","#0b1f4b","Red Hat Text","Red Hat Display",5,10,14,1.5,"none"),T8("#0f1a38","#0f1a38","#16224a","#16224a","#2a3760","#e8ecf6","#9aa6c4","#e0115f","#ffffff","#e8ecf6","Red Hat Text","Red Hat Display",5,10,14,1.5,"none")),
 minimalSlate:mk("Minimal","Stone greys and graphite, lots of space, thin borders and no visual noise",T8("#ffffff","#fafaf9","#f5f5f4","#f0efed","#e7e5e4","#1c1917","#57534e","#44403c","#ffffff","#78716c","Inter","Inter",6,8,12,1,"none"),T8("#1c1b1a","#0e0d0c","#151413","#262524","#2e2c2b","#f5f5f4","#a8a29e","#e7e5e4","#1c1917","#a8a29e","Inter","Inter",6,8,12,1,"none")),
 iosClean:mk("iOS style","Rounded groups, system blue and a crisp hierarchy",T8("#ffffff","#f2f2f7","#ebebf0","#e5e5ea","#d1d1d6","#1c1c1e","#5c5c60","#0062cc","#ffffff","#248a3d","Manrope","Manrope",10,16,20,0.6,"none"),T8("#1c1c1e","#000000","#111113","#2c2c2e","#38383a","#ffffff","#aeaeb2","#3898ff","#001429","#63e6e2","Manrope","Manrope",10,16,20,0.6,"none")),
 techOps:mk("Tech","Dense dashboard with monospaced type, cyan and terminal green",T8("#ffffff","#f0f4f8","#e6edf5","#e2e8f0","#cbd5e1","#0f172a","#475569","#0369a1","#ffffff","#059669","Geist","JetBrains Mono",4,4,8,1,"none"),T8("#121926","#080c12","#0d131d","#1a2436","#24344d","#f1f5f9","#94a3b8","#22d3ee","#042f3d","#34d399","Geist","JetBrains Mono",4,4,8,1,"none")),
 warmStudio:mk("Terracotta","Clay and amber on a cream ground, soft corners and quiet reading",T8("#fffaf5","#faf1e8","#f3e4d4","#f1e2d1","#e2c9ae","#2b1a10","#6b4f3a","#b4471c","#ffffff","#b7791f","Nunito","Nunito",10,14,20,1,"soft"),T8("#241811","#150d08","#1c130d","#33231a","#4a3324","#fbeee2","#d2b49c","#f08a4b","#2b0f02","#f2c14e","Nunito","Nunito",10,14,20,1,"soft")),
 brutalist:mk("Brutalist","Bold black outlines on warm sand, hard shadows, orange and red",T8("#fffdf5","#fdf0d5","#fbe6bd","#f8dfae","#09090b","#09090b","#4a3b2a","#ea580c","#09090b","#dc2626","Space Grotesk","Space Grotesk",0,0,0,2,"hard"),T8("#1c1410","#0f0a07","#17100c","#2a1d15","#fb923c","#fff7ed","#fed7aa","#fb923c","#1c0a00","#f87171","Space Grotesk","Space Grotesk",0,0,0,2,"hard")),
 playful:mk("Rosewood","Deep rose and burgundy with amber, calm corners and clean type",T8("#fffafa","#fbf3f3","#f5e6e6","#f3e3e3","#e5c9cc","#2a1216","#6b4248","#9f1239","#ffffff","#c2410c","Manrope","Sora",8,12,16,1,"soft"),T8("#261416","#160b0d","#1d1012","#341c20","#4d2a30","#fdf2f3","#e0b4ba","#fb7185","#2a0510","#fdba74","Manrope","Sora",8,12,16,1,"soft")),
 aurora:mk("Aurora","Deep dark ground with a translucent violet and cyan glow",T8("#ffffff","#f3f4fc","#e8eafa","#e4e7f7","#c7cee8","#11183c","#4b5580","#6d28d9","#ffffff","#0284c7","Geist","Sora",8,12,16,1,"soft"),T8("#121a36","#070b1a","#0c1229","#1b254b","#2a386b","#f1f5ff","#a5b4fc","#a78bfa","#14082e","#38bdf8","Geist","Sora",8,12,16,1,"soft")),
 highContrast:mk("High contrast","Maximum contrast (7:1 or more), strong focus and very legible type",T8("#ffffff","#ffffff","#f2f2f2","#e6e6e6","#000000","#000000","#262626","#000000","#ffffff","#404040","Atkinson Hyperlegible","Atkinson Hyperlegible",6,8,12,2,"none"),T8("#0d0d0d","#000000","#0a0a0a","#1a1a1a","#ffffff","#ffffff","#e5e5e5","#ffffff","#000000","#d4d4d4","Atkinson Hyperlegible","Atkinson Hyperlegible",6,8,12,2,"none"))};
const STYK=["wire","minimalSlate","highContrast","iosClean","techOps","aurora","warmStudio","brutalist","playful"],FONTS=["Red Hat Text","Inter","Manrope","Geist","Nunito","Space Grotesk","Fredoka","Sora","Atkinson Hyperlegible","JetBrains Mono"];
const PROPS=["--panel","--sbg","--side","--ink","--mute","--line","--fill","--fill2","--acc","--ac2","--opr","--accs","--fb","--fd","--r1","--r2","--r3","--rt","--bw","--shc"];
function isDark(){const th=sv("theme","system");if(th==="dark")return true;if(th==="light")return false;const r=document.documentElement.dataset.theme;if(r==="dark")return true;if(r==="light")return false;return matchMedia("(prefers-color-scheme: dark)").matches}
function onAcc(hex){const n=parseInt(hex.slice(1),16),r=n>>16&255,g=n>>8&255,b=n&255,L=(.2126*r+.7152*g+.0722*b)/255;return L>.6?"#000000":"#ffffff"}
function applyStyle(){const f=$("frame");if(!f)return;if(X.noNav)f.dataset.nonav="";else delete f.dataset.nonav;const sel=$("styleSel");if(sel)sel.value=X.sty;const custom=X.cAcc||X.cFont||X.cRad!=="1";
 if(X.sty==="wire"&&!custom){PROPS.forEach(p=>f.style.removeProperty(p));delete f.dataset.wsty;delete f.dataset.wdk;return}
 const dk=isDark(),t=(STY[X.sty]||STY.wire)[dk?"d":"l"],rf=Number(X.cRad)||0,acc=X.cAcc||t.pr,fb=X.cFont||t.fb,fd=X.cFont||t.fd;
 const v={"--panel":t.card,"--sbg":t.bg,"--side":t.side,"--ink":t.tx,"--mute":t.mt,"--line":t.bd,"--fill":t.mut,"--fill2":`color-mix(in srgb,${t.bd} 55%,${t.mut})`,"--acc":acc,"--ac2":t.ac,"--opr":X.cAcc?onAcc(X.cAcc):t.opr,"--accs":`color-mix(in srgb,${acc} 16%,${t.card})`,"--fb":`"${fb}"`,"--fd":`"${fd}"`,"--r1":t.r[0]*rf+"px","--r2":t.r[1]*rf+"px","--r3":t.r[2]*rf+"px","--rt":t.r[2]*rf?"999px":"0px","--bw":t.bw+"px","--shc":t.sh==="hard"?`4px 4px 0 ${t.bd}`:t.sh==="soft"?"0 1px 2px #0000000d,0 6px 16px #00000012":"none"};
 Object.entries(v).forEach(([k,x])=>f.style.setProperty(k,x));f.dataset.wsty=X.sty;f.dataset.wdk=dk?"1":""}
function styleSec(top){const sw=s=>[s.l.pr,s.l.ac,s.l.tx,s.l.bg].map(c=>`<i style="background:${c}"></i>`).join(""),cust=X.sty!=="wire"||X.cAcc||X.cFont||X.cRad!=="1",cur=(STY[X.sty]||STY.wire)[isDark()?"d":"l"].pr;
 return `<section class="blk sty"${ca("appearance","Appearance and style")}><h3><span>Appearance and style</span>${cust?`<button class="btn sm" type="button" data-x="styreset">Reset style</button>`:""}</h3>${top?`<div class="styc" style="margin:0 0 14px">${top}</div>`:""}<div class="fld" style="margin-bottom:6px">Style</div><div class="stys" role="group" aria-label="Style">${STYK.map(k=>`<button type="button" class="stybtn${X.sty===k?" on":""}" data-x="sty:${k}" title="${STY[k].desc}" aria-pressed="${X.sty===k}"><span class="sw" aria-hidden="true">${sw(STY[k])}</span><b>${STY[k].n}</b></button>`).join("")}</div>
 <div class="styc"><div class="fld">Accent colour<div class="acts"><input type="color" id="styAcc" value="${X.cAcc||cur}" aria-label="Accent colour"><button class="btn sm" type="button" data-x="styacc0" ${X.cAcc?"":"disabled"}>Use the style's colour</button></div></div>
 <div class="fld">Font<select id="styFont" class="qcin" aria-label="Font"><option value="">The style's font</option>${FONTS.map(f=>`<option value="${f}"${X.cFont===f?" selected":""}>${f}</option>`).join("")}</select></div>
 <div class="fld">Corners${segX("styr",[["0","Square"],["0.6","Small"],["1","Style default"],["1.6","Round"]],X.cRad,"Corners")}</div></div></section>`}
const PSTD={timeline:"Your day as time blocks. Study sessions and reviews get a time on the calendar.",list:"A to-do list for today with no clock times. Classes and other fixed events show as one line on top.",both:"Today's list on top, with the timeline below it."};
const planSec=()=>`<section class="blk"${ca("planning","Planning style")}><h3><span>Planning style</span></h3>${segX("pst",[["timeline","Timeline"],["list","List"],["both","Both"]],X.pst,"Planning style")}<p class="n" style="margin:8px 0 0;white-space:normal">${PSTD[X.pst]}</p><button class="btn sm" type="button" data-go="today" style="margin-top:10px">See it on Today</button></section>`;


/* ---------- watch and listen: subtitles, listening model, text scanner ---------- */
const MDL=[["Tu veux aller au marché demain matin ?","Do you want to go to the market tomorrow morning?"],["Oui, mais il faut se lever tôt.","Yes, but we have to get up early."],["Le pain y est toujours frais.","The bread there is always fresh."],["On pourrait flâner un peu après.","We could stroll around a bit afterwards."],["Bonne idée, je prendrai mon appareil photo.","Good idea, I'll bring my camera."],["Et on mange une crêpe en rentrant ?","And shall we eat a crêpe on the way home?"]];
const MDO="Le marché ouvre à sept heures. Les fruits sont frais et le pain sort du four.";
const MDK=new Set("tu veux aller au demain oui mais il faut se le y est toujours on un peu bonne idée je mon et une les à sont du".split(" "));
const MDD={tu:["you","pronoun"],veux:["want (vouloir)","verb"],aller:["to go","verb"],au:["to the","article"],marché:["market","noun, masculine"],demain:["tomorrow","adverb"],matin:["morning","noun, masculine"],oui:["yes",""],mais:["but",""],il:["it, he","pronoun"],faut:["is needed (il faut = we have to)","verb, falloir"],se:["oneself","pronoun"],lever:["to get up (se lever)","verb"],tôt:["early","adverb"],le:["the","article"],pain:["bread","noun, masculine"],y:["there","pronoun"],est:["is (être)","verb"],toujours:["always","adverb"],frais:["fresh","adjective"],on:["we, one","pronoun"],pourrait:["could (pouvoir)","verb, conditional"],flâner:["to stroll without a goal","verb"],un:["a, one","article"],peu:["a little","adverb"],après:["after, afterwards","adverb"],bonne:["good","adjective, feminine"],idée:["idea","noun, feminine"],je:["I","pronoun"],prendrai:["I will take (prendre)","verb, future"],mon:["my","possessive"],appareil:["device (appareil photo = camera)","noun, masculine"],photo:["photo","noun, feminine"],et:["and",""],mange:["eat (manger)","verb"],une:["a, one","article, feminine"],crêpe:["thin pancake","noun, feminine"],en:["while, in",""],rentrant:["going home (rentrer)","verb, present participle"],ouvre:["opens (ouvrir)","verb"],"à":["at, to",""],sept:["seven","number"],heures:["o'clock, hours","noun, feminine"],les:["the (plural)","article"],fruits:["fruit","noun, masculine"],sont:["are (être)","verb"],sort:["comes out (sortir)","verb"],du:["of the, from the","article"],four:["oven","noun, masculine"]};
let mdTimer=0;
const mdTok=s=>s.split(/(\s+)/).map(tk=>{const m=tk.match(/^([^\p{L}]*)([\p{L}'’-]*)([^\p{L}]*)$/u);return m&&m[2]?{p:m[1],w:m[2],q:m[3]}:{p:tk,w:"",q:""}});
const mdKnown=w=>MDK.has(w.toLowerCase());
const mdWords=s=>mdTok(s).map(t=>t.w?`${esc(t.p)}<button type="button" class="mdw${X.mdHl&&!mdKnown(t.w)?" new":""}${X.mdW===t.w.toLowerCase()?" on":""}" data-x="mw:${esc(t.w.toLowerCase())}">${esc(t.w)}</button>${esc(t.q)}`:esc(t.p)).join("");
function mdStats(){const all=MDL.flatMap(l=>mdTok(l[0]).filter(t=>t.w).map(t=>t.w.toLowerCase())),u=[...new Set(all)],kn=all.filter(w=>MDK.has(w)||X.mdSaved.includes(w)).length;return {pct:Math.round(kn/all.length*100),nw:u.filter(w=>!MDK.has(w)).length}}
function mdSubs(){const l=MDL[X.mdI],st=X.mdSt;if(st==="off")return `<span class="mdoff">Subtitles off</span>`;return `${st!=="trans"?`<div class="mdl1" lang="fr">${mdWords(l[0])}</div>`:""}${st==="both"||st==="trans"?`<div class="mdl2">${esc(l[1])}</div>`:""}`}
function mdPlayer(){const n=MDL.length,sec=12+X.mdI*4;return `<div class="mdscr"><span class="mdtag">${esc(X.mdFile||"Café et croissants · episode 4")}</span><div class="mdsub" id="mdSub">${mdSubs()}</div></div>
 <div class="mdbar" role="progressbar" aria-label="Position" aria-valuemin="1" aria-valuemax="${n}" aria-valuenow="${X.mdI+1}"><i style="width:${(X.mdI+1)/n*100}%"></i></div><div class="axis"><span>00:${String(sec).padStart(2,"0")} · line ${X.mdI+1} of ${n}</span><span>21:40</span></div>
 <div class="mdctl" role="group" aria-label="Playback"><button class="btn sm" type="button" data-x="mdp:-1" aria-label="Previous line">⏮</button><button class="btn pri" type="button" data-x="mdplay">${mdTimer?"Pause":"Play"}</button><button class="btn sm" type="button" data-x="mdp:1" aria-label="Next line">⏭</button><button class="btn sm${X.mdLoop?" pri":""}" type="button" data-x="mdloop" aria-pressed="${X.mdLoop}">Repeat line</button></div>`}
function mdPaint(){const p=$("mdPl");if(p)p.innerHTML=mdPlayer()}
function mdStop(){clearInterval(mdTimer);mdTimer=0}
function mdTick(){if(W.screen!=="media"||!$("mdPl")){mdStop();return}if(!X.mdLoop){if(X.mdI>=MDL.length-1){mdStop();mdPaint();return}X.mdI++}if(X.mdPause){mdStop()}mdPaint()}
function mdPlay(){if(mdTimer){mdStop();mdPaint();return}mdTimer=setInterval(mdTick,Math.round(2800/Number(X.mdSp)));mdPaint()}
W.SCR.media=()=>{const s=mdStats(),w=X.mdW,d=w&&MDD[w],line=MDL[X.mdI][0],hd=`<div class="hd"${ca("header","Watch and listen header")}><span class="sub">Learn a language from the shows, videos and podcasts you already like</span><h2>Watch and listen</h2><div class="acts">${segX("mdlang",[["fr","French"],["ja","Japanese"],["de","German"]],X.mdLang,"Language")}</div></div>`;
 const player=`<section class="blk"${ca("player","Player with subtitles")}><h3><span>Player</span><span class="n" style="flex:none">${X.mdLang==="fr"?"French":X.mdLang==="ja"?"Japanese (sample shows French)":"German (sample shows French)"}</span></h3><div id="mdPl">${mdPlayer()}</div>
 <div class="mdopt"><div class="fld">Subtitles${segX("mdst",[["target","French"],["both","French + English"],["trans","English"],["off","Off"]],X.mdSt,"Subtitles")}</div><div class="fld">Speed${segX("mdsp",[["0.75","0.75×"],["1","1×"],["1.25","1.25×"]],X.mdSp,"Speed")}</div></div>
 ${togX("mdpause",X.mdPause,"Pause after each line","Time to read the line or say it out loud yourself")}${togX("mdhl",X.mdHl,"Underline words you don't know yet","Based on your vocabulary and flashcards")}</section>`;
 const word=`<section class="blk"${ca("word","Word lookup")}><h3><span>${w?esc(w):"Tap a word"}</span>${d&&d[1]?`<span class="n" style="flex:none">${esc(d[1])}</span>`:""}</h3>${w?`<div class="big" style="font-size:1.5em">${esc(d?d[0]:"no entry in the offline dictionary")}</div><p class="pg" style="margin:8px 0 0;font-size:.9em">“${esc(line)}”</p><div class="acts" style="margin-top:12px">${X.mdSaved.includes(w)?`<span class="chip rv">saved</span>`:`<button class="btn pri sm" type="button" data-x="mdsave">Save word</button>`}<button class="btn sm" type="button" data-x="mdsent">Save sentence as a card</button><button class="btn sm" type="button" data-x="mdhear">Hear it</button></div>${X.mdMsg?`<p class="n" role="status" style="margin:8px 0 0;white-space:normal">${esc(X.mdMsg)}</p>`:""}`:`<div class="empty">Tap any word in the subtitles or in scanned text to see what it means. Saved words become flashcards with the audio clip and the sentence.</div>`}</section>`;
 const prog=`<section class="blk"${ca("progress","Episode progress")}><h3><span>This episode</span></h3><div class="kv"><div><span class="big acc">${s.pct}%</span><small>of the words you know</small></div><div><span class="big">${s.nw}</span><small>new words</small></div><div><span class="big">${X.mdSaved.length}</span><small>saved</small></div></div>${X.mdSaved.length?`<div class="tags" style="margin-top:10px">${X.mdSaved.map(x=>`<span class="tag">${esc(x)}</span>`).join("")}</div>`:""}<div class="acts" style="margin-top:12px"><button class="btn sm" type="button" data-go="words">Open vocabulary</button><button class="btn sm" type="button" data-go="cards" data-crev ${X.mdSaved.length?"":"disabled"}>Practise saved words</button></div><p class="n" style="margin:10px 0 0;white-space:normal">Around 95% known words is the sweet spot: easy to follow, still a few new ones to learn.</p></section>`;
 const src=`<section class="blk"${ca("sources","Where it works")}><h3><span>Where it works</span></h3>
 <label class="srow mdsrc" for="mdFile"><input type="file" id="mdFile" accept="video/*,audio/*,.srt,.vtt" class="vh"><span class="ico">F</span><span class="t">Video or audio file${X.mdFile?`<span class="n" style="display:block">Now playing: ${esc(X.mdFile)}</span>`:`<span class="n" style="display:block;white-space:normal">With its subtitles (.srt, .vtt), or the listening model writes them</span>`}</span><span class="btn sm">Open</span></label>
 <div class="srow"><span class="ico">L</span><span class="t">Link to a video or podcast<span class="n" style="display:block;white-space:normal">YouTube, podcast feeds and other pages with media</span></span></div>
 <div class="srow"><span class="ico">B</span><span class="t">Browser extension<span class="n" style="display:block;white-space:normal">Dual subtitles and word lookup on streaming sites</span></span></div>
 <div class="srow"><span class="ico">D</span><span class="t">Anything playing on the computer<span class="n" style="display:block;white-space:normal">Live captions from system audio on Windows, macOS and Linux</span></span></div></section>`;
 const scan=`<section class="blk"${ca("scan","Scan text")}><h3><span>Scan text</span><span class="n" style="flex:none">text recognition</span></h3><label class="dropi" for="ocrFile"><input type="file" id="ocrFile" accept="image/*,application/pdf"><b>${X.ocrName?esc(X.ocrName):"Take or choose a photo, screenshot or PDF page"}</b><span class="n" style="white-space:normal">Menus, signs, book pages, comics or game screens. Read on this device.</span></label>${X.ocrUrl?`<img class="ocrimg" src="${X.ocrUrl}" alt="Your scanned image">`:""}${X.ocrOn?`<div class="n" style="margin:8px 0 4px">Text found${X.ocrUrl?" (sample text: this wireframe doesn't run the model)":""}</div><div class="mdl1 ocrt" lang="fr">${mdWords(MDO)}</div><div class="acts" style="margin-top:10px"><button class="btn sm pri" type="button" data-x="ocrcards">Make cards from new words</button><button class="btn sm" type="button" data-x="ocrcopy">Copy text</button><button class="btn sm" type="button" data-x="ocrtr">${X.ocrTr?"Hide translation":"Translate"}</button></div>${X.ocrTr?`<p class="n" style="margin:8px 0 0;white-space:normal">The market opens at seven o'clock. The fruit is fresh and the bread comes out of the oven.</p>`:""}`:`<button class="btn sm" type="button" data-x="ocrsample">Try a sample</button>`}${X.ocrMsg?`<p class="n" role="status" style="margin:8px 0 0;white-space:normal">${esc(X.ocrMsg)}</p>`:""}</section>`;
 return hd+`<div class="two">${player}${word}</div><div class="two" style="margin-top:16px">${prog}${scan}</div><div style="margin-top:16px">${src}</div>`};
const modelsSec=()=>`<section class="blk"${ca("models","On-device models")}><h3><span>On-device models</span></h3>
 <div class="row"><span class="t">Text recognition<span class="n" style="display:block;white-space:normal">Latin and Japanese scripts · 24 MB</span></span><span class="chip">downloaded</span></div>
 <div class="row" style="flex-wrap:wrap"><span class="t">Listening (speech to text)<span class="n" style="display:block;white-space:normal">Writes subtitles when a video has none, and live captions</span></span></div>
 ${segX("stt",[["s","Small · 75 MB"],["m","Medium · 470 MB"],["l","Large · 1.5 GB"]],X.stt,"Listening model size")}<p class="n" style="margin:6px 0 8px;white-space:normal">Bigger models are more accurate but slower and use more battery.</p>
 <div class="row"><span class="t">Translation and dictionaries<span class="n" style="display:block;white-space:normal">French, Japanese, German · 120 MB</span></span><button class="btn sm" type="button" data-go="words">Manage</button></div>
 ${togX("gpu",X.gpu,"Use the graphics chip when there is one","Faster captions on most laptops and recent phones")}<p class="n" style="margin:8px 0 0;white-space:normal">Every model runs on your device. Audio, video and images never leave it.</p></section>`;

/* ---------- wrap existing screens ---------- */
if(W.SCR.calendar){const c0=W.SCR.calendar;W.SCR.calendar=()=>c0().replace('<button class="btn pri" type="button">+ Event</button>','<button class="btn" type="button" data-x="ov:cal">Import or subscribe</button><button class="btn pri" type="button">+ Event</button>')}
if(W.SCR.settings){const s0=W.SCR.settings;W.SCR.settings=()=>{let h=s0();const lw=sv("lockWhat","app"),la=sv("lockAfter","1");
 const sb=(k,o,lab,cur)=>`<div class="fld">${lab}<div class="seg" role="group" aria-label="${lab}">${o.map(([v,l])=>`<button type="button" data-st="${k},${v}" class="${cur===v?"on":""}" aria-pressed="${cur===v}">${l}</button>`).join("")}</div></div>`;
 if(sv("lock",true))h=h.replace("Fingerprint, face or PIN</span></span></button>",m=>m+`<div class="lopts">${sb("lockWhat",[["app","Whole app"],["diary","Diary only"]],"What to lock",lw)}${sb("lockAfter",[["0","Right away"],["1","After 1 min"],["5","After 5 min"]],"Lock again in the background",la)}<button class="btn sm" type="button" data-x="lock">${lw==="diary"?"Lock the diary now":"Lock now"}</button></div>`);
 h=h.replace("Scheduled on the device, so they work offline.</p>",m=>m+`<button class="btn sm" type="button" data-x="ov:notif" style="margin-top:10px">Preview notifications</button>`);
 const am=h.match(/<section class="blk" data-c="settings\/appearance"[^>]*>[\s\S]*?<\/h3>([\s\S]*?)<\/section>/);if(am)h=h.replace(am[0],()=>styleSec(am[1]));
 h=h.replace("Version 0.1 · wireframe</p></section></div>",()=>"Version 0.1 · wireframe</p></section>"+(am?"":styleSec(""))+planSec()+modelsSec()+"</div>");h=h.replace('data-go="sync">Open sync</button>',m=>m+`<button class="btn sm" type="button" data-x="ov:cal">Calendar files</button>`);return h}}

if(W.BLK.review){const b0=W.BLK.review;W.BLK.review=()=>b0().replace('data-go="cards" data-crev','data-go="review"').replace('>Start review<','>Start review session<')}
if(W.BLK.recap){const b0=W.BLK.recap;W.BLK.recap=()=>b0().replace('data-go="log" style="margin-top:12px">Open study log','data-go="review" style="margin-top:12px">Review these topics')}
{const BAR=`<div class="mbar"><span class="logo" aria-hidden="true"></span><span class="wm" aria-label="borrd">bor<span class="wm-r">r</span>d</span></div>`;Object.keys(W.SCR).forEach(k=>{const f=W.SCR[k];W.SCR[k]=()=>BAR+f()})}
/* ---------- events ---------- */
function focus(id){if(!id)return;setTimeout(()=>{const el=$(id);if(el){el.focus();try{el.setSelectionRange(el.value.length,el.value.length)}catch(_){}}},0)}
function openOv(k){X.ov=k;X.qcMsg="";X.calMsg="";if(k==="notif")X.notifRead=true;if(k==="search")X.srchI=0;R();focus(k==="search"?"srchIn":k==="qc"?"qcIn":null)}
function unlock(){X.locked=false;X.diaryOk=true;X.pinBuf="";R()}
const tg=(a,v)=>a.includes(v)?a.filter(x=>x!==v):[...a,v];
function act(a,v){switch(a){
 case "ov":openOv(v);return;
 case "close":X.ov="";X.qcMsg="";break;
 case "qct":X.qcT=v;X.qcMsg="";R();focus("qcIn");save();return;
 case "qcsave":qcSave();return;
 case "qcclr":X.inbox=[];break;
 case "snz":X.snz=[...X.snz,v];break;
 case "sr":X.statsR=v;break;
 case "map":X.mapOpen=!(X.mapOpen&&X.mapSel===v);X.mapSel=v;break;
 case "mapx":X.mapOpen=false;break;
 case "ex":X.examI=+v;break;
 case "exon":X.examOn={...X.examOn,[v]:!X.examOn[v]};break;
 case "ext":X.examTgt=v;break;
 case "cram":X.cram=!X.cram;break;
 case "pt":X.planT=tg(X.planT,+v);X.planAdded=false;break;
 case "ph":X.planH=+v;X.planAdded=false;break;
 case "pd":X.planDays=tg(X.planDays,+v);X.planAdded=false;break;
 case "pl":X.planLen=+v;X.planAdded=false;break;
 case "ptm":X.planTime=v;X.planAdded=false;break;
 case "pgen":X.planOn=true;X.planAdded=false;break;
 case "padd":X.planAdded=true;break;
 case "lock":if(sv("lockWhat","app")==="diary"){X.diaryOk=false}else X.locked=true;X.pinBuf="";X.ov="";break;
 case "unlock":unlock();return;
 case "pin":if(v==="del")X.pinBuf=X.pinBuf.slice(0,-1);else if(X.pinBuf.length<4)X.pinBuf+=v;if(X.pinBuf.length===4){unlock();return}break;
 case "ct":X.calTab=v;X.calMsg="";X.calExp=false;break;
 case "icssample":X.calF={name:"timetable-spring.ics",n:64,prev:[["Thermodynamics lecture","8 Feb 2027 08:00"],["Linear algebra tutorial","9 Feb 2027 14:00"],["Organic chemistry lab","10 Feb 2027 09:30"]]};break;
 case "cic":X.calCat=v;break;
 case "calimp":if(X.calF){X.calMsg=`Imported ${full(X.calF.n)} events under ${{class:"Classes",study:"Study",personal:"Personal"}[X.calCat]}.`;X.calF=null}break;
 case "subt":X.subs=X.subs.map((s,i)=>i===+v?{...s,on:!s.on}:s);break;
 case "subd":X.subs=X.subs.filter((s,i)=>i!==+v);break;
 case "subadd":subAdd();return;
 case "cxs":X.calXS=v;X.calExp=false;break;
 case "cxr":X.calR=v;X.calExp=false;break;
 case "calexp":X.calExp=true;break;
 case "wrev":X.watchRev=true;break;
 case "mw":X.mdW=v;X.mdMsg="";break;
 case "mdp":mdStop();X.mdI=Math.max(0,Math.min(MDL.length-1,X.mdI+(+v)));break;
 case "mdplay":mdPlay();return;
 case "mdloop":X.mdLoop=!X.mdLoop;break;
 case "mdst":X.mdSt=v;break;
 case "mdsp":X.mdSp=v;if(mdTimer){mdStop();mdPlay()}break;
 case "mdpause":X.mdPause=!X.mdPause;break;
 case "mdhl":X.mdHl=!X.mdHl;break;
 case "mdlang":X.mdLang=v;break;
 case "mdsave":if(X.mdW&&!X.mdSaved.includes(X.mdW))X.mdSaved=[...X.mdSaved,X.mdW];X.mdMsg="Saved. It becomes a flashcard with this sentence and its audio clip.";break;
 case "mdsent":X.mdMsg="Sentence saved as a card: listen to the clip, then say what it means.";break;
 case "mdhear":X.mdMsg="Plays the word as said in the video, then a slow version.";break;
 case "ocrsample":X.ocrOn=true;X.ocrMsg="";break;
 case "ocrtr":X.ocrTr=!X.ocrTr;break;
 case "ocrcards":{const nw=[...new Set(mdTok(MDO).filter(t=>t.w&&!mdKnown(t.w)).map(t=>t.w.toLowerCase()))].filter(w=>!X.mdSaved.includes(w));X.mdSaved=[...X.mdSaved,...nw];X.ocrMsg=nw.length?`Made ${nw.length} cards: ${nw.join(", ")}.`:"Every new word here is already saved.";break}
 case "ocrcopy":try{navigator.clipboard.writeText(MDO).then(()=>{X.ocrMsg="Text copied.";R()},()=>{X.ocrMsg="Couldn't copy here. Select the text instead.";R()})}catch(_){X.ocrMsg="Couldn't copy here. Select the text instead."}return;
 case "stt":X.stt=v;break;
 case "gpu":X.gpu=!X.gpu;break;
 case "rvs":X.rvCur=+v;X.rvStep="prompt";X.rvTxt="";X.rvMsg="";save();R();focus("rvTa");return;
 case "rvm":{const [i,m]=v.split("|");X.rvMeth={...X.rvMeth,[i]:m};X.rvStep="prompt";break}
 case "rvc":X.rvStep="compare";break;
 case "rvx":X.rvCur=-1;break;
 case "rvg":{const [i,g]=v.split("|"),n=+i;X.rvDone=[...new Set([...X.rvDone,n])];X.rvGr={...X.rvGr,[n]:g+" · next "+{Again:"tomorrow",Hard:"in 3 d",Good:"in 8 d",Easy:"in 3 wk"}[g]};const nx=rvTopics().find(t=>!X.rvDone.includes(t.i));X.rvTxt="";X.rvStep="prompt";if(nx){X.rvCur=nx.i;save();R();focus("rvTa");return}X.rvCur=-1;X.rvMsg="Every topic is reviewed for today. Nice work.";break}
 case "td":X.tdDone=X.tdDone.includes(v)?X.tdDone.filter(x=>x!==v):[...X.tdDone,v];break;
 case "tdl":X.tdLater=[...X.tdLater,v];break;
 case "tdu":X.tdLater=[];break;
 case "tdh":X.tdH=v;break;
 case "pst":setPst(v);break;
 case "sty":X.sty=v;break;
 case "styr":X.cRad=v;break;
 case "styacc0":X.cAcc="";break;
 case "styreset":X.sty="wire";X.cAcc="";X.cFont="";X.cRad="1";break;
 case "wgr":X.watchRev=false;break;
 case "nav":X.noNav=!X.noNav;break;
 default:return}
 save();R()}
const F=$("frame");
F.addEventListener("click",e=>{if(e.target.closest("[data-go]")){if(X.ov){X.ov="";R()}return}const x=e.target.closest("[data-x]");if(!x)return;const s=x.dataset.x,i=s.indexOf(":");act(i<0?s:s.slice(0,i),i<0?"":s.slice(i+1))});
F.addEventListener("input",e=>{const id=e.target.id;if(id==="rvTa"){X.rvTxt=e.target.value.slice(0,4000);return}if(id==="styAcc"){X.cAcc=e.target.value;save();applyStyle();return}if(id==="srchIn"){X.srchQ=e.target.value;X.srchI=0;const r=$("srchRes");if(r)r.innerHTML=srchHtml()}else if(id==="qcIn")qcHint()});
F.addEventListener("keydown",e=>{const id=e.target.id;
 if(id==="srchIn"){if(e.key==="ArrowDown"||e.key==="ArrowUp"){e.preventDefault();X.srchI=Math.max(0,Math.min(X.srchN-1,X.srchI+(e.key==="ArrowDown"?1:-1)));const r=$("srchRes");r.innerHTML=srchHtml();r.querySelector(".srow.on")?.scrollIntoView({block:"nearest"})}else if(e.key==="Enter"){e.preventDefault();$("srchRes")?.querySelector(".srow.on")?.click()}}
 else if(id==="qcIn"&&e.key==="Enter"){e.preventDefault();qcSave()}
 else if(id==="calUrl"&&e.key==="Enter"){e.preventDefault();subAdd()}
 else if((e.key==="Enter"||e.key===" ")&&e.target.matches?.("g[data-x]")){e.preventDefault();e.target.dispatchEvent(new MouseEvent("click",{bubbles:true}))}});
document.addEventListener("keydown",e=>{const t=e.target,typing=/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)||t.isContentEditable;if(lockOn())return;
 if((e.ctrlKey||e.metaKey)&&(e.key==="k"||e.key==="K")){e.preventDefault();openOv("search");return}
 if(e.key==="/"&&!typing&&!X.ov){e.preventDefault();openOv("search");return}
 if(e.key==="Escape"&&X.ov){X.ov="";R()}});
F.addEventListener("change",e=>{if(e.target.id==="ocrFile"){const f=e.target.files&&e.target.files[0];if(f){if(X.ocrUrl)try{URL.revokeObjectURL(X.ocrUrl)}catch(_){}X.ocrUrl=/^image\//.test(f.type)?URL.createObjectURL(f):"";X.ocrName=f.name;X.ocrOn=true;X.ocrMsg="";R()}return}if(e.target.id==="mdFile"){const f=e.target.files&&e.target.files[0];if(f){X.mdFile=f.name;X.mdI=0;mdStop();R()}return}if(e.target.id==="styFont"){X.cFont=e.target.value;save();R();return}if(e.target.id==="styAcc"){R();return}if(e.target.id==="icsFile")readIcs(e.target.files&&e.target.files[0])});
F.addEventListener("toggle",e=>{const d=e.target;if(!d.matches||!d.matches("details[data-rvd]"))return;const k=+d.dataset.rvd,o=window.__rvOpen||[];window.__rvOpen=d.open?[...new Set([...o,k])]:o.filter(x=>x!==k)},true);
F.addEventListener("dragover",e=>{const d=e.target.closest(".dropi");if(!d)return;e.preventDefault();d.classList.add("ov")});
F.addEventListener("dragleave",e=>{e.target.closest(".dropi")?.classList.remove("ov")});
F.addEventListener("drop",e=>{const d=e.target.closest(".dropi");if(!d)return;e.preventDefault();e.stopPropagation();readIcs(e.dataTransfer.files[0])},true);
/* ---------- shrink big words to fit their box ---------- */
const FIT=".big,.kpi b,.wg b,.lt,.tabbar .tl,.nav .lbl";let fr=0;
function fitAll(){fr=0;F.querySelectorAll(FIT).forEach(el=>{if(el.dataset.fs0==null)el.dataset.fs0=el.style.fontSize||"";el.style.fontSize=el.dataset.fs0;el.removeAttribute("data-cut");
 const w=el.clientWidth;if(!w||el.scrollWidth<=w+1)return;const b=parseFloat(getComputedStyle(el).fontSize),n=Math.max(b*0.5,b*w/el.scrollWidth*0.97);el.style.fontSize=n+"px";
 if(el.scrollWidth>el.clientWidth+1){el.dataset.cut="";if(!el.title)el.title=el.textContent}})}
const qFit=()=>{if(!fr)fr=requestAnimationFrame(fitAll)};
new MutationObserver(qFit).observe(F,{childList:true,subtree:true});
const fro=new ResizeObserver(qFit);fro.observe(F);
const hdr=document.querySelector("header.top");if(hdr&&!$("styleSel")){const lb=document.createElement("label");lb.htmlFor="styleSel";lb.append("Style ");const se=document.createElement("select");se.id="styleSel";STYK.forEach(k=>{const o=document.createElement("option");o.value=k;o.textContent=STY[k].n;se.append(o)});lb.append(se);hdr.insertBefore(lb,$("cmtBtn")||null);se.addEventListener("change",()=>{X.sty=se.value;save();R()})}
new MutationObserver(applyStyle).observe(document.documentElement,{attributes:true,attributeFilter:["data-theme"]});
try{matchMedia("(prefers-color-scheme: dark)").addEventListener("change",applyStyle)}catch(_){}
R();
})();
