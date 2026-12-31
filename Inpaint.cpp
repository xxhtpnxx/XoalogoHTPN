// Xoá vật thể bằng PatchMatch đa tỉ lệ: lấp vùng tô bằng các mảng nền lấy từ xung quanh.
#include "Inpaint.h"
#include <vector>
#include <algorithm>
#include <cmath>
#include <climits>
using std::vector; using std::min; using std::max;

namespace {
const int R = 3;            // patch 7x7
const int MAX_SIDE = 640;   // cạnh tối đa của vùng làm việc

struct Img { int w=0,h=0; vector<float> p; vector<uint8_t> m;
  Img(){} Img(int W,int H):w(W),h(H),p((size_t)W*H*3),m((size_t)W*H){}
  float *at(int x,int y){return &p[((size_t)y*w+x)*3];} };

struct Rng { uint32_t s=2463534242u; uint32_t next(){s^=s<<13;s^=s>>17;s^=s<<5;return s;}
  int in(int a,int b){return b<=a?a:a+(int)(next()%(uint32_t)(b-a+1));} };

// Thu nhỏ theo trung bình vùng, bỏ qua pixel bị tô để màu vật thể không lem ra.
Img shrink(Img &s,int W,int H){
  Img d(W,H);
  for(int y=0;y<H;y++) for(int x=0;x<W;x++){
    int x0=(int)((int64_t)x*s.w/W),x1=max(x0+1,(int)((int64_t)(x+1)*s.w/W));
    int y0=(int)((int64_t)y*s.h/H),y1=max(y0+1,(int)((int64_t)(y+1)*s.h/H));
    float c[3]={0,0,0};int n=0;bool hole=false;
    for(int j=y0;j<y1;j++)for(int i=x0;i<x1;i++){
      if(s.m[(size_t)j*s.w+i]){hole=true;continue;}
      float*q=s.at(i,j);for(int k=0;k<3;k++)c[k]+=q[k];n++;}
    float*o=d.at(x,y);for(int k=0;k<3;k++)o[k]=n?c[k]/n:0;
    d.m[(size_t)y*W+x]=hole;
  }
  return d; }

// Khởi tạo mức thô nhất: lấp dần từ mép vào trong.
void onion(Img &a){
  vector<uint8_t> m=a.m; bool left=true;
  while(left){ left=false; bool any=false; vector<uint8_t> n=m;
    for(int y=0;y<a.h;y++)for(int x=0;x<a.w;x++){ if(!m[(size_t)y*a.w+x])continue;
      float c[3]={0,0,0};int k=0;
      for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){int X=x+i,Y=y+j;
        if(X<0||Y<0||X>=a.w||Y>=a.h||m[(size_t)Y*a.w+X])continue;
        float*q=a.at(X,Y);for(int t=0;t<3;t++)c[t]+=q[t];k++;}
      if(k){float*o=a.at(x,y);for(int t=0;t<3;t++)o[t]=c[t]/k;n[(size_t)y*a.w+x]=0;any=true;}else left=true;}
    m.swap(n); if(!any)break; } }

