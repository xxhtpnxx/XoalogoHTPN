# Chuyển Real-ESRGAN general-x4v3 (BSD-3, github.com/xinntao/Real-ESRGAN) sang Core ML cho iOS 15+.
import hashlib, os, urllib.request
import coremltools as ct, torch
from torch import nn
from torch.nn import functional as F

BASE = 'https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/'
def weights(name, sha=None):
    if not os.path.exists(name): urllib.request.urlretrieve(BASE + name, name)
    got = hashlib.sha256(open(name, 'rb').read()).hexdigest(); print(name, got)
    assert sha in (None, got), 'sai SHA-256'
    return torch.load(name, map_location='cpu', weights_only=True)['params']

class SRVGG(nn.Module):  # đúng cấu trúc SRVGGNetCompact, 32 lớp, x4
    def __init__(self, f=64, n=32):
        super().__init__()
        b = [nn.Conv2d(3, f, 3, 1, 1), nn.PReLU(f)]
        for _ in range(n): b += [nn.Conv2d(f, f, 3, 1, 1), nn.PReLU(f)]
        b += [nn.Conv2d(f, 48, 3, 1, 1)]
        self.body = nn.ModuleList(b); self.up = nn.PixelShuffle(4)
    def forward(self, x):
        o = x
        for l in self.body: o = l(o)
        return torch.clamp(self.up(o) + F.interpolate(x, scale_factor=4.0, mode='nearest'), 0, 1) * 255

a = weights('realesr-general-x4v3.pth', '8dc7edb9ac80ccdc30c3a5dca6616509367f05fbc184ad95b731f05bece96292')
b = weights('realesr-general-wdn-x4v3.pth')
net = SRVGG(); net.load_state_dict({k: a[k] * .5 + b[k] * .5 for k in a}); net.eval()  # khử nhiễu vừa phải
x = torch.rand(1, 3, 512, 512)
with torch.no_grad(): jit = torch.jit.trace(net, x)
m = ct.convert(jit, convert_to='mlprogram', minimum_deployment_target=ct.target.iOS15, compute_precision=ct.precision.FLOAT16,
    inputs=[ct.ImageType(name='image', shape=x.shape, scale=1/255.0)], outputs=[ct.ImageType(name='output')], skip_model_load=True)
m.author = 'Xintao Wang et al. (Real-ESRGAN)'; m.license = 'BSD-3-Clause'
m.save('Sharp.mlpackage'); print('xong')
