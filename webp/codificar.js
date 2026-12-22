// Safari (iPhone) no sabe crear WebP desde un canvas. Este módulo lo hace y solo se descarga en ese caso.
import iniciar from './webp_enc.js';
const opciones={quality:75,target_size:0,target_PSNR:0,method:4,sns_strength:50,filter_strength:60,filter_sharpness:0,filter_type:1,partitions:0,segments:4,pass:1,show_compressed:0,preprocessing:0,autofilter:0,partition_limit:0,alpha_compression:1,alpha_filtering:1,alpha_quality:100,lossless:0,exact:0,image_hint:0,emulate_jpeg_size:0,thread_level:0,low_memory:0,near_lossless:100,use_delta_palette:0,use_sharp_yuv:0};
let modulo;
export async function webp(canvas){
  modulo??=iniciar({noInitialRun:true});
  const m=await modulo.catch(e=>{modulo=null;throw e});
  const d=canvas.getContext('2d').getImageData(0,0,canvas.width,canvas.height),r=m.encode(d.data,d.width,d.height,opciones);
  if(!r)throw Error('No se pudo crear el WebP');
  return new Blob([r],{type:'image/webp'});
}