struct Level {
  Img &a; Rng &rng; vector<uint8_t> src, tgt; vector<int> nx,ny; vector<float> nd; vector<int> srcList;
  Level(Img &A,Rng &r):a(A),rng(r){
    size_t N=(size_t)a.w*a.h; src.assign(N,0);tgt.assign(N,0);nx.assign(N,-1);ny.assign(N,-1);nd.assign(N,1e30f);
    vector<int> S((size_t)(a.w+1)*(a.h+1),0);
    for(int y=0;y<a.h;y++)for(int x=0;x<a.w;x++)
      S[(size_t)(y+1)*(a.w+1)+x+1]=S[(size_t)y*(a.w+1)+x+1]+S[(size_t)(y+1)*(a.w+1)+x]-S[(size_t)y*(a.w+1)+x]+(a.m[(size_t)y*a.w+x]?1:0);
    for(int y=0;y<a.h;y++)for(int x=0;x<a.w;x++){
      int x0=max(0,x-R),x1=min(a.w,x+R+1),y0=max(0,y-R),y1=min(a.h,y+R+1);
      int c=S[(size_t)y1*(a.w+1)+x1]-S[(size_t)y0*(a.w+1)+x1]-S[(size_t)y1*(a.w+1)+x0]+S[(size_t)y0*(a.w+1)+x0];
      size_t i=(size_t)y*a.w+x; tgt[i]=c>0;
      src[i]=(c==0&&x>=R&&y>=R&&x<a.w-R&&y<a.h-R); if(src[i])srcList.push_back((int)i);
    } }
  bool ok(int x,int y){return x>=0&&y>=0&&x<a.w&&y<a.h&&src[(size_t)y*a.w+x];}
  float dist(int x,int y,int sx,int sy,float best){
    float d=0;int n=0; int i0=max(-R,-x),i1=min(R,a.w-1-x);
    int j0=max(-R,-y),j1=min(R,a.h-1-y); n=(i1-i0+1)*(j1-j0+1); float lim=best*n;
    for(int j=j0;j<=j1;j++){ const float*p=a.at(x+i0,y+j),*q=a.at(sx+i0,sy+j);
      for(int i=0;i<(i1-i0+1)*3;i++){float t=p[i]-q[i];d+=t*t;}
      if(d>lim)return 1e30f; }
    return d/n; }
  void tryIt(int x,int y,int sx,int sy){ if(!ok(sx,sy))return; size_t i=(size_t)y*a.w+x;
    float d=dist(x,y,sx,sy,nd[i]); if(d<nd[i]){nd[i]=d;nx[i]=sx;ny[i]=sy;} }
  void seed(Level *c){
    for(int y=0;y<a.h;y++)for(int x=0;x<a.w;x++){size_t i=(size_t)y*a.w+x;if(!tgt[i])continue;
      int sx=-1,sy=-1;
      if(c){int X=min(c->a.w-1,x*c->a.w/a.w),Y=min(c->a.h-1,y*c->a.h/a.h);size_t k=(size_t)Y*c->a.w+X;
        if(c->nx[k]>=0){sx=x+(c->nx[k]-X)*a.w/c->a.w;sy=y+(c->ny[k]-Y)*a.h/c->a.h;}}
      if(!ok(sx,sy)){int r=srcList[rng.next()%srcList.size()];sx=r%a.w;sy=r/a.w;}
      nx[i]=sx;ny[i]=sy;} }
  void match(int iters){
    for(size_t i=0;i<nd.size();i++)if(tgt[i])nd[i]=dist((int)(i%a.w),(int)(i/a.w),nx[i],ny[i],1e20f);
    for(int it=0;it<iters;it++){ int s=(it&1)?-1:1;
      for(int yy=0;yy<a.h;yy++)for(int xx=0;xx<a.w;xx++){
        int x=s>0?xx:a.w-1-xx,y=s>0?yy:a.h-1-yy; size_t i=(size_t)y*a.w+x; if(!tgt[i])continue;
        int px=x-s,py=y-s;
        if(px>=0&&px<a.w&&tgt[i-s])tryIt(x,y,nx[i-s]+s,ny[i-s]);
        if(py>=0&&py<a.h&&tgt[i-s*a.w])tryIt(x,y,nx[i-s*a.w],ny[i-s*a.w]+s);
        for(int r=max(a.w,a.h);r>=1;r/=2)
          tryIt(x,y,rng.in(max(R,nx[i]-r),min(a.w-1-R,nx[i]+r)),rng.in(max(R,ny[i]-r),min(a.h-1-R,ny[i]+r)));
      } } }
  // Mỗi pixel trong lỗ = trung bình có trọng số của các patch phủ lên nó.
  void vote(bool sharp){
    vector<float> out=a.p;
    for(int y=0;y<a.h;y++)for(int x=0;x<a.w;x++){size_t i=(size_t)y*a.w+x;if(!a.m[i])continue;
      float c[3]={0,0,0},W=0;
      if(sharp){const float*q=a.at(nx[i],ny[i]);for(int k=0;k<3;k++)c[k]=q[k];W=1;}
      else { float mn=1e30f;
        for(int j=-R;j<=R;j++)for(int k=-R;k<=R;k++){int X=x+k,Y=y+j;if(X<0||Y<0||X>=a.w||Y>=a.h)continue;mn=min(mn,nd[(size_t)Y*a.w+X]);}
        float sg=mn*1.5f+20.f;
        for(int j=-R;j<=R;j++)for(int k=-R;k<=R;k++){int X=x+k,Y=y+j;if(X<0||Y<0||X>=a.w||Y>=a.h)continue;
          size_t t=(size_t)Y*a.w+X; float w=std::exp(-(nd[t]-mn)/sg)*std::exp(-(j*j+k*k)/6.f);
          const float*q=a.at(nx[t]-k,ny[t]-j);for(int e=0;e<3;e++)c[e]+=w*q[e];W+=w;} }
      for(int k=0;k<3;k++)out[i*3+k]=c[k]/W; }
    a.p.swap(out); }
};

