#!/bin/bash
set -euo pipefail
test "$(id -u)" = 0
if ss -ltnH 'sport = :3200' | grep -q .; then echo 'Port 3200 busy'; exit 1; fi
if [ -e /etc/systemd/system/loaf.service ] || [ -e /etc/loaf-login ]; then echo 'Already configured'; exit 1; fi
if systemctl is-enabled --quiet practice-admin.service; then echo 'practice-admin enabled'; exit 1; fi
read -rsp 'New admin password (12+ characters): ' pass; echo
read -rsp 'Repeat: ' again; echo
if [[ "$pass" != "$again" || ${#pass} -lt 12 ]]; then echo 'Password mismatch or short'; echo 'Retry the same command'; exit 1; fi
install -d -m755 /opt/loaf
set -C
cat >/opt/loaf/bakery.cjs <<'JS'
const fs=require('fs'),crypto=require('crypto'),http=require('http')
const hash=(p,s)=>crypto.scryptSync(p,s,32)
if(process.argv[2]==='init'){
 const p=fs.readFileSync(0,'utf8'),s=crypto.randomBytes(16).toString('hex')
 if(p.length<12)throw Error('Use 12+ characters')
 console.log(s+':'+hash(p,s).toString('hex'));process.exit()
}
const [salt,key]=fs.readFileSync(process.env.CREDENTIALS_DIRECTORY+'/login','utf8').trim().split(':')
const file=process.env.STATE_DIRECTORY+'/books.json'
let db=fs.existsSync(file)?JSON.parse(fs.readFileSync(file)):{items:[],log:[],rev:0}
const rand=()=>crypto.randomBytes(24).toString('hex')
let sessions=new Map(),tries=[]
const day=()=>new Date().toLocaleDateString('sv-SE',{timeZone:'Asia/Yangon'})
const money=n=>n.toLocaleString('en-US')+' ကျပ်'
const esc=s=>s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
const style=`<meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>Loaf • Bakery</title>
<style>*{box-sizing:border-box}body{margin:auto;max-width:1000px;padding:20px;background:#f7f3ea;color:#243e34;font:15px/1.9 system-ui}header,.row,form,.grid{display:flex;align-items:center;gap:9px;flex-wrap:wrap}header,.row{justify-content:space-between}header{margin:12px 0 22px}strong{font:bold 30px Georgia}small{color:#845533}section,.card{padding:18px;border:1px solid #e6dfd1;background:white;border-radius:16px;margin-bottom:14px}.card{flex:1 1 180px}.card:first-child,button{background:#185743;color:white}.card b{display:block;font-size:21px}h2{font-size:18px;margin:0 0 12px}input,select,button{font:inherit;padding:8px 12px;border-radius:10px;border:1px solid #dad9ce;min-width:0;max-width:100%}input{flex:1;width:125px}button{cursor:pointer;border:none;font-weight:bold}.row{padding:12px 0;border-top:1px solid #eee}.row input{width:75px;flex:none}.sale{background:#ffcf79;color:#402909}.bad{color:#a22}details{margin-top:14px}summary{cursor:pointer;font-weight:bold}.login{max-width:380px;margin:12vh auto}.login input{flex-basis:100%}form{margin:0}</style>`
const num=(x,max=100000000)=>{if(!/^[1-9]\d*$/.test(x)||+x>max)throw Error();return +x}
http.createServer(async(req,res)=>{
 res.setHeader('Content-Type','text/html; charset=utf-8')
 res.setHeader('Cache-Control','no-store')
 res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
 const show=(msg,status=200)=>{res.statusCode=status;res.end(style+msg)}
 const fail=m=>show('<section class=bad>'+m+' <a href="/">ပြန်သွားရန်</a></section>',400)
 const redirect=()=>{res.writeHead(303,{Location:'/'});res.end()}
 try{
 let body=''
 for await(const chunk of req){body+=chunk.toString('latin1');if(body.length>8000)return fail('Too large')}
 const p=Object.fromEntries(new URLSearchParams(body)),now=Date.now()
 const id=(req.headers.cookie||'').match(/(?:^|; *)loaf=([a-f0-9]+)/)?.[1]
 for(const [k,v] of sessions)if(v.until<=now)sessions.delete(k)
 const session=sessions.get(id)
 if(req.method==='POST'&&req.url==='/login'){
 tries=tries.filter(x=>now-x<60000)
 if(tries.length>=6)return fail('တစ်မိနစ်စောင့်ပါ။')
 tries.push(now)
 if(!crypto.timingSafeEqual(hash(p.password||'',salt),Buffer.from(key,'hex')))return fail('စကားဝှက် မှားနေပါတယ်။')
 const token=rand();sessions.set(token,{until:now+28800000,csrf:rand()})
 res.setHeader('Set-Cookie','loaf='+token+'; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=28800');return redirect()
 }
 if(!session)return show('<section class=login><strong>🥐 Loaf</strong><h2>Admin Login</h2><form method=post action=/login><input required type=password name=password placeholder="Admin password"><button>ဝင်မယ်</button></form></section>')
 const today=day()
 if(req.method==='POST'){
 if(p.csrf!==session.csrf)return fail('Login ပြန်ဝင်ပါ။')
 if(p.action==='logout'){sessions.delete(id);return redirect()}
 if(p.rev!==String(db.rev)||p.date!==today)return fail('စာရင်းပြောင်းသွားပါပြီ။ ပြန်စစ်ပါ။')
 const next=structuredClone(db),a=p.action
 let name=(p.name||'').trim(),amount=0,q=0
 if(a==='add'||a==='in'||a==='out'){
 if(!name||name.length>60)throw Error()
 if(a==='add'){
 if(next.items.some(i=>i.name===name))return fail('မုန့်အမည် ရှိပြီးသားပါ။')
 next.items.push({name,price:num(p.price),qty:q=num(p.qty,100000)})
 }else amount=num(p.amount)*(a==='out'?-1:1)
 }else{
 const item=next.items[p.id]
 if(!['sale','stock','loss','price'].includes(a)||!Object.hasOwn(next.items,p.id)||!item?.name)throw Error()
 name=item.name
 if(a==='price'){item.price=num(p.qty);name+=' · '+money(item.price)}
 else{
 q=num(p.qty,100000)
 if(a!=='stock'&&item.qty<q)return fail('လက်ကျန် မလောက်ပါ။')
 item.qty+=a==='stock'?q:-q
 if(a==='sale')amount=item.price*q
 }
 }
 next.log.push({date:today,name,a,q,amount});next.rev++
 fs.writeFileSync(file+'.new',JSON.stringify(next),{mode:0o600,flush:true});fs.renameSync(file+'.new',file);db=next;return redirect()
 }
 const form='<form method=post><input type=hidden name=csrf value='+session.csrf+'><input type=hidden name=rev value='+db.rev+'><input type=hidden name=date value='+today+'>'
 const rows=db.log.filter(x=>x.date===today),sum=f=>rows.filter(f).reduce((n,x)=>n+x.amount,0)
 const labels={sale:'ရောင်း',stock:'ထပ်ဖြည့်',loss:'ပျက်စီး',add:'အသစ်',out:'ငွေထွက်',in:'ငွေဝင်',price:'ဈေးပြင်'}
 const card=(l,n)=>'<div class=card>'+l+'<b>'+money(n)+'</b></div>'
 show(`<header><strong>🥐 Loaf</strong> ${today} · Yangon ${form}<button name=action value=logout>ထွက်မယ်</button></form></header>
 <div class=grid>${card('ဒီနေ့ ရောင်းရငွေ · '+rows.reduce((n,x)=>n+(x.a==='sale'?x.q:0),0)+' ခု',sum(x=>x.a==='sale'))+card('ငွေဝင် (အရောင်းအပါအဝင်)',sum(x=>x.amount>0))+card('ငွေထွက်',-sum(x=>x.amount<0)||0)+card('ဒီနေ့ ဝင်ငွေ − ထွက်ငွေ',sum(()=>true))}</div>
 <section><h2>မုန့်လက်ကျန်</h2>${db.items.map((x,i)=>`<div class=row><div><b>${esc(x.name)}</b> · ${money(x.price)}<br><small>လက်ကျန် ${x.qty} ခု</small></div>${form}<input type=hidden name=id value=${i}><input aria-label="အရေအတွက် သို့မဟုတ် ဈေးသစ်" type=number min=1 name=qty value=1 required><select name=action><option value=sale>ရောင်း</option><option value=stock>ထပ်ဖြည့်</option><option value=loss>ပျက်စီး</option><option value=price>ဈေးပြင်</option></select><button class=sale>အတည်ပြု</button></form></div>`).join('')}
 <small>ဈေးပြင်ရန် အရေအတွက်နေရာမှာ ဈေးသစ်ထည့်ပါ။</small>
 <details ${db.items.length?'':'open'}><summary>＋ မုန့်အသစ်</summary>${form}<input required name=name placeholder="မုန့်အမည်"><input required type=number min=1 name=price placeholder="ဈေးနှုန်း"><input required type=number min=1 name=qty placeholder="အရေအတွက်"><button name=action value=add>ထည့်မယ်</button></form></details></section>
 <section><h2>အခြားငွေဝင် / ငွေထွက်</h2>${form}<select name=action><option value=out>ငွေထွက်</option><option value=in>ငွေဝင်</option></select><input required name=name placeholder="အကြောင်းအရာ"><input required type=number min=1 name=amount placeholder="ကျပ်"><button>သိမ်းမယ်</button></form><small>ရောင်းရငွေ ထပ်မထည့်ပါနဲ့။</small></section>
 <section><h2>စာရင်းမှတ်တမ်း · နောက်ဆုံး ၁၀၀</h2>${db.log.slice(-100).reverse().map(x=>`<div class=row><small>${x.date} · ${labels[x.a]}</small> ${esc(x.name)} ${x.q?x.q+' ခု':''}<b>${x.amount?money(x.amount):''}</b></div>`).join('')}</section>`)
 }catch{fail('သိမ်းမရပါ။ ထည့်ထားတဲ့ တန်ဖိုးတွေ ပြန်စစ်ပါ။')}
}).listen(3200,'127.0.0.1')
JS
chmod 644 /opt/loaf/bakery.cjs
/usr/bin/node --check /opt/loaf/bakery.cjs
(umask 077; printf '%s' "$pass" | /usr/bin/node /opt/loaf/bakery.cjs init >/etc/loaf-login)
unset pass again
cat >/etc/systemd/system/loaf.service <<'UNIT'
[Unit]
Description=Loaf Bakery
[Service]
DynamicUser=yes
StateDirectory=loaf
StateDirectoryMode=0700
LoadCredential=login:/etc/loaf-login
ExecStart=/usr/bin/node /opt/loaf/bakery.cjs
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now loaf.service
sleep 2
curl -fsS http://127.0.0.1:3200/ | grep -q 'Admin Login'
echo 'LOAF READY'
