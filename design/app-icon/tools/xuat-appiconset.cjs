const {chromium}=require('playwright');const fs=require('fs');
const [,,outdir]=process.argv;fs.mkdirSync(outdir,{recursive:true});
const big='data:image/svg+xml;base64,'+fs.readFileSync('svg/a-khung-sang.svg').toString('base64');
const small='data:image/svg+xml;base64,'+fs.readFileSync('svg/a-khung-sang-nho.svg').toString('base64');
const specs=[];for(const s of [16,32,128,256,512])for(const k of [1,2])specs.push([s,k]);
(async()=>{const b=await chromium.launch();const p=await b.newPage();const imgs=[];
for(const [s,k] of specs){const px=s*k;const src=px<=64?small:big;await p.setViewportSize({width:px,height:px});
await p.setContent(`<body style=margin:0><img src="${src}" width=${px} height=${px} style=display:block>`);await p.waitForTimeout(50);
const name=`icon_${s}x${s}${k==2?'@2x':''}.png`;await p.screenshot({path:outdir+'/'+name,omitBackground:true});imgs.push({size:`${s}x${s}`,idiom:'mac',filename:name,scale:`${k}x`});}
fs.writeFileSync(outdir+'/Contents.json',JSON.stringify({images:imgs,info:{author:'xcode',version:1}},null,2)+'\n');await b.close()})();