bool solve(Img &full){
  vector<Img> pyr; pyr.push_back(full);
  while(min(pyr.back().w,pyr.back().h)>40){Img n=shrink(pyr.back(),(pyr.back().w+1)/2,(pyr.back().h+1)/2);pyr.push_back(n);}
  Rng rng; Level *prev=nullptr;
  for(int l=(int)pyr.size()-1;l>=0;l--){
    Level *L=new Level(pyr[l],rng);
    if(L->srcList.size()<30){ delete L; if(l==0){delete prev;return false;} continue; } // mức này quá thô
    L->seed(prev);
    if(prev)L->vote(false); else onion(pyr[l]);
    int em=l==0?3:(l==1?5:10);
    for(int e=0;e<em;e++){L->match(l==0?3:4);L->vote(false);}
    delete prev; prev=L;
  }
  delete prev; full.p=pyr[0].p; return true; }
} // namespace

static int region(uint8_t *px,int w,int h,int st,const vector<uint8_t>&M,int bx0,int by0,int bx1,int by1){
  int bw=bx1-bx0+1,bh=by1-by0+1,pad=max(max(bw,bh),32);
  int x0=max(0,bx0-pad),y0=max(0,by0-pad),x1=min(w-1,bx1+pad),y1=min(h-1,by1+pad);
  int W=x1-x0+1,H=y1-y0+1; if(W<16||H<16)return 0;
  // Thu nhỏ thẳng từ ảnh gốc, không tạo bản sao float cỡ lớn (ảnh 48MP dễ làm app hết RAM).
  float sc=min(1.f,(float)MAX_SIDE/max(W,H));
  Img s(sc<1?max(16,(int)(W*sc)):W,sc<1?max(16,(int)(H*sc)):H);
  for(int y=0;y<s.h;y++)for(int x=0;x<s.w;x++){
    int i0=(int)((int64_t)x*W/s.w),i1=max(i0+1,(int)((int64_t)(x+1)*W/s.w));
    int j0=(int)((int64_t)y*H/s.h),j1=max(j0+1,(int)((int64_t)(y+1)*H/s.h));
    float t[3]={0,0,0};int n=0;bool hole=false;
    for(int j=j0;j<j1;j++)for(int i=i0;i<i1;i++){
      if(M[(size_t)(j+y0)*w+i+x0]){hole=true;continue;}
      const uint8_t*q=px+(size_t)(j+y0)*st+(size_t)(i+x0)*4;for(int k=0;k<3;k++)t[k]+=q[k];n++;}
    float*o=s.at(x,y);for(int k=0;k<3;k++)o[k]=n?t[k]/n:0; s.m[(size_t)y*s.w+x]=hole; }
  if(!solve(s))return 0;
  // Làm mềm mép vài pixel để không lộ đường viền.
  int f=max(1,(int)std::lround(1.5f/sc));
  int ax=max(0,bx0-x0-f),ay=max(0,by0-y0-f),A=min(W-1,bx1-x0+f)-ax+1,B=min(H-1,by1-y0+f)-ay+1;
  auto on=[&](int x,int y){return M[(size_t)(y+ay+y0)*w+x+ax+x0]?1.f:0.f;};
  vector<float> al((size_t)A*B),tmp((size_t)A*B);
  for(int y=0;y<B;y++){float r=0;for(int x=-f;x<A;x++){if(x+f<A)r+=on(x+f,y);if(x-f-1>=0)r-=on(x-f-1,y);if(x>=0)tmp[(size_t)y*A+x]=r/(2*f+1);}}
  for(int x=0;x<A;x++){float r=0;for(int y=-f;y<B;y++){if(y+f<B)r+=tmp[(size_t)(y+f)*A+x];if(y-f-1>=0)r-=tmp[(size_t)(y-f-1)*A+x];if(y>=0)al[(size_t)y*A+x]=r/(2*f+1);}}
  for(int yy=0;yy<B;yy++)for(int xx=0;xx<A;xx++){float a=on(xx,yy)>0?1.f:al[(size_t)yy*A+xx];if(a<=0.001f)continue;
    int x=xx+ax,y=yy+ay;
    float u=(x+.5f)*s.w/W-.5f,v=(y+.5f)*s.h/H-.5f;u=min(max(u,0.f),s.w-1.f);v=min(max(v,0.f),s.h-1.f);
    int X=(int)u,Y=(int)v,X2=min(X+1,s.w-1),Y2=min(Y+1,s.h-1);float fx=u-X,fy=v-Y;
    uint8_t*q=px+(size_t)(y+y0)*st+(size_t)(x+x0)*4;
    for(int k=0;k<3;k++){float t=(s.at(X,Y)[k]*(1-fx)+s.at(X2,Y)[k]*fx)*(1-fy)+(s.at(X,Y2)[k]*(1-fx)+s.at(X2,Y2)[k]*fx)*fy;
      q[k]=(uint8_t)min(255.f,max(0.f,q[k]*(1-a)+t*a+.5f));} }
  return 1; }

