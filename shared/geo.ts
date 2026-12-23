import type {PhotoAsset} from './types';
export type Located=PhotoAsset & {gps:{lat:number;lng:number}};
export function located(p:PhotoAsset):p is Located {
  return !!p.gps && Number.isFinite(p.gps.lat) && Number.isFinite(p.gps.lng) && Math.abs(p.gps.lat)<=90 && Math.abs(p.gps.lng)<=180;
}
