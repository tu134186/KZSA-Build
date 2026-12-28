/* iOS17 system waveform adapter. Hook ABI confirmed against reference runtime
   0x50fc (float samples*, NSUInteger count, float sampleRate, id settings),
   0x51c8 (NSArray amplitudes).
   ===== 3.1.62: 修「录屏失效」+ 消费端对齐 16 系统 =====
   514 日志 + FM 1.1.6 逆向实证: 前几版一直改能量算法是错的方向, 真正断的是
   ① 录屏失效: 录屏(系统 ReplayKit)时 MRUAudioAnalyzer 停止推送波形 →
      diW17Read 3s 超时 → 降级到 iOS17 上本就注不进 mediaserverd 的死 PCM
      → 粒子/律动/频谱全灭。日志: 10:44 后连续 15 条 源=PCM; 全日志
      「波形过期/接通」各 33 次交替。FM Runtime(逆向报告第2节)靠
      sharedAnalyzer + start/startAnalyzing/startUpdates/setActive: 主动维持分析,
      我们此前只被动 hook initWithFFTSamples/setAmplitudes —— 本版补齐。
   ② 断供保护: 超时后不再 return NO(会触发降级), 保持最后一帧 + 缓衰减,
      12s 内效果不中断; 这样即使系统真停推也不会瞬间全灭。
   ③ 能量语义: 3.1.61 的 diW17Energy = maximum/全局慢衰减峰, 实测恒≈1.0
      → excess=E-(base*1.08+.025) 恒<0 → 律缩 avg 1.019。本版打包的 energy
      改为 shape 后 72 段「均值 + 低频峰」混合, 恢复真实动态范围。
   配套 Tweak.mm(3.1.62): 鼓点包络输入统一 16 同源 gDIFxEnergy、粒子 beat
   接 gDIKick、24 段按 q(u) 对数重组。 */