extern "C" int HTPNInpaint(uint8_t *px,int w,int h,int st,const uint8_t *mask){
  if(!px||!mask||w<16||h<16)return 0;
  size_t N=(size_t)w*h; vector<uint8_t> M(mask,mask+N),seen(N,0); vector<int> q; int done=0,fail=0;
  struct B{int a,b,c,d;}; vector<B> bs;
  for(size_t i=0;i<N;i++){ if(!M[i]||seen[i])continue;
    q.clear();q.push_back((int)i);seen[i]=1;B b={w,h,0,0};
    while(!q.empty()){int t=q.back();q.pop_back();int x=t%w,y=t/w;
      b.a=min(b.a,x);b.b=min(b.b,y);b.c=max(b.c,x);b.d=max(b.d,y);
      const int dx[]={1,-1,0,0},dy[]={0,0,1,-1};
      for(int k=0;k<4;k++){int X=x+dx[k],Y=y+dy[k];if(X<0||Y<0||X>=w||Y>=h)continue;size_t n=(size_t)Y*w+X;
        if(M[n]&&!seen[n]){seen[n]=1;q.push_back((int)n);}}}
    bs.push_back(b); }
  // Mọi vùng tô đều bị loại khỏi nguồn lấy mẫu, nên vật thể này không bị chép sang chỗ kia.
  for(auto&b:bs){ if(region(px,w,h,st,M,b.a,b.b,b.c,b.d))done++; else fail++; }
  return done>0&&fail==0; }
