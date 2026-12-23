import {fontCatalog} from '@shared/fontCatalog';
import type {Mark} from '@shared/printArt';

export const printFonts={
  mono:'Menlo, monospace',serif:'"Hiragino Mincho ProN", serif', sans:'"Helvetica Neue", "PingFang SC", sans-serif',
  maru:'"Hiragino Maru Gothic ProN", sans-serif',kaku:'"Hiragino Sans", sans-serif',boldMincho:'"Hiragino Mincho ProN", serif',
};
export function posterPath(contours:number[][],scale=1){
  return contours.map(loop=>{
    const p=loop.map(v=>v*scale);
    let path='M'+p[0]+' '+p[1];
    for(let j=0;j<p.length;j+=6){
      if(j)path+='L'+p[j]+' '+p[j+1];
      path+='Q'+p.slice(j+2,j+6).join(' ');
    }
    return path+'Z';
  }).join('');
}

export function drawPrint(ctx:CanvasRenderingContext2D, art:Mark[],photo?:HTMLImageElement|null){
  ctx.save();
  ctx.textAlign='center';ctx.textBaseline='middle';
  for(const {kind,x,y,w,h,r=0,alpha,ink,end,font,text,points,contours,zoom=1,cropX=0,cropY=0} of art) {
    ctx.globalAlpha=alpha;
    if(kind==='poster'&&contours){
      ctx.save();
      ctx.clip(new Path2D(posterPath(contours)),'evenodd');
      if(photo?.naturalWidth){
        const k=Math.max(w/photo.naturalWidth,h/photo.naturalHeight)*zoom;
        const sw=photo.naturalWidth*k,sh=photo.naturalHeight*k;
        ctx.drawImage(photo,(w-sw)*(.5+cropX),(h-sh)*(.5+cropY),sw,sh);
      }else{
        const gradient=ctx.createLinearGradient(0,0,0,h);
        gradient.addColorStop(0,ink);gradient.addColorStop(1,end??ink);
        ctx.fillStyle=gradient;ctx.fillRect(0,0,w,h);
      }
      ctx.restore();
    }else if(points && points.length>=4){
      ctx.save();ctx.beginPath();ctx.rect(x,y,w,h);ctx.clip();
      ctx.beginPath();ctx.moveTo(points[0],points[1]);
      for(let i=2;i<points.length;i+=2)ctx.lineTo(points[i],points[i+1]);
      if(kind==='polygon'){ctx.fillStyle=ink;ctx.fill()}
      else{ctx.strokeStyle=ink;ctx.lineJoin='round';ctx.lineWidth=r;ctx.stroke()}
      ctx.restore();
    }else if(kind==='line'){
      ctx.strokeStyle=ink;ctx.lineWidth=r;
      ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x+w,y+h);ctx.stroke();
    }else if(kind==='stripe'){
      ctx.fillStyle=ink;
      ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x+w,y);ctx.lineTo(x+w+h,y+h);ctx.lineTo(x+h,y+h);ctx.fill();
    }else if(kind==='box'){
      if(end){
        const grad=ctx.createLinearGradient(x,y,x,y+h);
        grad.addColorStop(0,ink);grad.addColorStop(1,end);
        ctx.fillStyle=grad;
      }else ctx.fillStyle=ink;
      if(r){ctx.beginPath();ctx.roundRect(x,y,w,h,r);ctx.fill();}
      else ctx.fillRect(x,y,w,h);
    }else if(kind==='pool'){
      ctx.save();ctx.translate(x,y);ctx.scale(w,h);
      const grad=ctx.createRadialGradient(0,0,0,0,0,1);
      grad.addColorStop(0,ink);grad.addColorStop(.48,ink+'66');grad.addColorStop(1,ink+'00');
      ctx.fillStyle=grad;ctx.fillRect(-1,-1,2,2);ctx.restore();
    }else if(text){
      ctx.fillStyle=ink;
      ctx.font=(font==='boldMincho'?'600 ':font==='kaku'?'200 ':'')+h+'px '+(font?.startsWith('ps:')?'"'+(Object.keys(fontCatalog).find(k=>fontCatalog[k]===font.slice(3))??'Helvetica Neue')+'", "PingFang SC", sans-serif':printFonts[(font??'sans') as keyof typeof printFonts]);
      ctx.fillText(text,x,y,w);
    }
  }
  ctx.restore();
}
