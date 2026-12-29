#version 300 es
precision highp float;
// Shows a room that was painted in advance, one picture per eye, and adds everything that moves: fire, rain, clouds, sea, lightning.
in vec2 vP; out vec4 o;
uniform mat3 uRot; uniform vec3 uEye; uniform vec4 uView; uniform int uRoom; uniform float uTime,uDim,uDay,uFade; uniform sampler2D uPano,uMap; uniform vec4 uBolt; // uBolt: flash, direction, shape, bolt itself
float h1(float n){return fract(sin(n*127.1)*43758.5453);}
float h2(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+vec2(1,1)),f.x),f.y);}
float fbm(vec2 p,int n){float s=0.,a=.5;for(int i=0;i<n;i++){s+=a*vn(p);p=mat2(1.6,1.2,-1.2,1.6)*p+3.1;a*=.5;}return s;}
vec2 at(vec3 d){return vec2(atan(d.x,-d.z)/6.2831853+.5,.5-asin(clamp(d.y,-1.,1.))/3.14159265);}

// ---- the open void: nothing but a soft pool of light under you, thin mist and drifting specks
vec3 nothing(vec3 e,vec3 d){
  vec3 dark=vec3(.0045,.005,.0075),c=dark+vec3(.010,.012,.020)*exp(-abs(d.y)*7.);
  if(d.y<0.){vec2 p=(e+d*(1.35+e.y)/max(-d.y,1e-3)).xz;float r=length(p-vec2(0,-.6));c+=vec3(.045,.050,.070)*exp(-r*r*.16)+vec3(.012,.014,.022)*exp(-r*.35);float w=sin(r*5.-uTime*.55)*.5+.5;c*=1.+.10*w*exp(-r*.35);c+=vec3(.010,.012,.018)*fbm(p*.45+vec2(uTime*.03,0),3)*exp(-r*.22);}
  vec3 s=vec3(0);for(int i=0;i<3;i++){float k=float(i),n=14.+k*9.;vec2 g=vec2(atan(d.x,-d.z)*n/1.5708,d.y*n*.6+uTime*(.05+.03*k)),q=floor(g);q.x=mod(q.x+n*8.,n*4.);float h=h2(q+k*31.);vec2 f=fract(g)-.5-(vec2(h2(q+5.),h2(q+9.))-.5)*.7;s+=smoothstep(.07,.0,length(f))*step(.86,h)*(.35+.65*sin(uTime*(.4+h)+h*40.))*vec3(.6,.7,1.)*(.10-.02*k);}
  c+=max(s,0.)*(1.-abs(d.y)*.7);
  vec3 lite=mix(vec3(.80,.82,.86),vec3(.93,.94,.96),smoothstep(-.6,.5,d.y));if(d.y<0.){vec2 p=(e+d*(1.35+e.y)/max(-d.y,1e-3)).xz;lite+=.07*exp(-dot(p,p)*.12);}
  return mix(pow(c*(.35+uDim*.6),vec3(.58)),lite,uDay);}

// ---- the storm: rolling clouds lit from inside, a dark sea, lightning
float near(float a,float b){float x=abs(a-b);return min(x,6.2831853-x);}
vec3 clouds(vec3 d,float yaw){
  float up=max(d.y,.0);vec2 p=d.xz/(up+.16)*.85;float t=uTime*.018;vec2 w=vec2(fbm(p*.9+t,3),fbm(p*.9-t+7.,3));float a=fbm(p*.75+w*1.5+vec2(t*2.,0),5),b=fbm(p*1.9-w+vec2(-t*3.,t),3);
  float thick=smoothstep(.25,.78,a*.75+b*.25);vec3 c=mix(vec3(.105,.125,.165),vec3(.016,.020,.030),thick);c+=vec3(.05,.06,.08)*pow(max(0.,b-.45),2.)*6.;
  c*=.45+.75*smoothstep(.0,.45,up);c=mix(vec3(.050,.062,.082),c,smoothstep(.0,.16,up));
  float k=exp(-near(yaw,uBolt.y)*1.9)*exp(-abs(up-.32)*2.2),inside=1.15-thick*.85;c*=.55;c+=vec3(.55,.66,1.)*uBolt.x*(k*.42+.030)*inside;return c;}