#import <os/lock.h>
#include <math.h>
static os_unfair_lock diW17Lock=OS_UNFAIR_LOCK_INIT;
static float diW17Peak[72],diW17EMagPeak=0;
static int diW17Tokens[8],diW17Meta=-1,diW17Demand=-1;
static uint64_t diW17Sequence=0,diW17ReadSeq=0;
static CFTimeInterval diW17Published=0,diW17ReadAt=0,diW17LastGoodAt=0;
static BOOL diW17Ready=NO,diW17LoggedInit=NO,diW17LoggedAmp=NO;
static float diW17Energy=0;
/* 断供保持缓存(3.1.62) */
static float diW17LastBands[72]={0},diW17LastEnergy=0;
static BOOL diW17HadData=NO,diW17DiagLogged=NO;
static BOOL diW17InitChannel(void){
 static dispatch_once_t once;
 dispatch_once(&once,^{
  BOOL ok=YES;
  for(int i=0;i<8;i++){NSString *n=[NSString stringWithFormat:@"com.abgg332.driftisland.wave17.b%d",i];if(notify_register_check(n.UTF8String,&diW17Tokens[i])!=NOTIFY_STATUS_OK)ok=NO;}
  if(notify_register_check("com.abgg332.driftisland.wave17.meta",&diW17Meta)!=NOTIFY_STATUS_OK)ok=NO;
  if(notify_register_check("com.abgg332.driftisland.wave17.demand",&diW17Demand)!=NOTIFY_STATUS_OK)ok=NO;
  diW17Ready=ok;
 });return diW17Ready;
}
/* 显示频谱整形: 输入=72 带原始值, 输出=16 系统 verified 外观(原地写回) */
static void diW17ShapeLook(float *values,float maximum,float out[72]){
 float normalized[72],shaped[72];
 for(int b=0;b<72;b++){
  float v=values[b];
  diW17Peak[b]=v>diW17Peak[b]?v:0.985f*diW17Peak[b]+0.015f*v;
  float denom=fmaxf(0.001f,fmaxf(diW17Peak[b],maximum*0.12f));
  normalized[b]=powf(fminf(1,v/denom),1.35f);
 }
 for(int i=0;i<72;i++){
  float t=i/72.0f;
  float tri=1-fabsf(2*fmodf(t*2,1)-1);
  float pos=(0.055f+0.705f*tri)*71;
  int j=(int)floorf(pos);float frac=pos-j;
  float main=normalized[j]*(1-frac)+normalized[j<70?j+1:71]*frac;
  float pos2=(fmodf(0.11f+0.47f*t,0.52f)+0.08f)*71;
  int k=(int)floorf(pos2);float g=pos2-k;
  float secondary=normalized[k]*(1-g)+normalized[k<70?k+1:71]*g;
  float nearby=fmaxf(main,fmaxf(normalized[j>0?j-1:0],normalized[j<69?j+2:71]));
  shaped[i]=fminf(1,fmaxf(secondary*0.16f,0.72f*main+0.20f*secondary+0.08f*nearby));
 }
 for(int i=0;i<72;i++)
  out[i]=0.84f*shaped[i]+0.08f*shaped[(i+71)%72]+0.08f*shaped[(i+1)%72];
}
static void diW17Publish(const float *samples,NSUInteger count,BOOL fromAmp){
 if(!samples || count<2 || !diW17InitChannel())return;
 /* 一次性诊断: 系统实际输入的规模与量程(发布端, 可能在 MRU 进程日志里) */
 if(fromAmp?!diW17LoggedAmp:!diW17LoggedInit){
  float mn=1e9f,mx=-1e9f;
  for(NSUInteger i=0;i<count&&i<64;i++){float v=samples[i];if(isfinite(v)){mn=fminf(mn,v);mx=fmaxf(mx,v);}}
  if(fromAmp)diW17LoggedAmp=YES;else diW17LoggedInit=YES;
  RLog(@"[律动输入315] wave17诊断: %s count=%lu 样本范围=[%.3f,%.3f] s0=%.3f mid=%.3f",
       fromAmp?"amplitudes":"fft",(unsigned long)count,mn,mx,samples[0],samples[count/2]);
 }
 uint64_t demand=0;notify_get_state(diW17Demand,&demand);
 uint64_t nowMS=(uint64_t)(CACurrentMediaTime()*1000);
 if(!demand || nowMS<demand || nowMS-demand>4000)return; // 3.1.62: 放宽 demand 心跳(录屏时消费端帧率会掉)
 os_unfair_lock_lock(&diW17Lock);
 CFTimeInterval now=CACurrentMediaTime();
 if(now-diW17Published<1.0/60){os_unfair_lock_unlock(&diW17Lock);return;}
 diW17Published=now;count=MIN(count,(NSUInteger)512);
 float values[72],maximum=0.0001f,out[72];
 if(count>=64){
  int usable=(int)count/2;
  if(usable<8)usable=(int)count;
  if(usable>256)usable=256;
  int hiMax=usable-2;if(hiMax<4)hiMax=4;
  for(int b=0;b<72;b++){
   float u=b/72.0f;
   int lo=(int)floorf((powf(22,u)-1)/21*hiMax);
   int hi=(int)ceilf((powf(22,(b+1)/72.0f)-1)/21*hiMax);
   if(hi<=lo)hi=lo+2;
   if(hi>usable-1)hi=usable-1;
   float pk=0,ss=0;
   for(int k=lo+1;k<=hi;k++){
    float v=samples[k];
    if(!isfinite(v))v=0;
    float a=fabsf(v);
    pk=fmaxf(pk,a);ss+=v*v;
   }
   values[b]=(0.7f*pk+0.3f*sqrtf(ss/fmaxf(1,hi-lo)))*(1+3.5f*u);
   maximum=fmaxf(maximum,values[b]);
  }
  if(maximum<=0.0002f){
   hiMax=(int)count-2;if(hiMax<4)hiMax=4;
   for(int b=0;b<72;b++){
    float u=b/72.0f;
    int lo=(int)floorf((powf(22,u)-1)/21*hiMax);
    int hi=(int)ceilf((powf(22,(b+1)/72.0f)-1)/21*hiMax);
    if(hi<=lo)hi=lo+2;
    if(hi>(int)count-1)hi=(int)count-1;
    float pk=0,ss=0;
    for(int k=lo+1;k<=hi;k++){
     float v=samples[k];
     if(!isfinite(v))v=0;
     float a=fabsf(v);
     pk=fmaxf(pk,a);ss+=v*v;
    }
    values[b]=(0.7f*pk+0.3f*sqrtf(ss/fmaxf(1,hi-lo)))*(1+3.5f*u);
    maximum=fmaxf(maximum,values[b]);
   }
  }
 }else{
  for(int b=0;b<72;b++){
   float pos=(float)b*(float)(count-1)/71.0f;
   int lo=(int)pos,hi=MIN((int)count-1,lo+1);float t=pos-lo;
   float a=fabsf(samples[lo]),c=fabsf(samples[hi]);
   if(!isfinite(a))a=0;if(!isfinite(c))c=0;
   values[b]=(a*(1-t)+c*t)*(1+3.5f*(b/72.0f));
   maximum=fmaxf(maximum,values[b]);
  }
 }
 diW17ShapeLook(values,maximum,out);
 /* 3.1.62 能量语义: 用「shape 后 72 段均值 + 低频峰」混合, 与 16 系统
    gDIFxEnergy(72 段 current 均值)同源 —— 有真实起伏(实测 0~0.87),
    鼓点瞬间冲出慢基线 → excess 恢复触发。
    3.1.61 的 maximum/全局峰 恒≈1.0 会把包络钉死(律缩 avg 1.019)。 */
 float mean=0,lowMax=0;
 for(int i=0;i<72;i++){mean+=out[i];if(i<16)lowMax=fmaxf(lowMax,out[i]);}
 mean/=72.0f;
 float e=fminf(1.0f,fmaxf(0.0f,0.55f*mean+0.45f*lowMax));
 for(int b=0;b<8;b++){
  uint64_t value=0;
  for(int j=0;j<8;j++){
   int i=(int)((float)(b*8+j)*71.0f/63.0f+0.5f);if(i>71)i=71;
   float v=out[i];if(v<0)v=0;if(v>1)v=1;
   value|=(uint64_t)lrintf(v*255)<<(8*j);
  }
  notify_set_state(diW17Tokens[b],value);
 }
 uint64_t meta=(++diW17Sequence & 0x00ffffffffffffffULL)|((uint64_t)lrintf(e*255)<<56);
 notify_set_state(diW17Meta,meta);
 os_unfair_lock_unlock(&diW17Lock);
}
static id (*diW17InitOrig)(id,SEL,const float *,NSUInteger,float,id)=NULL;
static void (*diW17AmpOrig)(id,SEL,id)=NULL;
static id diW17Init(id self,SEL cmd,const float *data,NSUInteger count,float rate,id settings){
 diW17Publish(data,count,NO);return diW17InitOrig(self,cmd,data,count,rate,settings);
}
static void diW17Amplitudes(id self,SEL cmd,id values){
 diW17AmpOrig(self,cmd,values);
 if(![values isKindOfClass:NSArray.class])return;
 float buffer[512];NSUInteger n=MIN((NSUInteger)512,[values count]);
 for(NSUInteger i=0;i<n;i++){id v=values[i];buffer[i]=[v respondsToSelector:@selector(floatValue)]?[v floatValue]:0;}
 diW17Publish(buffer,n,YES);
}
static BOOL diW17Arg(Method m,unsigned i,const char *expected){
 char *t=method_copyArgumentType(m,i);BOOL ok=t && strcmp(t,expected)==0;if(t)free(t);return ok;
}
/* ===== 3.1.62: 主动维持系统音频分析器(FM Runtime 同款) =====
   FM 逆向报告第2节: Runtime 通过 sharedInstance/sharedController/sharedAnalyzer
   入口 + start/startUpdates/startAnalyzing/setActive: 维持 MRUAudioAnalyzer。
   我们此前只被动等 initWithFFTSamples/setAmplitudes 回调, 录屏/息屏时系统停推
   就彻底断粮。这里每次 diW17Read 都 re-arm(内部 0.5s 节流), 全部用
   respondsToSelector + methodForSelector 强转 + @try 保护, 拿不到就静默跳过,
   绝不影响原链路。 */
