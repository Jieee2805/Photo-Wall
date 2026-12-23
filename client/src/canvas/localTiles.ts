import {installTile,setTileProvider} from '@shared/cityDetail';
import {useStudioStore} from '../store/useStudioStore';
const pending=new Set<string>();
let notify=0;
setTileProvider(key=>{
  if(pending.has(key))return;
  pending.add(key);
  fetch('/api/atlas/'+key).then(r=>{
    if(!r.ok)throw Error('地图细节加载失败');
    return r.json();
  }).then(data=>{
    installTile(key,data);
    window.clearTimeout(notify);
    notify=window.setTimeout(()=>{
      useStudioStore.setState(s=>({doc:{...s.doc},decorations:[...s.decorations]}));
    },80);
  }).catch(()=>{useStudioStore.getState().showToast('局部底图载入失败，已保留离线概览')})
    .finally(()=>pending.delete(key));
});
