# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
"""StarSoft Desktop Lab. One local operation per process. No server or installation."""
import ctypes
import gc
import json
import math
from pathlib import Path
import shutil
import sys
import time
import traceback

import numpy as np

BAND = 256
SIDE = 512
WINDOWED_PIXELS = 16_000_000


def across_columns(width, height):
    # Prefer sequential horizontal I/O. For extreme panoramas, rotate the rolling
    # sum (never the model pixels) to bound the width of the accumulation buffer.
    return width > max(24576, height)


def connect(backend):
    global e, worker, runtime
    sys.path[:0] = [str(backend / 'tools'), str(backend / 'engine')]
    import inde_worker as worker
    import inde_runtime as runtime
    import run_models as e


def progress(key, fraction, **detail):
    print(json.dumps(dict(stage=key, fraction=round(fraction, 6), **detail),
                     ensure_ascii=True), flush=True)


def read_source(job, width, height, x, y, dest, transparent):
    """Read only the source rows intersecting the selected region, in the source ICC space."""
    h, w = dest.shape[:2]
    last = -1
    for top in range(y // BAND * BAND, y+h, BAND):
        count = min(BAND, height - top)
        lo, hi = max(y, top), min(y+h, top+count)
        def read(key, channels):
            f = job / f'{key}-{top}.bin'
            if f.stat().st_size != 2 * width * count * channels:
                raise ValueError('输入分带缺失或长度不匹配。')
            data = np.memmap(f, mode='r', dtype='<u2', shape=(count, width, channels))
            return data[lo-top:hi-top, x:x+w]
        if not transparent and isinstance(dest,WindowedFrame):
            dest[lo-y:hi-y] = read('lab-src',3)/np.float32(65535)
            continue
        part = dest[lo-y:hi-y]
        np.divide(read('lab-src', 3), np.float32(65535), out=part)
        if not transparent:
            continue
        if not (job / f'alpha-{top}.bin').exists():
            if last + 1 < lo-y:
                dest[last+1:lo-y] = part[0]
            last = hi-y-1
            continue
        valid = read('alpha', 1)[:, :, 0] > 0
        # Only fill missing context for the networks. PS receives the original alpha.
        for i in np.flatnonzero(valid.any(axis=1)):
            line = part[i]
            if not valid[i].all():
                good = np.flatnonzero(valid[i])
                missing = np.flatnonzero(~valid[i])
                for c in range(3):
                    line[missing,c] = np.interp(missing,good,line[good,c])
            row = lo-y+i
            if row > last+1:
                dest[last+1:row] = line
            last = row
    if transparent:
        if last < 0:
            raise ValueError('所选区域完全透明，请重新定位到星空。')
        if last < h-1:
            dest[last+1:] = dest[last]


def axis(length, kind, overlap):
    """Take the public tile origins and the same Hann ramps as the InDe backend."""
    window, side = e.GEOM[kind]
    starts, band = e.cli_axis_origins(length, side, window, overlap)
    ramp = .5 * (1.0 + np.cos(np.pi*(np.arange(band)+1.0)/(band+1.0)))
    step = length / len(starts)
    result = []
    for i, start in enumerate(starts):
        origin = start+(window-side)//2
        lo, hi = max(0,origin), min(length,origin+side)
        a, b = int(i*step+.5), int((i+1)*step+.5)
        xs = np.arange(lo, hi)
        weight = ((xs>=a) & (xs<b)).astype(np.float64)
        for edge, values in ((a,ramp[::-1]),(b,ramp)):
            if edge in (0,length):
                continue
            ix = xs-edge+band//2
            at = (ix>=0) & (ix<band)
            weight[at] = values[ix[at]]
        result.append((start, slice(lo,hi), slice(lo-origin,hi-origin), weight))
    return result


def fuse(args, w, h, model, flush, tick):
    """One rolling tile row instead of a full-resolution float RGBA accumulator."""
    xs = axis(w,args.product,args.overlap)
    ys = axis(h,args.product,args.overlap)
    dtype = np.float32 if args.product=='conv' else np.float64
    # Accumulate across the shorter dimension. Never rotate model pixels.
    across = across_columns(w,h)
    lines, cols = (xs, ys) if across else (ys, xs)
    n, m = (w,h) if across else (h,w)
    acc = np.zeros((min(n,SIDE),m,4),dtype)
    done = 0
    for i,(a,span,cut,wa) in enumerate(lines):
        rows = span.stop-span.start
        for b,region,sub,wb in cols:
            tile = model(b,a).transpose(1,0,2) if across else model(a,b)
            weights = np.outer(wa,wb)[:,:,None]
            chunk = acc[:rows,region]
            chunk[:,:,:3] += tile[cut,sub] * weights
            chunk[:,:,3:] += weights
            done += 1
            tick(done,len(xs)*len(ys))
        end = lines[i+1][1].start if i+1 < len(lines) else n
        count = end-span.start
        for offset in range(0,count,64):
            part = acc[offset:min(count,offset+64)]
            if np.any(part[:,:,3] <= 0):
                raise ValueError('模型分块未覆盖全部像素。')
            value = part[:,:,:3]/part[:,:,3:]
            if across:
                flush(span.start+offset,value.transpose(1,0,2))
            else:
                flush(span.start+offset,value)
        if count < rows:
            acc[:rows-count] = acc[count:rows]
        acc[rows-count:] = 0


def measure(key, image):
    h,w = image.shape[:2]
    if key == 'conv':
        if h>8*w:
            return e._conv_norm_params(image[::max(1,(h+2047)//2048),::max(1,(w+2047)//2048)])
        if h*w <= WINDOWED_PIXELS:
            return e._conv_norm_params(image)
        # Same nearest-neighbour thumbnail, without copying three full float planes.
        cy,cx = int(h*e.CROP_FRAC),int(w*e.CROP_FRAC)
        box = image[cy:h-cy,cx:w-cx]
        H,W = box.shape[:2]
        tw = e.THUMB
        th = max(1, min(4096, round(H*tw/W)))
        yy = np.floor(np.arange(th)*(1.0/(th/H))).astype(int)
        xx = np.floor(np.arange(tw)*(1.0/(tw/W))).astype(int)
        vals = box[np.ix_(yy,xx)].astype(np.float64).ravel()
        p = e._quantile_interp(np.sort(vals[vals>0]), e.QUANTILE)
        if p>=1:
            return 0.,1.,math.log10(1/math.asinh(1))
        v = (vals-p)/(1-p)
        median = float(np.partition(v,len(v)//2)[len(v)//2])
        g = 1. if median <= 1e-6 else min(max(.2/((median+.1)*median+1e-12),1.),1e6)
        return p,g,math.log10(g/math.asinh(g))
    if key=='stars' and (h*w>WINDOWED_PIXELS or max(w,h)>32000):
        # Preserve Lab 0.9.3's sampled ML11 normalization for large images.
        image = image[::max(1,(h+2047)//2048),::max(1,(w+2047)//2048)]
        h,w = image.shape[:2]
    top,left=h//50,w//50
    n = (h-2*top)*(w-2*left)
    step = math.ceil(math.sqrt(n/(1<<22))) if key=='noise' else 1
    medians, means, lows = [], [], []
    for i in range(3):
        sample = image[top:h-top:step,left:w-left:step,i].flatten()
        means.append(sample.mean(dtype=np.float64))
        sample.partition(len(sample)//2)
        medians.append(float(sample[len(sample)//2]))
        if key=='stars':
            lows.append(max(0.,float(sample.min())))
        else:
            k = max(1,int(n*1e-7))
            tail = np.full(k,np.inf,np.float32)
            for y in range(top,h-top,BAND):
                row = image[y:min(y+BAND,h-top),left:w-left,i].flatten()
                row.partition(min(k,len(row))-1)
                tail = np.sort(np.concatenate((tail,row[:k])))[:k]
            lows.append(float(tail[-1]))
    black = np.array(medians) - np.max(np.subtract(medians,lows))
    R = 1.0 - float(black.min())
    if R <= 0:
        R = 1.0
    T = float(np.mean((np.array(means)-black)/R))
    target = .18 if key=='noise' else .2
    m = (target-1.0)*T/((2.0*target-1.0)*T-target)
    return R,m,black.tolist()


def apply_tile(session, args, image, norm, y, x):
    key = args.product
    size,side = e.GEOM[key]
    h,w = image.shape[:2]
    lo,left = max(0,y),max(0,x)
    im = image[lo:y+size,left:x+size]
    if key=='noise':
        if im.shape[:2]!=(size,size):
            im = e._window_with_boundary(image,y,x,size,'reflect')
        first = cur = e.mtf_forward(im,*norm)
        for k in range(args.noise_it):
            res = session.run(None,{'input':cur.astype(np.float32)[None]})[0][0]
            cur = cur+(res-cur)/(args.noise_it-k)
        return first+args.noise_dn*(cur-first)
    tile = np.zeros((1,size,size,3),np.float32)
    target = tile[0,lo-y:lo-y+len(im),left-x:left-x+im.shape[1]]
    if key=='conv':
        target[:] = e.norm_forward(im,'conv',*norm[:2])
        feed = {'input':tile,'parameters':e._conv_model_parameters(args,norm[2])}
    else:
        target[:] = e.mtf_forward(im,*norm)
        feed = {'input:0':tile}
    block = session.run(None,feed)[0][0]
    c = (block.shape[0]-side)//2
    return block[c:c+side,c:c+side]


class WindowedFrame:
    """Keep a mapping alive for the requested slice only, even for a 300 MP file."""
    def __init__(self, path, shape, mode):
        self.path, self.shape, self.mode = path, shape, mode

    def __getitem__(self, key):
        return np.memmap(self.path, dtype='<f4', mode=self.mode, shape=self.shape)[key]

    def __setitem__(self, key, value):
        # A full-width band can be written sequentially without dirtying a large
        # mapping. Alpha gap filling and column-oriented panoramas use NumPy slicing.
        if isinstance(key,slice) and value.ndim==3 and value.shape[1:]==self.shape[1:]:
            start,end,step=key.indices(self.shape[0])
            if step==1 and end-start==len(value):
                with self.path.open('r+b') as stream:
                    stream.seek(start*self.shape[1]*12)
                    np.ascontiguousarray(value,dtype='<f4').tofile(stream)
                return
        np.memmap(self.path, dtype='<f4', mode=self.mode, shape=self.shape)[key] = value


def active_frame(path, shape, mode='r'):
    if shape[0]*shape[1] > WINDOWED_PIXELS:
        return WindowedFrame(path, shape, mode)
    return np.memmap(path,dtype='<f4',mode=mode,shape=shape)


def mapped(path, shape):
    with path.open('wb') as stream:
        stream.truncate(shape[0]*shape[1]*shape[2]*4)
    return active_frame(path, shape, 'r+')


class BandOutput:
    """Write RGB16 little-endian 256-line planes, including portrait and panorama inputs."""
    def __init__(self, folder, width, height):
        self.folder,self.w,self.h = folder,width,height
        self.across = across_columns(width,height)

    def save(self, name, offset, pix):
        if not np.isfinite(pix).all():
            raise ValueError('模型输出为非有限值。请改用 CPU 重试。')
        u16 = np.rint(np.clip(pix,0.,1.)*65535).astype('<u2')
        if self.across:
            for y in range(0,self.h,BAND):
                f = self.folder/f'{name}-{y}.bin'
                buf = np.memmap(f,dtype='<u2',mode='r+' if offset else 'w+',
                                shape=(min(BAND,self.h-y),self.w,3))
                buf[:,offset:offset+pix.shape[1]] = u16[y:y+BAND]
                del buf
            return
        end = offset+len(pix)
        for y in range(offset//BAND*BAND,end,BAND):
            with (self.folder/f'{name}-{y}.bin').open('wb' if y>=offset else 'ab') as f:
                u16[max(y-offset,0):min(y+BAND-offset,len(pix))].tofile(f)


def run_stage(image, args, out, next_image, position, total):
    h,w = image.shape[:2]
    key = args.product
    # The 05 bridge mirrors small inputs before computing the InDeConv normalization.
    # Crop after the model, before handing an image to the next stage.
    if key=='conv' and min(w,h)<SIDE and max(w,h)<=32000:
        image,_ = e._pad_to_min_window(image,SIDE)
    work_h,work_w = image.shape[:2]
    out.across = across_columns(work_w,work_h)
    started = time.perf_counter()
    progress(key,position/total,device='loading')
    norm = measure(key,image)
    if not np.isfinite(norm[0]) or (key=='conv' and norm[0]>=1):
        raise ValueError('输入高光已全部饱和，无法估计反卷积参数。')
    path = e.MODELS/e.FILES[key]
    if not path.is_file():
        raise FileNotFoundError('缺少 '+path.name+'，请完整解压含 Lab 的版本。')
    session = runtime.make_session(path,args.device)
    providers = session.get_providers()
    device = 'dml' if 'DmlExecutionProvider' in providers else ('coreml' if 'CoreMLExecutionProvider' in providers else 'cpu')
    session.disable_fallback()
    loaded = time.perf_counter()
    timing = {'key':key,'device':device,'load':round(loaded-started,4)}
    def tile(y,x):
        return apply_tile(session,args,image,norm,y,x)
    def tick(n,count):
        if n==1:
            timing.update(first=round(time.perf_counter()-loaded,4),tiles=count)
        progress(key,(position+n/count)/total,device=device,tile=n,count=count)
    def emit(offset,avg):
        if offset >= (w if out.across else h):
            return
        avg = avg[:h,:w-offset] if out.across else avg[:h-offset,:w]
        dest = (slice(None),slice(offset,offset+avg.shape[1])) if out.across else slice(offset,offset+len(avg))
        if key=='conv':
            values = np.clip(e.norm_inverse(avg,key,*norm[:2]),0.,1.)
        else:
            values = np.clip(e.mtf_inverse(avg,*norm),0.,1.)
        if key=='stars':
            points = image[dest].astype(np.float64)-values
            if args.unscreen:
                # 05's finite inverse-screen series avoids division by near-white pixels.
                factor = 1.0+values
                power = values
                for _ in range(2,10):
                    power = power*values
                    factor += power
                points *= factor
            out.save('bg',offset,values.astype(np.float32))
            out.save('in',offset,points.astype(np.float32))
        else:
            values = values.astype(np.float32)
            if next_image is not None:
                next_image[dest] = values
            out.save(key,offset,values)
    fuse(args,work_w,work_h,tile,emit,tick)
    timing['elapsed'] = round(time.perf_counter()-started,4)
    return timing


def peak_working_set():
    """Process peak memory in MiB (Windows working set / macOS & POSIX maxrss)."""
    if sys.platform=='win32':
        counters=(ctypes.c_size_t*12)()
        counters[0]=ctypes.sizeof(counters)
        if ctypes.windll.psapi.GetProcessMemoryInfo(ctypes.c_void_p(-1),ctypes.byref(counters),ctypes.sizeof(counters)):
            return round(counters[1]/2**20,1)
    else:
        try:
            import resource
            rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
            return round(rss / (2**20 if sys.platform=='darwin' else 2**10), 1)
        except Exception:
            pass
    return None


def process(folder):
    job = folder.parent
    meta = json.loads((job/'lab-source.json').read_text('utf-8-sig'))
    request = json.loads((folder/'request.json').read_text('utf-8-sig'))
    W,H = meta['w'],meta['h']
    x,y,w,h = request.get('region') or [0,0,W,H]
    if (min(x,y)<0 or min(w,h)<8 or x+w>W or y+h>H or max(W,H)>65535 or W*H>320000000):
        raise ValueError('Lab 输入或预览区域尺寸无效。')
    params = request['params']
    order = [k for k,f in [('conv','conv'),('noise','noise'),('stars','separate')] if params.get(f)]
    if not order:
        raise ValueError('请至少启用一个处理步骤。')
    if params.get('device','auto') not in ('auto','dml','coreml','cpu'):
        raise ValueError('未知计算设备。')
    tools = [worker._arguments(key,params,False) for key in order]
    count = len(order)
    planes = count+int('stars' in order)
    needed = w*h*((24 if count>1 else 12)+6*planes)+96*1024**2
    if shutil.disk_usage(folder).free<needed:
        raise OSError('Lab 暂存盘空间不足，当前处理还需要约 %.1f GiB。'%(needed/2**30))
    progress('read',0)
    started = time.perf_counter()
    previous = folder/'input.f32'
    image = mapped(previous,(h,w,3))
    read_source(job,W,H,x,y,image,meta.get('transparent',False))
    # Release dirty input pages before model loading. One network is live at a time.
    del image
    results = []
    out = BandOutput(folder,w,h)
    for idx,args in enumerate(tools):
        current = active_frame(previous,(h,w,3))
        file = folder/(args.product+'.f32')
        following = mapped(file,current.shape) if idx+1<count else None
        try:
            result = run_stage(current,args,out,following,idx,count)
        except Exception as ex:
            is_provider=type(ex).__module__.startswith('onnxruntime') or isinstance(ex,(RuntimeError,MemoryError))
            if args.device!='auto' or not is_provider:
                raise
            reason=type(ex).__name__
            progress(args.product,idx/count,device='retry-cpu',message=reason+'，重新计算当前步骤')
            ex.__traceback__ = None
            gc.collect()
            args.device = 'cpu'
            result = run_stage(current,args,out,following,idx,count)
            result.update(fallback=True,fallbackReason=reason)
        del current,following
        gc.collect()
        previous.unlink()
        previous = file
        result['processPeakMiB']=peak_working_set()
        results.append(result)
    reply = dict(version=1,engine='InDe-1.0.3',region=[x,y,w,h],params=params,stages=results,
                 peakMiB=peak_working_set(),seconds=round(time.perf_counter()-started,4))
    if 'stars' in order:
        source = dict(w=w,h=h,mode='stars',screen=bool(params.get('unscreen')),profile=meta['profile'],
                      depth=16,dpi=meta.get('dpi',300),input='InDeStars · 星点',background='InDeStars · 无星背景',
                      lab=dict(version=1,engine='InDe-1.0.3',params=params,original=meta.get('input','')))
        (folder/'source.json').write_text(json.dumps(source),encoding='utf8')
    (folder/'result.json').write_text(json.dumps(reply),encoding='utf8')
    progress('done',1,seconds=reply['seconds'])


if __name__=='__main__':
    work = Path(sys.argv[2]).resolve()
    try:
        connect(Path(sys.argv[1]).resolve())
        process(work)
    except Exception as ex:
        progress('error',0,message=str(ex)[:500])
        traceback.print_exc()
        sys.exit(1)
    finally:
        for name in ['input.f32','conv.f32','noise.f32']:
            (work/name).unlink(missing_ok=True)