float bolt(float yaw,float y){
  if(uBolt.w<=0.||y<-.01||y>.62)return 0.;float a=yaw-uBolt.y;a-=6.2831853*floor(a/6.2831853+.5);if(abs(a)>.7)return 0.;float s=uBolt.z*97.;
  float x=(vn(vec2(y*7.,s))-.5)*.30+(vn(vec2(y*23.,s+3.))-.5)*.085+(vn(vec2(y*70.,s+5.))-.5)*.026,l=abs(a-x),g=.0011/(l+.0006)+.010/(l+.03)*.35;
  for(int i=0;i<3;i++){float q=.16+.13*float(i)+.05*h1(s+float(i)),dir=h1(s+float(i)*3.)>.5?1.:-1.;if(y<q){float u=q-y,bx=(vn(vec2(q*7.,s))-.5)*.30+dir*u*(.5+.5*h1(s+float(i)))+(vn(vec2(y*31.,s+9.+float(i)))-.5)*.07;g+=.0006/(abs(a-bx)+.0007)*smoothstep(.20,.0,u);}}
  return min(g,2.2)*uBolt.w*smoothstep(.62,.40,y);}
vec3 storm(vec3 e,vec3 d){
  float yaw=atan(d.x,-d.z);vec3 c;
  if(d.y>0.){c=clouds(d,yaw);c+=vec3(.70,.78,1.)*bolt(yaw,d.y)*.75;}
  else{float h=2.5+e.y,t=h/max(-d.y,2e-3);vec2 p=(e+d*t).xz;float far=exp(-t*.010);vec2 q=p*.55+vec2(uTime*.35,uTime*.22);float a=fbm(q,4),b=fbm(q+vec2(.35,0),4),c2=fbm(q+vec2(0,.35),4);vec3 n=normalize(vec3((a-b)*2.2*far,1.,(a-c2)*2.2*far));
    vec3 r=reflect(d,n);r.y=abs(r.y);float f=.03+.97*pow(1.-max(dot(-d,n),0.),5.);vec3 s=mix(vec3(.050,.062,.082),vec3(.07,.085,.115),smoothstep(0.,.5,r.y));float ry=atan(r.x,-r.z);s*=.6;s+=vec3(.55,.66,1.)*uBolt.x*(exp(-near(ry,uBolt.y)*3.)*.55+.03);c=vec3(.006,.011,.016)+s*f*.9;
    vec2 g=p*2.6,i=floor(g);float k=h2(i),ph=fract(uTime*1.3+k),rr=length(fract(g)-.5-(vec2(h2(i+3.),h2(i+7.))-.5)*.5);c+=vec3(.10,.12,.15)*smoothstep(.05,.0,abs(rr-ph*.35))*(1.-ph)*exp(-t*.16)*(.5+3.*uBolt.x);c=mix(vec3(.028,.034,.045)*(1.+uBolt.x*1.4),c,exp(-t*.013));}
  return c*mix(1.,3.4,uDay);}
float rain(vec3 d,float yaw){                                          // three sheets of slanting rain
  float s=0.,el=d.y/max(length(d.xz),.35);for(int i=0;i<3;i++){float k=float(i),n=(70.+k*75.);vec2 g=vec2((yaw+el*(.10+.03*k))*n/3.14159,el*(2.2+k*1.3)+uTime*(5.2-k*.9));float col=mod(floor(g.x),n*2.),h=h1(col+k*57.);g.y+=h*17.;float y=fract(g.y),r=h2(vec2(col,floor(g.y)));s+=smoothstep(.26,.04,abs(fract(g.x)-.5))*smoothstep(.0,.10,y)*smoothstep(.62,.10,y)*step(.45,r)*(.55-.13*k);}
  return s*smoothstep(1.,.55,abs(d.y));}
// ---- water running down a window: pushes the view aside where a drop sits
vec3 drops(vec2 p){
  vec2 n=vec2(0.);float m=0.;{vec2 g=p*vec2(46.,30.),i=floor(g),f=fract(g)-.5;float h=h2(i);vec2 c=(vec2(h2(i+4.),h2(i+8.))-.5)*.6;float a=fract(h*7.+uTime*(.03+.05*h)),r=.20*h*smoothstep(1.,.6,a);vec2 q=f-c;float k=smoothstep(r,r*.3,length(q));n+=q*k*5.;m+=k;}
  for(int l=0;l<2;l++){float s=l==0?15.:25.;vec2 g=vec2(p.x*s,p.y*s*.32);float col=floor(g.x),h=h1(col+float(l)*13.);g.y+=uTime*(.10+.16*h)+h*9.;float row=floor(g.y),y=fract(g.y);float r=h2(vec2(col,row));if(r<.45)continue;float x=(r-.5)*.5+.10*sin(p.y*s*2.2+r*30.);float slide=.5+.38*sin(uTime*.5*(.5+r)+r*20.);vec2 q=vec2((fract(g.x)-.5-x),(y-slide)*3.1);
    float k=smoothstep(.20,.05,length(q));n+=q*k*4.;m+=k;float trail=smoothstep(.10,.02,abs(q.x))*smoothstep(slide,slide+.05,y)*smoothstep(1.,.55,y);m+=trail*.35;n.x+=q.x*trail*3.;}
  return vec3(n,min(m,1.));}
