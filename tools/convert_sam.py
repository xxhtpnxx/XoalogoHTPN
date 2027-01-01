# Chuyển MobileSAM (Apache-2.0, github.com/ChaoningZhang/MobileSAM) sang Core ML cho iOS 15+.
import hashlib, sys
import coremltools as ct, numpy as np, torch
from torch import nn
from torch.nn import functional as F
sys.path.insert(0, 'MobileSAM')
from mobile_sam import sam_model_registry
from mobile_sam.modeling.tiny_vit_sam import TinyViTBlock

W = 'MobileSAM/weights/mobile_sam.pt'
assert hashlib.sha256(open(W, 'rb').read()).hexdigest() == '6dbb90523a35330fedd7f1d3dfc66f995213d81b29a5ca8108dbcdd4e37d6c2f', 'sai SHA-256'
sam = sam_model_registry['vit_t'](checkpoint=W).eval()
img = torch.rand(1, 3, 1024, 1024) * 255
mean, std = torch.tensor([123.675, 116.28, 103.53]).view(1, 3, 1, 1), torch.tensor([58.395, 57.12, 57.375]).view(1, 3, 1, 1)
with torch.no_grad(): ref = sam.image_encoder((img - mean) / std)

def block(self, x):  # như bản gốc nhưng bỏ chiều batch: Core ML chỉ nhận tối đa 5 chiều
    H, Wd = self.input_resolution; ws = self.window_size; _, L, C = x.shape; C = int(C); L = H * Wd
    r = x
    if H == ws and Wd == ws: x = self.attn(x)
    else:
        x = x.view(1, H, Wd, C); pb, pr = (ws - H % ws) % ws, (ws - Wd % ws) % ws
        if pb or pr: x = F.pad(x.permute(0, 3, 1, 2), (0, pr, 0, pb)).permute(0, 2, 3, 1)
        pH, pW = H + pb, Wd + pr; a, b = pH // ws, pW // ws
        x = x.reshape(a, ws, b, ws, C).transpose(1, 2).reshape(a * b, ws * ws, C)
        x = self.attn(x)
        x = x.view(a, b, ws, ws, C).transpose(1, 2).reshape(1, pH, pW, C)
        x = x[:, :H, :Wd].reshape(1, L, C)
    x = r + x
    x = self.local_conv(x.transpose(1, 2).reshape(1, C, H, Wd)).view(1, C, L).transpose(1, 2)
    return x + self.mlp(x)
TinyViTBlock.forward = block

class Enc(nn.Module):
    def __init__(s): super().__init__(); s.e = sam.image_encoder; s.register_buffer('m', mean); s.register_buffer('d', std)
    def forward(s, x): return s.e((x - s.m) / s.d)

class Dec(nn.Module):  # points: 1x1x2 toạ độ 0..1024, một lần chạm
    def __init__(s):
        super().__init__(); s.p, s.d = sam.prompt_encoder, sam.mask_decoder
        s.register_buffer('pe', s.p.get_dense_pe()); s.register_buffer('dense', s.p.no_mask_embed.weight.reshape(1, -1, 1, 1).expand(1, -1, 64, 64).clone())
    def forward(s, emb, pt):
        e = s.p.pe_layer._pe_encoding((pt + 0.5) / 1024) + s.p.point_embeddings[1].weight
        d = s.d
        tok = torch.cat((d.iou_token.weight[None], d.mask_tokens.weight[None], e, s.p.not_a_point_embed.weight[None]), 1)
        hs, src = d.transformer(emb + s.dense, s.pe, tok)
        up = d.output_upscaling(src.transpose(1, 2).reshape(1, 256, 64, 64))
        h = torch.stack([d.output_hypernetworks_mlps[i](hs[:, 1 + i]) for i in range(4)], 1)
        return (h @ up.reshape(1, 32, 65536)).reshape(1, 4, 256, 256), d.iou_prediction_head(hs[:, 0])

enc, dec = Enc().eval(), Dec().eval(); pt = torch.tensor([[[400., 500.]]])
with torch.no_grad():
    e = enc(img); print('lech encoder', (e - ref).abs().max().item()); assert (e - ref).abs().max() < 1e-2
    sp, de = sam.prompt_encoder(points=(pt, torch.ones(1, 1)), boxes=None, masks=None)
    m0, i0 = sam.mask_decoder.predict_masks(ref, sam.prompt_encoder.get_dense_pe(), sp, de); m1, i1 = dec(ref, pt)
    print('lech decoder', (m0 - m1).abs().max().item()); assert (m0 - m1).abs().max() < 1e-2
    je, jd = torch.jit.trace(enc, img), torch.jit.trace(dec, (e, pt))
opt = dict(convert_to='mlprogram', minimum_deployment_target=ct.target.iOS15, skip_model_load=True)
a = ct.convert(je, inputs=[ct.ImageType(name='image', shape=(1, 3, 1024, 1024))], outputs=[ct.TensorType(name='embedding', dtype=np.float32)], compute_precision=ct.precision.FLOAT16, **opt)
b = ct.convert(jd, inputs=[ct.TensorType(name='embedding', shape=(1, 256, 64, 64), dtype=np.float32), ct.TensorType(name='point', shape=(1, 1, 2), dtype=np.float32)],
    outputs=[ct.TensorType(name='masks', dtype=np.float32), ct.TensorType(name='scores', dtype=np.float32)], compute_precision=ct.precision.FLOAT32, **opt)
for m, n in ((a, 'SamEnc'), (b, 'SamDec')): m.author = 'ChaoningZhang et al. (MobileSAM)'; m.license = 'Apache-2.0'; m.save(n + '.mlpackage')
print('xong')
