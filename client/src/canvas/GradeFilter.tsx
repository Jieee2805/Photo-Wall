import React from 'react';
import type {ComputedGradeLUT} from '@shared/colorGrading';

export function GradeFilter({id,lut:gradeLUT}:{id:string;lut:ComputedGradeLUT}){
  return (
    <filter id={id} colorInterpolationFilters="sRGB">
            <feComponentTransfer>
              <feFuncR type="table" tableValues={gradeLUT.svgRValues} />
              <feFuncG type="table" tableValues={gradeLUT.svgGValues} />
              <feFuncB type="table" tableValues={gradeLUT.svgBValues} />
            </feComponentTransfer>
            {Math.abs(gradeLUT.saturation - 1) > 0.01 && (
              <feColorMatrix type="saturate" values={gradeLUT.saturation.toFixed(3)} />
            )}
          </filter>
  );
}
