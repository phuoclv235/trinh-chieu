const {chromium}=require('playwright');const fs=require('fs');
const names=[['a-khung-sang.svg','A. Khung sáng'],['b-xem-truoc-len-man.svg','B. Xem trước → Lên màn'],['c-ban-tron.svg','C. Bàn trộn']];
const sizes=[256,128,64,32,16];
let rows=names.map(([f,t])=>{const d='data:image/svg+xml;base64,'+fs.readFileSync('svg/'+f).toString('base64');
 return `<div class=row><div class=t>${t}</div><img src="${d}" width=360>`+sizes.map(s=>`<div class=c><img src="${d}" width=${s}><span>${s}</span></div>`).join('')+
 `<div class=dock>${['#3b6ea5','#2f8f5b','#a63d40'].map(c=>`<i style="background:${c}"></i>`).join('')}<img src="${d}" width=64><i style="background:#7a6fd0"></i></div></div>`}).join('');
const html=`<html><body style="margin:0;background:#16181d;font:500 22px -apple-system,Helvetica,sans-serif;color:#ecebe9;padding:30px">
<style>.row{display:flex;align-items:center;gap:26px;padding:16px 0;border-bottom:1px solid #2a2d35}.t{width:230px}.c{display:flex;flex-direction:column;align-items:center;gap:6px;font-size:13px;color:#a7a6aa}
.dock{display:flex;gap:8px;align-items:center;padding:8px 12px;border-radius:22px;background:rgba(220,225,235,.55);margin-left:20px}.dock i{display:block;width:52px;height:52px;border-radius:12px;margin:6px}</style>${rows}</body></html>`;
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:1720,height:1300},deviceScaleFactor:1});await p.setContent(html);await p.waitForTimeout(300);
await p.screenshot({path:'sheet.png',fullPage:true});
for(const [f] of names){await p.setContent(`<body style=margin:0;background:transparent><img src="data:image/svg+xml;base64,${fs.readFileSync('svg/'+f).toString('base64')}" width=1024>`);await p.setViewportSize({width:1024,height:1024});await p.screenshot({path:'png-'+f.replace('.svg','.png'),omitBackground:true});}
await b.close()})();
