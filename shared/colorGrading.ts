import type { ToneConfig, TonePresetId } from './types';

export interface FilmGradeProfile {
  id: TonePresetId;
  exposure: number;
  contrast: number;
  highlights: number;
  shadows: number;
  temperature: number;   // -0.5 cool .. +0.5 warm
  tint: number;          // -0.5 green .. +0.5 magenta
  saturation: number;    // -0.8 .. +0.5
  fade: number;          // 0..0.3 matte black lift
  shadowRGB: [number, number, number];
  highlightRGB: [number, number, number];
  mono?: boolean;
  sCurve: number;        // 0..0.35 analog shoulder/toe S-curve
}

export const FILM_GRADE_PROFILES: Record<TonePresetId, FilmGradeProfile> = {
  daylight: {id:'daylight', exposure: 0.08, contrast: 0.11, highlights: -0.12, shadows: 0.08, temperature: 0.09, tint: -0.03, saturation: 0.14, fade: 0.022, shadowRGB:[-0.016, 0.005, 0.018], highlightRGB:[0.046, 0.013, -0.027], sCurve:0.16},
  tungsten: {id:'tungsten', exposure: 0.03, contrast: 0.22, highlights: -0.16, shadows: 0.06, temperature: -0.09, tint: 0.03, saturation: -0.09, fade: 0.024, shadowRGB:[-0.04, 0.023, 0.065], highlightRGB:[0.08, 0.016, -0.046], sCurve:0.22},
  slide50: {id:'slide50', exposure: -0.08, contrast: 0.18, highlights: -0.08, shadows: -0.08, temperature: -0.02, tint: 0.02, saturation: 0.26, fade: 0.008, shadowRGB:[-0.023, 0.003, 0.033], highlightRGB:[0.03, 0.018, -0.013], sCurve:0.25},
  rose: {id:'rose', exposure: 0.22, contrast: -0.14, highlights: -0.18, shadows: 0.17, temperature: 0.06, tint: 0.13, saturation: -0.18, fade: 0.08, shadowRGB:[0.022, -0.011, 0.035], highlightRGB:[0.055, 0.005, 0.008], sCurve:0.07},
  chrome: {id:'chrome', exposure: -0.07, contrast: 0.09, highlights: -0.12, shadows: 0.18, temperature: -0.12, tint: -0.04, saturation: 0.04, fade: 0.026, shadowRGB:[-0.02, 0.03, 0.036], highlightRGB:[0.025, 0.018, 0.024], sCurve:0.19},
  print: {id:'print', exposure: 0.04, contrast: 0.23, highlights: -0.2, shadows: 0.07, temperature: 0.02, tint: 0, saturation: -1, fade: 0.024, shadowRGB:[0.006, 0.008, 0.012], highlightRGB:[0.016, 0.01, 0.003], sCurve:0.29},
  original: {
    id: 'original',
    exposure: 0, contrast: 0, highlights: 0, shadows: 0,
    temperature: 0, tint: 0, saturation: 0, fade: 0,
    shadowRGB: [0, 0, 0], highlightRGB: [0, 0, 0], sCurve: 0,
  },
  airy: {
    id: 'airy',
    exposure: 0.22, contrast: -0.14, highlights: 0.08, shadows: 0.20,
    temperature: -0.02, tint: -0.03, saturation: -0.12, fade: 0.06,
    shadowRGB: [-0.015, 0.015, 0.042], highlightRGB: [0.025, 0.020, 0.005], sCurve: 0.06,
  },
  classicNeg: {
    id: 'classicNeg',
    exposure: -0.04, contrast: 0.14, highlights: -0.10, shadows: 0.06,
    temperature: 0.08, tint: -0.04, saturation: -0.16, fade: 0.075,
    shadowRGB: [-0.035, 0.028, 0.048], highlightRGB: [0.065, 0.020, -0.032], sCurve: 0.22,
  },
  classicChrome: {
    id: 'classicChrome',
    exposure: 0.0, contrast: 0.10, highlights: -0.14, shadows: 0.10,
    temperature: -0.04, tint: -0.02, saturation: -0.28, fade: 0.045,
    shadowRGB: [-0.018, 0.012, 0.028], highlightRGB: [0.028, 0.022, -0.006], sCurve: 0.18,
  },
  pro400h: {
    id: 'pro400h',
    exposure: 0.26, contrast: -0.12, highlights: 0.04, shadows: 0.22,
    temperature: -0.06, tint: -0.09, saturation: -0.08, fade: 0.055,
    shadowRGB: [-0.028, 0.032, 0.038], highlightRGB: [0.025, 0.032, 0.012], sCurve: 0.08,
  },
  portra400: {
    id: 'portra400',
    exposure: 0.12, contrast: -0.06, highlights: -0.04, shadows: 0.14,
    temperature: 0.12, tint: 0.03, saturation: -0.06, fade: 0.05,
    shadowRGB: [0.012, 0.004, -0.010], highlightRGB: [0.060, 0.032, -0.024], sCurve: 0.14,
  },
  warmCream: {
    id: 'warmCream',
    exposure: 0.18, contrast: -0.12, highlights: -0.06, shadows: 0.18,
    temperature: 0.20, tint: 0.04, saturation: -0.14, fade: 0.085,
    shadowRGB: [0.028, 0.012, -0.016], highlightRGB: [0.072, 0.045, -0.028], sCurve: 0.10,
  },
  softMist: {
    id: 'softMist',
    exposure: 0.08, contrast: -0.22, highlights: -0.10, shadows: 0.26,
    temperature: -0.05, tint: 0.01, saturation: -0.32, fade: 0.115,
    shadowRGB: [0.012, 0.018, 0.032], highlightRGB: [0.018, 0.016, 0.020], sCurve: 0.05,
  },
  nordicBlue: {
    id: 'nordicBlue',
    exposure: 0.08, contrast: 0.04, highlights: -0.08, shadows: 0.14,
    temperature: -0.20, tint: 0.02, saturation: -0.20, fade: 0.055,
    shadowRGB: [-0.032, 0.002, 0.058], highlightRGB: [-0.012, 0.018, 0.048], sCurve: 0.14,
  },
  monochrome: {
    id: 'monochrome',
    exposure: 0.06, contrast: 0.18, highlights: -0.08, shadows: 0.10,
    temperature: 0.04, tint: 0, saturation: -1.0, fade: 0.055,
    shadowRGB: [0.008, 0.004, -0.004], highlightRGB: [0.018, 0.012, -0.006], mono: true, sCurve: 0.26,
  },
};