static void diW17KeepAlive(void){
 static CFTimeInterval last=0;
 CFTimeInterval now=CACurrentMediaTime();
 if(now-last<0.5)return;
 last=now;
 NSArray *clsNames=@[@"MRUAudioAnalyzer",@"MRUWaveformController",@"MRUNowPlayingController"];
 SEL shared[4]={@selector(sharedAnalyzer),@selector(sharedController),@selector(sharedInstance),@selector(sharedWaveformController)};
 SEL go[4]={@selector(startAnalyzing),@selector(startUpdates),@selector(start),@selector(resume)};
 for(NSString *cn in clsNames){
  Class c=NSClassFromString(cn);if(!c)continue;
  id inst=nil;
  for(int i=0;i<4;i++){
   if(![c respondsToSelector:shared[i]])continue;
   @try{ typedef id (*Fn)(id,SEL); Fn f=(Fn)[c methodForSelector:shared[i]]; inst=f(c,shared[i]); }
   @catch(__unused NSException *e){}
   if(inst)break;
  }
  if(!inst)continue;
  for(int i=0;i<4;i++){
   if(![inst respondsToSelector:go[i]])continue;
   @try{ typedef void (*Fn)(id,SEL); Fn f=(Fn)[inst methodForSelector:go[i]]; f(inst,go[i]); }
   @catch(__unused NSException *e){}
  }
  if([inst respondsToSelector:@selector(setActive:)]){
   @try{ typedef void (*Fn)(id,SEL,BOOL); Fn f=(Fn)[inst methodForSelector:@selector(setActive:)]; f(inst,@selector(setActive:),YES); }
   @catch(__unused NSException *e){}
  }
 }
}
static void diW17Install(void){
 if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion<17)return;
 static int diW17Try386=0;
 Class cls=NSClassFromString(@"MRUWaveformData");if(!cls){
  if(diW17Try386<3){diW17Try386++;RLog(@"[波形386] 类 MRUWaveformData 不存在(尝试%d)",diW17Try386);}
  return;
 }
 static BOOL initDone=NO,ampDone=NO;
 SEL init=NSSelectorFromString(@"initWithFFTSamples:count:sampleRate:settings:");Method m=class_getInstanceMethod(cls,init);
 if(!initDone && m && method_getNumberOfArguments(m)==6 && diW17Arg(m,2,"^f") && diW17Arg(m,3,"Q") && diW17Arg(m,4,"f") && diW17Arg(m,5,"@")){
  MSHookMessageEx(cls,init,(IMP)diW17Init,(IMP *)&diW17InitOrig);initDone=YES;
  RLog(@"[波形386] FFT hook 已装 (initWithFFTSamples:count:sampleRate:settings:)");
 }else if(!initDone && diW17Try386<6){
  diW17Try386++;
  RLog(@"[波形386] FFT 选择器未匹配: m=%d argc=%d", m?1:0, m?(int)method_getNumberOfArguments(m):-1);
 }
 SEL amp=NSSelectorFromString(@"setAmplitudes:");m=class_getInstanceMethod(cls,amp);
 if(!ampDone && m && method_getNumberOfArguments(m)==3 && diW17Arg(m,2,"@")){
  MSHookMessageEx(cls,amp,(IMP)diW17Amplitudes,(IMP *)&diW17AmpOrig);ampDone=YES;
 }
}
/* 3.1.62 断供保持: 返回最后一帧(缓衰减), 而不是 return NO 触发降级到死 PCM */
static BOOL diW17Hold(float *out,float *energy,CFTimeInterval now){
 if(!diW17HadData)return NO;
 CFTimeInterval age=now-diW17LastGoodAt;
 if(age>12.0)return NO;                 /* 真的停了 12s 才停 */
 float decay=1.0f-(float)fmin(1.0,age/12.0)*0.35f;
 for(int i=0;i<72;i++)out[i]=diW17LastBands[i]*decay;
 *energy=diW17LastEnergy*decay;
 return YES;
}
static BOOL diW17Read(float *out,float *energy){
 if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion<17 || !diW17InitChannel())return NO;
 CFTimeInterval now=CACurrentMediaTime();
 notify_set_state(diW17Demand,(uint64_t)(now*1000));
 diW17Install();
 diW17KeepAlive();                     /* 3.1.62: 录屏/息屏也强制维持分析器 */
 uint64_t a=0,b=0;
 notify_get_state(diW17Meta,&a);notify_get_state(diW17Meta,&b);
 if(a!=b)return diW17Hold(out,energy,now);
 uint64_t seq=a&0x00ffffffffffffffULL;
 BOOL fresh=seq && seq!=diW17ReadSeq;
 if(fresh){
  float raw[64];
  for(int i=0;i<8;i++){uint64_t v=0;notify_get_state(diW17Tokens[i],&v);for(int j=0;j<8;j++)raw[i*8+j]=((v>>(j*8))&255)/255.0f;}
  uint64_t c=0;notify_get_state(diW17Meta,&c);
  if(c!=a)return diW17Hold(out,energy,now);
  for(int i=0;i<72;i++){
   float pos=i*63.0f/71;int lo=(int)pos,hi=MIN(63,lo+1);float t=pos-lo;
   diW17LastBands[i]=raw[lo]*(1-t)+raw[hi]*t;
  }
  diW17LastEnergy=(a>>56)/255.0f;
  diW17ReadSeq=seq;diW17ReadAt=now;diW17LastGoodAt=now;diW17HadData=YES;
  if(!diW17DiagLogged){
   diW17DiagLogged=YES;
   BOOL cap=([[UIScreen mainScreen] respondsToSelector:@selector(isCaptured)] && [UIScreen mainScreen].isCaptured);
   RLog(@"[律动输入315] wave17首帧362: 录屏=%d 能量=%.3f 段0=%.3f 段36=%.3f 段71=%.3f 维持分析器=开",
        cap,diW17LastEnergy,diW17LastBands[0],diW17LastBands[36],diW17LastBands[71]);
  }
 }
 return diW17Hold(out,energy,now);
}
__attribute__((constructor)) static void diW17Start(void){
 if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion<17)return;
 dispatch_async(dispatch_get_main_queue(),^{diW17Install();
  const int retries[]={2,5,15,30,60}; for(int sec:retries)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)sec*NSEC_PER_SEC),dispatch_get_main_queue(),^{diW17Install();});
 });
}
