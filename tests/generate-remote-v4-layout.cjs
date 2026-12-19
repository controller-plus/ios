// Usage: node tests/generate-remote-v4-layout.cjs /path/to/public/sdk
// Regenerate point-for-pixel fixtures from the browser's production layout.
const fs=require('node:fs'),path=require('node:path'),{pathToFileURL}=require('node:url');
(async()=>{
 const {remoteLayout}=await import(pathToFileURL(path.resolve(process.argv[2],'web/remote-layout.mjs')));
 const fixtures=[];
 // Include the larger portrait regression and both landscape cutout edges.
 for(const [width,height]of [[390,844],[844,390],[320,568],[932,430],[430,932]]){
 const landscape=width>height;
 const insets=[{top:0,left:0,bottom:0,right:0},...(landscape?
  [{top:0,left:47,bottom:21,right:0},{top:0,left:0,bottom:21,right:47},{top:0,left:47,bottom:21,right:47}]:
  [{top:47,left:0,bottom:34,right:0}])];
 for(const safe of insets)for(const hand of ['right','left'])for(const stick of [false,true])for(const buttons of [1,2]){
  // Match remote.css's safe-area gutters before calling the SDK packer.
  const side=landscape?24:20,x0=Math.max(side,safe.left),x1=Math.max(side,safe.right);
  const y=Math.max(12,safe.top),bottom=Math.max(12,safe.bottom);
  const w=Math.min(landscape?1120:520,width-x0-x1),h=height-y-bottom,x=x0+(width-x0-x1-w)/2;
  const l=remoteLayout(w,h,{hand,stick,buttons}),off=r=>({...r,x:r.x+x,y:r.y+y});
  const rects={shell:{x,y,width:w,height:h},header:off(l.header),aim:off(l.aim),deck:off(l.deck)};
  const keyW=(l.keys.width-18)/4;
  for(const [i,id]of ['center','view','motion','menu'].entries())rects[id]=off({x:l.keys.x+(hand==='left'?3-i:i)*(keyW+6),y:l.keys.y,width:keyW,height:44});
  for(const [id,c]of Object.entries(l.controls))rects[id]=off({x:c.x-c.size/2,y:c.y-c.size/2,width:c.size,height:c.size});
  fixtures.push({width,height,safe,hand,stick,buttons,rects,radius:l.deck.radius,scale:l.scale});
 }}
 // The stick for the other thumb (stickHand: "other"): apart from the keys where it fits, in the
 // top corner of the far end sideways and in the top corner upright (the small keys then two by
 // two beside it: CENTER, VIEW; MOTION, MENU); on the deck where the screen is too small.
 for(const [width,height]of [[844,390],[932,430],[667,375],[568,320],[390,844],[430,932],[375,667],[320,568]]){
 const landscape=width>height;
 for(const safe of landscape?[{top:0,left:0,bottom:0,right:0},{top:0,left:47,bottom:21,right:47}]:[{top:0,left:0,bottom:0,right:0},{top:47,left:0,bottom:34,right:0}])for(const hand of ['right','left'])for(const buttons of [1,2]){
  const side=landscape?24:20,x0=Math.max(side,safe.left),x1=Math.max(side,safe.right),y=Math.max(12,safe.top),bottom=Math.max(12,safe.bottom);
  const w=Math.min(landscape?1120:520,width-x0-x1),h=height-y-bottom,x=x0+(width-x0-x1-w)/2;
  const l=remoteLayout(w,h,{hand,stick:true,stickHand:'other',buttons}),off=r=>({...r,x:r.x+x,y:r.y+y});
  const rects={shell:{x,y,width:w,height:h},header:off(l.header),aim:off(l.aim),deck:off(l.deck),...(l.pad?{pad:off(l.pad)}:{})};
  if(l.keys.columns===2){const keyW=(l.keys.width-8)/2;for(const [i,id]of ['center','view','motion','menu'].entries())rects[id]=off({x:l.keys.x+(i%2)*(keyW+8),y:l.keys.y+Math.floor(i/2)*52,width:keyW,height:44});}
  else{const keyW=(l.keys.width-18)/4;for(const [i,id]of ['center','view','motion','menu'].entries())rects[id]=off({x:l.keys.x+(hand==='left'?3-i:i)*(keyW+6),y:l.keys.y,width:keyW,height:44});}
  for(const [id,c]of Object.entries(l.controls))rects[id]=off({x:c.x-c.size/2,y:c.y-c.size/2,width:c.size,height:c.size});
  fixtures.push({width,height,safe,hand,stick:true,stickHand:'other',apart:!!l.pad,buttons,rects,radius:l.deck.radius,scale:l.scale});
 }}
 fs.writeFileSync(path.join(__dirname,'remote-v4-layout.json'),JSON.stringify(fixtures,null,2)+'\n');
})().catch(e=>{console.error(e);process.exitCode=1});
