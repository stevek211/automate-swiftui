// Checks a finished Garage picture for cars drawn too tall: height / body width (widest row in the lower half, so no mirrors) and full width with mirrors
import { readFileSync } from "node:fs";
const root="../../";
const { decodePNG } = await import(root+"supabase/functions/car-image/png.ts");
for (const f of process.argv.slice(2)) { const p=await decodePNG(readFileSync(f)); const rows:any[]=[];
 for(let y=0;y<p.height;y++){let a=-1,b=-1;for(let x=0;x<p.width;x++)if(p.data[(y*p.width+x)*4+3]>200){if(a<0)a=x;b=x;}if(a>=0)rows.push([y,b-a+1]);}
 const wide=Math.max(...rows.map(r=>r[1])); while(rows[0][1]<wide*.2)rows.shift(); // skips an antenna
 const t=rows[0][0],b=rows.at(-1)[0],h=b-t+1; const lower=rows.filter(r=>r[0]>t+h*.5&&r[0]<t+h*.9).map(r=>r[1]).sort((x,y)=>x-y);
 const body=lower[Math.floor(lower.length*.8)], full=Math.max(...rows.filter(r=>r[0]<t+h*.6).map(r=>r[1]));
 console.log(f.split("/").at(-1),"height",h,"body",body,"mirrors",full,"height/body",(h/body).toFixed(3),"height/mirrors",(h/full).toFixed(3)); }
