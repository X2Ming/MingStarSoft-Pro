# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

"""Small functional checks. Use the packaged InDeBackend/runtime/python.exe."""
import sys, json, tempfile, unittest
from pathlib import Path
import numpy as np
src=Path(__file__).resolve().parent.parent
sys.path.insert(0,str(src))
import lab_runner as lab
lab.connect(Path(sys.argv.pop(1)))

class TestTiles(unittest.TestCase):
    def test_axis(self):
        for k in ('conv','stars','noise'):
            for n in (8,221,512,513,755,1024,1822,5504,8256):
                coords,band=lab.e.cli_axis_origins(n,512,lab.e.GEOM[k][0],.2)
                ax=lab.axis(n,k,.2)
                self.assertEqual(coords,[a[0] for a in ax])
                expected=lab.e.cli_axis_weights(n,512,.2,len(coords))
                total=np.zeros(n)
                for i,(_,part,tile,weight) in enumerate(ax):
                    np.testing.assert_allclose(weight,expected[i,part],rtol=0,atol=1e-15)
                    self.assertEqual(part.stop-part.start,tile.stop-tile.start)
                    total[part]+=weight
                np.testing.assert_allclose(total,1,atol=1e-12)
    def test_stream(self):
        for w,h in ((8,48),(512,512),(519,513),(700,435),(1025,864),(1300,1643),(24577,16)):
            im=np.random.default_rng(92).random((h,w,3),dtype=np.float32)
            for kind in ('conv','stars','noise'):
                out=np.empty_like(im)
                a=lab.worker._arguments(kind,{'iterations':1},False)
                def model(y,x):
                    size=lab.e.GEOM[kind][0]
                    i=lab.e._window_with_boundary(im,y,x,size,'constant')
                    return i[256:768,256:768] if size>512 else i
                def flush(y,pix):
                    if lab.across_columns(w,h):out[:,y:y+pix.shape[1]]=pix
                    else:out[y:y+len(pix)]=pix
                lab.fuse(a,w,h,model,flush,lambda n,m:None)
                np.testing.assert_allclose(out,im,rtol=0,atol=2e-7)
    def test_measure(self):
        for w,h in [(768,640),(2000,2001),(703,511)]:
            a=np.random.default_rng(9).random((h,w,3),dtype=np.float32)
            np.testing.assert_allclose(lab.measure('conv',a),lab.e._conv_norm_params(a),atol=1e-13)
            for k,r in [('noise',lab.e.noise_params(a)),('stars',lab.e.stars_ml11_stats(a))]:
                p=lab.measure(k,a)
                np.testing.assert_allclose(p[:2],r[:2],atol=2e-14)
                np.testing.assert_allclose(p[2],r[2],atol=2e-14)
    def test_input(self):
        with tempfile.TemporaryDirectory() as folder:
            folder=Path(folder)
            w,h=630,578
            a=np.random.default_rng(5).integers(0,65535,(h,w,3),dtype='<u2')
            for y in range(0,h,256):
                a[y:y+256].tofile(folder/f'lab-src-{y}.bin')
            b=np.empty((300,420,3),np.float32)
            lab.read_source(folder,w,h,67,199,b,False)
            np.testing.assert_array_equal(b,a[199:499,67:487].astype('f4')/65535)
            alpha=np.full((256,w),65535,dtype='<u2')
            alpha[:23]=0;alpha[23:,0:77]=0
            alpha.tofile(folder/'alpha-0.bin')
            lab.read_source(folder,w,h,0,0,b,True)
            np.testing.assert_array_equal(b[0,0],b[23,77])
            (folder/'lab-src-0.bin').write_bytes(b'')
            with self.assertRaises(ValueError):lab.read_source(folder,w,h,0,0,b,False)


    def test_tiny_conv(self):
        # The 05 wrapper mirrors small images before normalization and crops afterwards.
        # Force a nonlinear transform that would disagree if padding were simply omitted.
        for w,h in ((8,8),(480,384),(578,312),(222,778),(512,512),(511,515)):
            with tempfile.TemporaryDirectory() as tmp:
                from unittest.mock import patch
                root=Path(tmp)
                a=np.random.default_rng(113).uniform(.02,.7,size=(h,w,3)).astype('f4')
                target=np.zeros_like(a)
                args=lab.worker._arguments('conv',dict(device='cpu'),False)
                pad,_=lab.e._pad_to_min_window(a,512)
                expected=lab.e._conv_norm_params(pad)
                class Identity:
                    def get_providers(self):return ['CPUExecutionProvider']
                    def disable_fallback(self):pass
                    def run(self,names,feed):
                        np.testing.assert_allclose(feed['parameters'][0,-1],expected[2],atol=1e-6)
                        return [feed['input']]
                with patch.object(lab.runtime,'make_session',return_value=Identity()),patch.object(lab,'progress'):
                    lab.run_stage(a,args,lab.BandOutput(root,w,h),target,0,1)
                np.testing.assert_allclose(a,target,atol=1e-6)
                data=np.concatenate([np.fromfile(root/f'conv-{y}.bin','<u2') for y in range(0,h,256)])
                np.testing.assert_allclose(data.reshape(a.shape),np.rint(a*65535),rtol=0,atol=1)

    def test_automatic_fallback(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as tmp:
            job=Path(tmp)
            root=job/'result'
            root.mkdir()
            w,h=525,840
            data=np.random.default_rng(29).integers(600,26000,(h,w,3),dtype='<u2')
            for y in range(0,h,256):data[y:y+256].tofile(job/f'lab-src-{y}.bin')
            (job/'lab-source.json').write_text(json.dumps(dict(w=w,h=h,profile='sRGB')))
            options=dict(device='auto',conv=True)
            (root/'request.json').write_text(json.dumps(dict(params=options)))
            class Session:
                def __init__(self,device):self.device=device;self.i=0
                def get_providers(self):return ['DmlExecutionProvider'] if self.device=='auto' else ['CPUExecutionProvider']
                def disable_fallback(self):pass
                def run(self,names,feed):
                    self.i+=1
                    if self.device=='auto':
                        if self.i==3:raise RuntimeError('simulated GPU loss on a later tile')
                        return [feed['input']*.1]
                    return [feed['input']]
            with patch.object(lab.runtime,'make_session',side_effect=lambda path,d:Session(d)),patch.object(lab,'progress'):
                lab.process(root)
            result=json.loads((root/'result.json').read_text())
            self.assertEqual(result['stages'][0]['device'],'cpu')
            self.assertTrue(result['stages'][0]['fallback'])
            stored=np.concatenate([np.fromfile(root/f'conv-{y}.bin','<u2') for y in range(0,h,256)])
            np.testing.assert_allclose(stored.astype('i4'),data.ravel().astype('i4'),rtol=0,atol=1)
            self.assertFalse(list(root.glob('*.f32')))

    def test_bad_request(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as tmp:
            job=Path(tmp)
            folder=job/'out';folder.mkdir()
            (job/'lab-source.json').write_text(json.dumps(dict(w=520,h=480)))
            for opt,region in [({},None),({'noise':True,'device':'broken'},None),({'conv':True},[-1,0,8,8]),
                               ({'noise':True,'iterations':6},None),({'conv':True,'ss':2},None)]:
                (folder/'request.json').write_text(json.dumps(dict(params=opt,region=region)))
                with self.assertRaises(ValueError):lab.process(folder)
            (folder/'request.json').write_text(json.dumps(dict(params={'conv':True})))
            with patch.object(lab.shutil,'disk_usage',return_value=type('Disk',(),{'free':0})()):
                with self.assertRaises(OSError):lab.process(folder)
            self.assertFalse((folder/'result.json').exists())

if __name__=='__main__':unittest.main()