vec3 flames(vec3 e,vec3 d,float z,vec2 mid,vec2 size){
  float t=(-z-e.z)/d.z;if(d.z>-.05||t<0.)return vec3(0);vec2 p=((e+d*t).xy-mid)/size;if(abs(p.x)>1.3||p.y<-.15||p.y>1.5)return vec3(0);vec3 c=vec3(0);
  for(int i=0;i<3;i++){float k=float(i);vec2 q=p;q.x+=(vn(vec2(p.y*2.2-uTime*(1.5+.3*k),k*7.+uTime*.3))-.5)*.55*max(p.y,0.);float w=(.80-.16*k)*(1.-smoothstep(-.1,1.15-.12*k,q.y))+.02;float n=fbm(vec2(q.x*3.2+k*5.,q.y*1.7-uTime*(1.9+.4*k)),4);float body=smoothstep(.0,.55,w-abs(q.x)*(1.05+.2*k)+(n-.52)*1.15-q.y*.30)*smoothstep(-.12,.06,p.y);c+=mix(vec3(1.,.22,.03),vec3(1.,.66,.22),smoothstep(.25,.9,body*(1.1-q.y*.6)))*body*(.62-.10*k);}
  return c*1.25;}

void main(){
  vec3 l=vec3(vP*uView.zw+uView.xy,-1.),d=normalize(uRot*l)+vec3(1e-7),c;
  if(uRoom==5){c=nothing(uEye,d);}
  else{
    vec2 u=at(d);vec3 m=textureLod(uMap,u,0.).rgb;float yaw=atan(d.x,-d.z);float glass=smoothstep(.45,.95,m.g);
    if(uRoom==8&&glass>.02){vec3 w=drops(vec2(yaw,d.y));vec2 v=u+w.xy*vec2(.010,-.012)*glass;if(textureLod(uMap,v,0.).g>.8)u=v;m.r*=1.;c=pow(textureLod(uPano,u,0.).rgb,vec3(2.2));c*=1.+w.z*.25*glass;float s=0.;for(int i=0;i<2;i++){float k=float(i);vec2 g=vec2((yaw+d.y*.05)*(60.+k*50.),d.y*(5.+k*4.)+uTime*(4.4-k));s+=smoothstep(.42,.1,abs(fract(g.x)-.5))*smoothstep(.0,.06,fract(g.y+h1(floor(g.x))*9.))*smoothstep(.32,.05,fract(g.y+h1(floor(g.x))*9.))*step(.55,h1(floor(g.x)+k*41.));}c+=vec3(.55,.68,.85)*s*(.020+.05*uDay)*glass;}
    else c=pow(textureLod(uPano,u,0.).rgb,vec3(2.2));
    float lamps=uDim/.6;c*=1.-m.r*(1.-lamps)*(1.-uDay*.3);
    if(uRoom==8){float f=.80+.20*vn(vec2(uTime*5.,1.))+.14*(vn(vec2(uTime*13.,4.))-.5);c*=1.+m.b*(f*1.06-1.)*2.;if(d.z<-.05){vec2 q=((uEye+d*((-4.40-uEye.z)/d.z)).xy-vec2(0.,-.75));c*=mix(vec3(1.),vec3(.40,.15,.05),smoothstep(.54,.47,abs(q.x))*smoothstep(.39,.33,abs(q.y)));}c+=flames(uEye,d,4.40,vec2(0.,-1.07),vec2(.66,.80))*1.25;}
    if(uRoom==7){float bed=m.b*2.;c*=mix(1.,2.2,uDay*(1.-m.r));c+=vec3(.55,.68,1.)*bed*uBolt.x*.10*(.4+3.*c/(max(c.r,max(c.g,c.b))+.05)*.33);float open=smoothstep(.30,.80,m.g);if(open>.003){vec3 s=storm(uEye,d);s+=vec3(.55,.65,.80)*rain(d,yaw)*(.040+.05*uDay+.11*uBolt.x);c+=pow(max(s,0.),vec3(1.1))*open*1.25;}}
    c=pow(max(c,0.),vec3(.4545));}
  o=vec4(c*uFade+(h2(gl_FragCoord.xy+fract(uTime)*61.)-.5)/220.,1.);
}
