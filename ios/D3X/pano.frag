#version 300 es
precision highp float;
// Shows a room that was painted in advance, one picture per eye, and adds everything that moves: fire, rain, clouds, sea, lightning.
in vec2 vP; out vec4 o;
uniform mat3 uRot; uniform vec3 uEye; uniform vec4 uView; uniform int uRoom; uniform float uTime,uDim,uDay,uFade; uniform sampler2D uPano,uMap,uNoise; uniform vec4 uBolt; // uBolt: flash, direction, shape, bolt itself
float h1(float n){return fract(sin(n*127.1)*43758.5453);}
float h2(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return textureLod(uNoise,(i+f+.5)/256.,0.).r;}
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
  float up=max(d.y,.0);vec2 p=d.xz/(up+.16)*.85;float t=uTime*.018;vec2 w=vec2(fbm(p*.9+t,2),fbm(p*.9-t+7.,2))*1.15;float a=fbm(p*.75+w*1.5+vec2(t*2.,0),4),b=fbm(p*1.9-w+vec2(-t*3.,t),3);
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
  else{float h=2.5+e.y,t=h/max(-d.y,2e-3);vec2 p=(e+d*t).xz;float far=exp(-t*.010);vec2 q=p*.55+vec2(uTime*.35,uTime*.22);float a=fbm(q,3),b=fbm(q+vec2(.35,0),3),c2=fbm(q+vec2(0,.35),3);vec3 n=normalize(vec3((a-b)*2.2*far,1.,(a-c2)*2.2*far));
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

// ---- beds out in nature. The map says for every spot: how much of its light comes from lamps, how far away it is (0 near, 1 beyond 9 metres), and where sky, water (1) or open ground (.55) is
float falling(vec3 d,float yaw,float slant,float fast,float fine){           // softer rain than in the storm
  float s=0.,el=d.y/max(length(d.xz),.35);for(int i=0;i<3;i++){float k=float(i),n=floor((60.+k*70.)*fine);vec2 g=vec2((yaw+el*slant*(1.+.3*k))*n/3.14159,el*(2.0+k*1.2)+uTime*(4.4-k*.8)*fast);float col=mod(floor(g.x),n*2.),h=h1(col+k*57.);g.y+=h*17.;float y=fract(g.y),q=h2(vec2(col,floor(g.y)));s+=smoothstep(.22,.03,abs(fract(g.x)-.5))*smoothstep(.0,.08,y)*smoothstep(.50,.08,y)*step(.52,q)*(.55-.13*k);}
  return s*smoothstep(1.,.55,abs(d.y));}
float rings(vec2 p){float s=0.;for(int i=0;i<2;i++){vec2 g=p*(1.9+1.5*float(i))+float(i)*7.3,c=floor(g);float k=h2(c+float(i)*31.),ph=fract(uTime*.95+k),rr=length(fract(g)-.5-(vec2(h2(c+3.),h2(c+7.))-.5)*.4);s+=smoothstep(.05,.0,abs(rr-ph*.42))*(1.-ph)*(1.-ph);}return s;}
vec3 mirror(vec3 q,vec3 plain){vec2 u=at(q);float k=smoothstep(.55,.95,textureLod(uMap,u,0.).g);return mix(plain,pow(textureLod(uPano,u,0.).rgb,vec3(2.2)),k);}
vec3 ripple(vec2 q,float far,float a){float x=vn(q)+.5*vn(q*2.3+4.),y=vn(q+vec2(.35,0.))+.5*vn((q+vec2(.35,0.))*2.3+4.),z=vn(q+vec2(0.,.35))+.5*vn((q+vec2(0.,.35))*2.3+4.);return normalize(vec3((x-y)*a*far,1.,(x-z)*a*far));}
float drip(float along,float h,float top,float dense){                      // drops running off the edge of a roof
  float g=along*dense,i=floor(g),k=h1(i+3.),ph=fract(uTime*(.95+.35*k)+k*7.),y=top-2.9*ph*ph,l=.03+.26*ph;return step(.30,h1(i*1.7+floor(uTime*(.95+.35*k)+k*7.)))*smoothstep(.10,.02,abs(fract(g)-.5-(k-.5)*.5))*smoothstep(y-.01,y+.01,h)*smoothstep(y+l,y+l*.3,h);}
vec3 wood(vec3 c,vec3 m,vec3 e,vec3 d,float yaw){
  float open=smoothstep(.12,.75,m.g),deep=2.6+6.4*m.g+step(.97,m.g)*20.;vec3 mist=mix(vec3(.010,.016,.026),vec3(.42,.50,.45),uDay);
  float f=fbm(vec2(yaw*2.6+uTime*.020,d.y*3.4-uTime*.012),3);c=mix(c,mist,open*open*(.10+.34*smoothstep(.35,.75,f))*exp(-abs(d.y+.02)*2.2));
  c+=c*uBolt.x*1.6*open*(1.-uDay);c+=mix(vec3(.16,.21,.28),vec3(.85,.95,.92),uDay)*falling(d,yaw,.04,1.,1.)*open*(.16+.22*uBolt.x*(1.-uDay));
  float w=0.;for(int i=0;i<2;i++){float s=i==0?1.:-1.,t=(s*2.95-e.x)/d.x;if(t>0.&&t<deep){vec3 q=e+d*t;if(-q.z>-2.&&-q.z<3.65)w+=drip(-q.z,q.y,.81,7.)/(1.+t*.12);}}
  float t=(-3.68-e.z)/d.z;if(d.z<0.&&t<deep){vec3 q=e+d*t;if(abs(q.x)<2.95)w+=drip(q.x+40.,q.y,2.37-.5136*abs(q.x),5.)*.8;}
  return c+mix(vec3(.30,.34,.40),vec3(.75,.82,.80),uDay)*w*.38;}
vec3 shore(vec3 c,vec3 m,vec3 e,vec3 d,float yaw){
  float sky=step(.8,m.b)*step(0.,d.y),open=smoothstep(.12,.75,m.g);vec3 deepc=mix(vec3(.0035,.010,.018),vec3(.008,.115,.175),uDay),pale=mix(vec3(.012,.034,.046),vec3(.13,.50,.47),uDay),air=mix(vec3(.020,.034,.062),vec3(.50,.62,.72),uDay);
  if(d.y<-.0005&&m.b>.10){vec3 c0=c;
    float ts=(-.917+.115*e.z-e.y)/min(d.y-.115*d.z,-1e-4);vec3 ps=e+d*ts;float Y=-ps.z,X=ps.x;
    if(d.z>0.||d.y-.115*d.z>-1e-4||Y>9.){float tw=(1.90+e.y)/-d.y;ps=e+d*tw;Y=max(-ps.z,9.);X=ps.x;if(d.z>0.)Y=0.;}
    float way=vn(vec2(X*.16,1.))*2.4+vn(vec2(X*.5,7.))*.8,cy=fract((uTime*.80+way)/6.2832),up=cy<.34?smoothstep(0.,.34,cy):1.-smoothstep(.34,1.,cy),edge=8.75-1.55*up*(.75+.5*vn(vec2(X*.27,3.)))+(fbm(vec2(X*1.4,uTime*.05),2)-.35)*.45,q=Y-edge;
    float wet=smoothstep(7.0,7.9,Y+.4*vn(vec2(X*.8,2.)));if(d.z<0.)c*=1.-.34*wet*step(Y,9.2);
    if(q>0.&&d.z<0.){
      float t=length(ps-e),far=exp(-t*.012),depth=max(0.,(Y-8.55)*.115)+.02*min(q,1.);vec2 z=ps.xz;float ph=Y*.62+uTime*.80+way,cr=pow(.5+.5*sin(ph),7.),near1=smoothstep(26.,10.5,Y)*smoothstep(8.6,9.8,Y);
      vec3 n=ripple(z*.85+vec2(uTime*.22,uTime*.34),far,.95);n=normalize(n+vec3(0.,0.,cos(ph)*.16*near1));vec3 f=reflect(d,n);f.y=clamp(abs(f.y),.004,.26);float fr=.03+.97*pow(1.-max(dot(-d,n),0.),5.);
      vec3 body=mix(pale,deepc,1.-exp(-max(depth-.05,0.)*1.15));body=mix(c*mix(vec3(1.),vec3(.62,.95,.95),smoothstep(0.,.35,depth)),body,1.-exp(-depth*5.5));vec3 w=mix(body,mirror(normalize(f),air),min(fr,.75));
      float lace=smoothstep(.50,.72,fbm(z*vec2(1.7,2.2)+vec2(0.,uTime*.16),3)+.16*cr*near1),foam=smoothstep(.20,.02,q)*(.55+.45*vn(z*7.))+lace*smoothstep(1.7,.1,q)*.75+near1*smoothstep(.35,.95,cr+(vn(z*vec2(1.1,3.))-.5)*.5)*(.55+.45*vn(z*4.5))+lace*near1*.22;
      w+=mix(vec3(.05,.07,.09),vec3(.32),uDay)*rings(z)*exp(-t*.13)*.8;c=mix(w,mix(vec3(.085,.105,.14),vec3(.86,.90,.90),uDay),clamp(foam,0.,.92));c=mix(air*mix(.8,1.,uDay),c,exp(-t*.0045));
    }c=mix(c0,c,smoothstep(.10,.50,m.b));}
  c+=vec3(.36,.43,.66)*uBolt.x*(1.-uDay)*exp(-near(yaw,uBolt.y)*1.4)*exp(-abs(d.y-.10)*5.)*step(.8,m.b)*step(-.02,d.y)*.55;
  return c+mix(vec3(.20,.26,.36),vec3(1.),uDay)*falling(d,yaw,.10,1.05,1.)*open*mix(.13,.085,uDay)*(1.-.5*step(d.y,0.)*uDay);}
vec3 aurora(vec3 d,float yaw){
  vec3 s=vec3(0.);for(int i=0;i<7;i++){float k=float(i)/7.;vec2 q=d.xz/(d.y+.20)*(1.+.16*k);float w=vn(q*.5+vec2(uTime*.012,3.)),b=1.-abs(vn(q*.62+w*1.7+vec2(uTime*.018,-uTime*.010))*2.-1.);b=pow(b,9.)*(.55+.45*vn(vec2(yaw*30.+w*9.,uTime*.22+k)));s+=b*(1.-k)*mix(vec3(.05,.95,.42),vec3(.42,.16,.85),smoothstep(.1,.95,k+d.y*.35));}
  return s*.30*smoothstep(.03,.20,d.y)*smoothstep(1.02,.70,d.y)*(.55+.45*vn(d.xz*1.3+uTime*.03));}
float flakes(vec3 e,vec3 d,float deep){                                      // real depth: near flakes drift past far ones
  float s=0.;for(int i=0;i<5;i++){float k=float(i),R=1.5+k*k*.75;if(R>deep)break;vec3 p=e+d*(R/max(length(d.xz),.22));float n=floor(16.+k*13.);vec2 g=vec2(atan(p.x,-p.z)*n/3.14159,p.y/R*n*.32+uTime*(.42+.05*k));g.x+=.22*sin(uTime*.55+g.y*1.3+k*2.)+uTime*.06*(mod(k,2.)*2.-1.);vec2 c=floor(g);c.x=mod(c.x+n*4.,n*2.);float h=h2(c+k*17.);vec2 f=fract(g)-.5-(vec2(h2(c+k+3.),h2(c+k+9.))-.5)*.62;float r=(.050+.050*h)*(1.+.35*(4.-k)*.25);s+=smoothstep(r,r*.25,length(f))*step(.34,h)*(i==0?.45:.85);}
  return s*smoothstep(.98,.80,abs(d.y));}
vec3 frost(vec3 c,vec3 m,vec3 e,vec3 d,float yaw){
  float fl=.90+.16*(vn(vec2(uTime*5.,1.))-.5)+.10*(vn(vec2(uTime*13.,4.))-.5);c*=1.+m.r*(fl/.90-1.);float open=smoothstep(.02,.20,max(m.g,m.b*.4)),deep=2.6+6.4*m.g+step(.97,m.g)*20.;
  if(m.b>.8&&d.y>0.&&uDay<.98)c+=aurora(d,yaw)*(1.-uDay)*smoothstep(.8,1.,m.b);else if(m.b>.3)c+=c*vec3(.02,.55,.28)*(.5+.5*vn(vec2(uTime*.05,yaw)))*(1.-uDay)*.35*m.g;
  if(d.y<0.&&m.b>.28&&m.b<.8){float t=(1.34+e.y)/-d.y;vec2 p=(e+d*t).xz;float w=fbm(p*vec2(.35,1.1)+vec2(uTime*.9,uTime*.12),3);c=mix(c,c*1.25+mix(vec3(.004,.006,.009),vec3(.10),uDay),smoothstep(.45,.75,w)*.5*smoothstep(.1,.5,m.g)*exp(-t*.035));}
  vec3 D=vec3(dot(d.xz,vec2(.6517,.7585)),d.y,-dot(d.xz,vec2(.7585,-.6517))),E=vec3(dot(e.xz,vec2(.6517,.7585)),e.y,-dot(e.xz,vec2(.7585,-.6517)));if(m.g>.10)c+=flames(E,D,4.68,vec2(0.,-1.10),vec2(.36,.62))*1.2;
  return mix(c,mix(vec3(.26,.32,.42),vec3(1.),uDay),clamp(flakes(e,d,deep)*open*mix(.62,.80,uDay),0.,1.));}
vec3 tarn(vec3 c,vec3 m,vec3 e,vec3 d,float yaw){
  float open=smoothstep(.12,.75,m.g);vec3 air=mix(vec3(.022,.036,.068),vec3(.56,.64,.67),uDay);
  if(d.y<-.0005&&m.b>.35){vec3 c0=c;float t=(1.86+e.y)/-d.y;vec2 p=(e+d*t).xz;float far=exp(-t*.020);vec3 n=ripple(p*vec2(.55,.95)+vec2(uTime*.10,uTime*.20),far,.24);float rg=rings(p)*exp(-t*.10);n=normalize(n+vec3(rg*.10,0.,rg*.10));vec3 f=reflect(d,n);f.y=max(abs(f.y),.003);float fr=.04+.96*pow(1.-max(dot(-d,n),0.),4.);
    vec3 w=mix(mix(vec3(.004,.009,.012),vec3(.030,.060,.055),uDay),mirror(normalize(f),air),clamp(fr*1.25+.10,0.,.92));w+=mix(vec3(.05,.06,.08),vec3(.30),uDay)*rg;c=mix(c0,mix(air,w,exp(-t*.0055)),smoothstep(.35,.95,m.b));}
  float f=fbm(vec2(yaw*2.2+uTime*.012,d.y*9.-uTime*.004),3);c=mix(c,air,open*smoothstep(.30,.75,f)*exp(-abs(d.y-.035)*11.)*.62);
  return c+mix(vec3(.20,.26,.36),vec3(.95,1.,1.),uDay)*falling(d,yaw,.05,.95,1.)*open*mix(.15,.13,uDay);}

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
    if(uRoom==9)c=wood(c,m,uEye,d,yaw);else if(uRoom==10)c=shore(c,m,uEye,d,yaw);else if(uRoom==11)c=frost(c,m,uEye,d,yaw);else if(uRoom==12)c=tarn(c,m,uEye,d,yaw);
    c=pow(max(c,0.),vec3(.4545));}
  o=vec4(c*uFade+(h2(gl_FragCoord.xy+fract(uTime)*61.)-.5)/220.,1.);
}