export interface ComputedGradeLUT {
  rTable: number[];
  gTable: number[];
  bTable: number[];
  saturation: number;
  mono: boolean;
  isIdentity: boolean;
  svgRValues: string;
  svgGValues: string;
  svgBValues: string;
}

function clamp01(v: number): number {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

/**
 * Exact 256-entry RGB film grading transfer LUT matching Swift HDRCompositor.swift!
 * Zero-cost on GPU via SVG <feComponentTransfer> + <feColorMatrix>.
 */
export function computeGradeLUT(tone: ToneConfig, samples = 33): ComputedGradeLUT {
  const prof = FILM_GRADE_PROFILES[tone.preset] ?? FILM_GRADE_PROFILES.original;
  const s = Math.max(0, Math.min(1, tone.strength));

  const effExp = tone.exposure + prof.exposure * s;
  const effCon = tone.contrast + prof.contrast * s;
  const effHi = tone.highlights + prof.highlights * s;
  const effSh = tone.shadows + prof.shadows * s;
  const effTemp = tone.temperature + prof.temperature * s;
  const effTint = tone.tint + prof.tint * s;
  const effFade = Math.max(0, Math.min(0.35, tone.fade + prof.fade * s));
  const effSCurve = prof.sCurve * s;
  const mono = Boolean(prof.mono && s > 0.35);
  const effSat = mono
    ? Math.max(0, 1 - s)
    : Math.max(0, Math.min(1.8, 1 + tone.saturation + prof.saturation * s));

  const expMul = Math.pow(2, effExp * 0.68);
  const conSlope = Math.max(0.55, Math.min(1.65, 1 + effCon * 0.88));

  const shR = prof.shadowRGB[0] * s;
  const shG = prof.shadowRGB[1] * s;
  const shB = prof.shadowRGB[2] * s;
  const hiR = prof.highlightRGB[0] * s;
  const hiG = prof.highlightRGB[1] * s;
  const hiB = prof.highlightRGB[2] * s;

  const tempR = effTemp * 0.14;
  const tempB = -effTemp * 0.14;
  const tintG = -effTint * 0.10;
  const tintRB = effTint * 0.05;

  const isIdentity =
    Math.abs(effExp) < 0.004 &&
    Math.abs(effCon) < 0.004 &&
    Math.abs(effHi) < 0.004 &&
    Math.abs(effSh) < 0.004 &&
    Math.abs(effTemp) < 0.004 &&
    Math.abs(effTint) < 0.004 &&
    Math.abs(effFade) < 0.004 &&
    Math.abs(effSCurve) < 0.004 &&
    Math.abs(effSat - 1) < 0.006 &&
    Math.abs(shR) + Math.abs(shG) + Math.abs(shB) + Math.abs(hiR) + Math.abs(hiG) + Math.abs(hiB) < 0.004;

  const gradeChannel = (x0: number, shShift: number, hiShift: number, wbShift: number): number => {
    // 1. Exposure
    const exposed=x0*expMul;
    let y=expMul>1&&exposed>.78
      ?.78+(exposed-.78)/(1+(exposed-.78)/(expMul-.78)*(expMul-1)/.22)
      :exposed;
    // 2. Shadows lift / crush (bell near low-mids)
    const shWeight = Math.pow(1 - y, 2.2) * y * 3.1;
    y += effSh * 0.34 * shWeight;
    // 3. Highlights recover / lift (bell near upper-mids)
    const hiWeight = Math.pow(y, 2.0) * (1 - y) * 2.8;
    y += effHi * 0.30 * hiWeight;
    // 4. Analog S-curve
    if (effSCurve > 0.002) {
      const sVal = y * y * (3 - 2 * y);
      y = y + (sVal - y) * effSCurve;
    }
    // 5. Contrast around 0.48 photographic pivot
    y = (y - 0.48) * conSlope + 0.48;
    // 6. Split-tone shadows & highlights + WB
    const shMask = (1 - y) * (1 - y);
    const hiMask = y * y;
    y += shShift * shMask + hiShift * hiMask + wbShift * (0.35 + 0.65 * Math.sin(Math.PI * clamp01(y)));
    // 7. Matte fade (black point lift + subtle highlight roll-off)
    y = effFade + y * (1 - effFade * 1.15);
    return clamp01(y);
  };

  const rTable: number[] = [];
  const gTable: number[] = [];
  const bTable: number[] = [];

  for (let i = 0; i < samples; i++) {
    const x = i / (samples - 1);
    rTable.push(gradeChannel(x, shR, hiR, tempR + tintRB));
    gTable.push(gradeChannel(x, shG, hiG, tintG));
    bTable.push(gradeChannel(x, shB, hiB, tempB + tintRB));
  }

  return {
    rTable,
    gTable,
    bTable,
    saturation: effSat,
    mono,
    isIdentity,
    svgRValues: rTable.map((v) => v.toFixed(4)).join(' '),
    svgGValues: gTable.map((v) => v.toFixed(4)).join(' '),
    svgBValues: bTable.map((v) => v.toFixed(4)).join(' '),
  };
}

// All targets derive from the visible selection. The legacy OKLCH path supports old projects.
export function planGrades(tone: ToneConfig, photos: readonly import('./types').PhotoAsset[]) {
  const table = new Map<string,ToneConfig>(), gains=new Map<string,number>();
  const lift=clamp01(tone.autoLift??0),color=clamp01(tone.autoColor??0),balance=clamp01(tone.autoBalance??0);
  const amount=clamp01(tone.hdrBalance??0);
  const median=(values:number[],fallback:number)=>{
    values.sort((a,b)=>a-b);
    const m=values.length>>1;
    return values.length?(values[m]+values[(values.length-1)>>1])/2:fallback;
  };
  const clamp=(v:number,min:number,max:number)=>Math.min(max,Math.max(min,v));
  const step=(v:number,n:number)=>Math.round(v*n)/n;
  const mid=(p:typeof photos[number])=>p.meter?.mid??p.oklch.l;
  const pivot=clamp(median(photos.map(mid),.48),.43,.61);
  const hdr=photos.filter(p=>p.isHDR&&p.headroom>1.03);
  const target=Math.min(tone.hdrHeadroom,2**median(hdr.map(p=>Math.log2(p.headroom)),1));
  let lifted=0,recovered=0;
  for(const p of photos){
    const {id,oklch:{c,h},meter:m}=p;
    const l=mid(p),hi=m?.high??.78,lo=m?.low??.16;
    const dark=lift*step(clamp01((pivot-.035-l)/.32)*clamp01(l/.16),8);
    const hot=balance*step(clamp01((hi-.85)/.15)*clamp01((l-.33)/.32),5);
    const ev=balance*step(clamp((pivot-l)*.66,-.25,.21)*clamp01(l/.18)*
      (l<pivot?clamp01((1-hi)/.27):1),24);
    const sat=m?m.chroma*.53:c;
    const muted=color*step(clamp01((.106-sat)/.1)*clamp01(sat/.025),4);
    const vivid=color*step(clamp01((sat-.14)/.085),4);
    const warm=m ? -step(m.warm*1.65,25) : step(Math.cos((h-63)*Math.PI/180)*clamp01(c/.06)*.045,25);
    const tint=step((m?.green??0)*2.2,25);
    const flat=balance*step(clamp01((.55-(hi-lo))/.32)*clamp01((lo-.04)/.18),4);
    if(dark||ev>0)lifted++;
    if(hot)recovered++;
    const adjusted=dark||hot||ev||muted||vivid||flat||color*(Math.abs(warm)+Math.abs(tint));
    const t=adjusted?{
      ...tone,
      shadows:clamp(tone.shadows+dark*.66,-1,1),
      exposure:clamp(tone.exposure+ev+dark*.16*clamp01((1-hi)/.28),-1.5,1.5),
      highlights:clamp(tone.highlights-dark*.11-hot*.4,-1,1),
      saturation:clamp(tone.saturation+muted*.19-vivid*.12,-1,.5),
      temperature:clamp(tone.temperature+color*warm,-.5,.5),
      tint:clamp(tone.tint+color*tint,-.5,.5),
      contrast:clamp(tone.contrast+flat*.13,-.5,.5),
    }:tone;
    const local=tone.locals?.[id];
    if(local||adjusted){
      const {locals,...merged}=t;
      for(const k of ['exposure','contrast','temperature','saturation','shadows','highlights'] as const){
        const limit=k==='exposure'?2:k==='temperature'?.65:1;
        merged[k]=clamp(t[k]+(local?.[k]??0),-limit,limit);
      }
      table.set(id,merged);
    }
    if(amount&&p.isHDR&&p.headroom>1.03&&hdr.length>1){
      // Normalize excess light in stops, with limited compensation for graded exposure.
      const stops=Math.log2(Math.max(.05,target-1)/(p.headroom-1));
      const gain=step(2**(amount*clamp(stops-(table.get(id)?.exposure??t.exposure)*.36,-1.32,.68)),20);
      if(gain!==1)gains.set(id,gain);
    }
  }
  return {table,gains,target,lifted,recovered,hdrCount:hdr.length};
}

export function gradeFilters(tone: ToneConfig, photos: readonly import('./types').PhotoAsset[]) {
  const {table,gains} = planGrades(tone, photos);
  const defs = new Map<string, ComputedGradeLUT>();
  const ids = new Map<string, string>();
  const register = (t: ToneConfig) => {
    const key = [t.shadows,t.exposure,t.saturation,t.temperature,t.contrast,t.highlights,t.tint].join(',');
    const found = ids.get(key);
    if (found) return found;
    const lut = computeGradeLUT(t);
    const id = 'yohaku-grade-' + defs.size;
    if (!lut.isIdentity) defs.set(id, lut);
    const filter = lut.isIdentity ? 'none' : 'url(#' + id + ')';
    ids.set(key, filter);
    return filter;
  };
  const base = register(tone);
  const byPhoto = new Map<string,string>();
  for (const [id,t] of table) byPhoto.set(id,register(t));
  return { defs,gains,table, filter: (id: string) => byPhoto.get(id) ?? base };
}

// Small, fixed schema shared with the local thumbnail endpoint. No paths or EXIF.
export const proofFields=['strength','exposure','contrast','highlights','shadows','temperature','tint','saturation','fade','hdrHeadroom'] as const;
export function proofSettings(tone:ToneConfig){
  return [tone.preset,...proofFields.map(k=>tone[k]),tone.expandSDR??0].join(',');
}
export function readProofSettings(raw:string){
  const [preset,...settings]=raw.split(',');
  const expandSDR=settings.length===proofFields.length+1?Number(settings.pop()):0;
  if(!Number.isFinite(expandSDR)||expandSDR<0||expandSDR>1)return;
  if(!Object.hasOwn(FILM_GRADE_PROFILES,preset)||settings.length!==proofFields.length)return;
  const nums=settings.map(Number);
  if(nums.some(v=>!Number.isFinite(v)||Math.abs(v)>8))return;
  return JSON.stringify({preset,expandSDR,...Object.fromEntries(proofFields.map((k,i)=>[k,nums[i]])),
    hdrEnabled:true,liftShadows:0,softContrast:0,warmth:0});
}
