#version 300 es
precision highp float;
// Draws the 3D room behind the flat screens. Nothing here touches the screens themselves.
in vec2 vP; out vec4 o;
uniform mat3 uRot; uniform vec3 uEye; uniform vec4 uView; uniform int uEnv; uniform float uDim; uniform vec3 uTint; uniform float uTime;
uniform sampler2D uCam; uniform vec2 uCamTan; uniform float uScreen,uFade,uDay;
float h1(float n){return fract(sin(n*127.1)*43758.5453);}
float h2(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float line(float x,float w){float f=fwidth(x)+1e-4;float d=abs(fract(x-.5)-.5);return (1.-smoothstep(w,w+f*1.5,d))*clamp(1.5-f*2.,0.,1.);}
float rbox(vec2 p,vec2 b,float r){vec2 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float fill(float d){float f=fwidth(d)+1e-4;return 1.-smoothstep(-f,f,d);}
// ray leaves a box from the inside: returns distance, sets the face normal
float room(vec3 e,vec3 d,vec3 lo,vec3 hi,out vec3 n){vec3 t=max((lo-e)/d,(hi-e)/d);float m=min(t.x,min(t.y,t.z));n=m==t.x?vec3(-sign(d.x),0,0):m==t.y?vec3(0,-sign(d.y),0):vec3(0,0,-sign(d.z));return m;}
// solid box in the room: keeps the nearest hit
void box(vec3 e,vec3 d,vec3 c,vec3 h,int id,inout float t,inout vec3 n,inout int m){vec3 k=1./d,a=(c-e)*k,b=abs(k)*h,lo=a-b,hi=a+b;float x=max(lo.x,max(lo.y,lo.z)),y=min(hi.x,min(hi.y,hi.z));if(x<y&&x>.02&&x<t){t=x;m=id;n=-sign(d)*(x==lo.x?vec3(1,0,0):x==lo.y?vec3(0,1,0):vec3(0,0,1));}}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+vec2(1,1)),f.x),f.y);}
// soft darkening where walls meet, gives rooms real depth
float corner(vec3 p,vec3 lo,vec3 hi,vec3 n){vec3 a=min(p-lo,hi-p)+abs(n)*9.;vec3 k=1.-.42*exp(-a*2.4);return k.x*k.y*k.z;}
vec3 stars(vec3 d){vec3 a=abs(d);vec2 u=a.x>a.y&&a.x>a.z?d.yz/a.x:a.y>a.z?d.xz/a.y:d.xy/a.z;vec2 g=u*38.,c=floor(g);float r=h2(c+floor(a.x*2.));vec2 q=fract(g)-.5-(vec2(h2(c+3.),h2(c+7.))-.5)*.6;return vec3(.85,.92,1.)*smoothstep(.10,.0,length(q))*step(.82,r)*(r-.75)*4.;}

vec3 cinema(vec3 e,vec3 d){
  vec3 n;float t=room(e,d,vec3(-8.,-4.6,-12.),vec3(8.,5.2,6.),n);vec3 p=e+d*t,c;
  vec3 L=uTint*uScreen*1.5+vec3(.16,.11,.08)*uDim+vec3(.52,.47,.42)*uDay*(1.-.6*uScreen);           // light from the picture plus house lights
  float fall=6./(6.+dot(p-vec3(0,1,-12),p-vec3(0,1,-12))*.12);
  if(n.z>.5){c=vec3(.035)*L*3.;float s=fill(rbox(p.xy-vec2(0,1.),vec2(5.,3.05),.05));c=mix(c,vec3(.018,.019,.022)+L*.05,s);}
  else if(abs(n.x)>.5){float k=fract(p.z*.5);c=vec3(.16,.05,.055)*(.55+.45*smoothstep(0.,.12,k)*smoothstep(1.,.88,k));
    c*=L*fall*2.2;float s=length(vec2((fract(p.z*.25)-.5)*4.,p.y-1.8));c+=vec3(1.,.55,.25)*uDim*(.30*exp(-s*s*1.1)+.8*exp(-s*s*30.));}
  else if(n.y>.5)c=vec3(.09,.03,.035)*L*fall*2.;
  else{c=vec3(.05)*L*fall*1.6;vec2 g=fract(p.xz*.5)-.5;c+=vec3(1.,.85,.6)*uDim*.6*smoothstep(.05,.03,length(g));}
  c*=corner(p,vec3(-8.,-4.6,-12.),vec3(8.,5.2,6.),n);
  for(int i=0;i<8;i++){                                       // tiered rows, nearest first
    float z=-1.7-float(i)*1.15,k=(z-e.z)/d.z;if(k<=0.||k>t)continue;
    vec3 q=e+d*k;float top=-.95-float(i)*.27;if(abs(q.x)>7.3)continue;
    float aisle=step(.55,abs(abs(q.x)-3.4));
    float id=floor(q.x/.66),x=(fract(q.x/.66)-.5)*.66;float s=rbox(vec2(x,q.y-(top-.5)),vec2(.29,.5),.13);
    float m=fill(s)*aisle;
    if(m>.02){float rim=smoothstep(-.09,0.,s);vec3 sc=vec3(.30,.045,.05)*(.45+.3*h1(id+float(i)*9.))*L*1.1+L*rim*.22*smoothstep(top-.5,top,q.y);c=mix(c,sc,m);break;}
    if(q.y<top-.85){c=vec3(.03,.02,.02)*L+vec3(1.,.55,.22)*(.25+uDim)*.5*exp(-abs(q.y-top+.93)*38.)*(1.-aisle);break;}
  }
  vec3 bo=vec3(0,3.6,5.5),bd=normalize(vec3(0,1,-12)-bo),w=e-bo;float bb=dot(d,bd),den=max(1.-bb*bb,1e-3),u=clamp((bb*dot(d,w)-dot(bd,w))/-den,0.,18.);  // light beam from the projector
  float nr=length(cross(d,w+bd*u));c+=uTint*uScreen*.05*exp(-nr*nr/(.05+u*u*.012))*step(.2,uScreen)*(.8+.2*vn(d.xy*14.+uTime*.1));
  return c;}

vec3 city(vec3 e,vec3 d){
  vec3 c=mix(vec3(.10,.09,.20),vec3(.015,.02,.055),smoothstep(-.02,.45,d.y))+vec3(.35,.16,.10)*exp(-abs(d.y+.02)*9.);
  vec3 noon=mix(vec3(.72,.83,.92),vec3(.16,.38,.75),smoothstep(-.02,.7,d.y));noon=mix(noon,vec3(.95),.75*smoothstep(.5,.8,vn(d.xz/(abs(d.y)+.12)*1.3+uTime*.006))*smoothstep(.02,.2,d.y));c=mix(c,noon,uDay);
  c+=stars(d)*.35*smoothstep(.1,.4,d.y)*(1.-uDay);
  float a=atan(d.x,-d.z);
  for(int i=2;i>=0;i--){float s=9.+float(i)*7.,u=a*s+float(i)*13.,id=floor(u),r=h1(id+float(i)*51.);
    float top=(.05+.30*r*r)*(1.-.18*float(i))-.02;float y=d.y/length(d.xz);
    if(y<top){float f=fract(u);vec3 b=mix(vec3(.018,.022,.045),vec3(.07,.06,.11),float(i)*.4);
      vec2 w=vec2(f*7.,y*(70.+float(i)*30.));vec2 g=fract(w);float on=step(.60,h2(floor(w)+id*3.1));
      float fw=clamp(1.4-fwidth(w.y)*1.6,.25,1.);
      b+=mix(vec3(1.,.72,.38),vec3(.65,.82,1.),step(.8,h1(id+floor(w.y))))*on*step(.22,g.x)*step(.3,g.y)*step(.05,f)*step(f,.95)*(.75-.2*float(i))*fw;
      vec3 nb=mix(vec3(.30,.33,.37),vec3(.62,.60,.56),h1(id*3.7+float(i)))*(.75+.25*step(.12,f));nb=mix(nb,vec3(.20,.32,.43)+.12*g.y,step(.22,g.x)*step(.3,g.y)*step(.05,f)*step(f,.95)*fw*.85);nb=mix(nb,vec3(.66,.77,.87),.18+.22*float(i));
      c=mix(b,nb,uDay);}}
  return c;}
vec3 loft(vec3 e,vec3 d){
  vec3 lo=vec3(-4.6,-1.5,-5.5),hi=vec3(4.6,1.9,4.5),n;float t=room(e,d,lo,hi,n);vec3 p=e+d*t,c;
  vec3 warm=vec3(1.,.62,.32)*uDim;vec3 lamp=vec3(3.7,-.1,-4.6);
  float gl=1./(1.+dot(p-lamp,p-lamp)*.55);
  if(n.z>.5||n.x>.5){float u=n.z>.5?p.x:p.z;vec3 v=city(e,d);          // tall windows in front and on the left
    float fr=max(max(line(u/1.53,.022),line((p.y-1.05)/3.,.013)),max(step(1.72,p.y),step(p.y,-1.32)));
    c=mix(v,vec3(.02,.021,.024)+warm*gl*.25+uDay*.10,fr);}
  else if(n.y>.5){float pl=p.x/.22;float r=h1(floor(pl));vec3 wood=vec3(.27,.15,.085)*(.7+.5*r)*(1.-.35*line(pl,.02))*(1.-.3*line(p.z/1.7+r*3.,.004));
    float rug=fill(rbox(p.xz-vec2(0,-2.3),vec2(1.9,1.2),.1));wood=mix(wood,vec3(.17,.19,.22)*(.9+.2*h2(floor(p.xz*60.))),rug);
    c=wood*(warm*gl*2.4+vec3(.10,.11,.17)+uDay*vec3(1.5,1.5,1.45)*(.45+.55*exp(-(p.z+5.5)*.30)));vec3 r2=reflect(d,n);if(r2.z<0.)c+=city(p,r2)*.10*(1.-rug);}
  else if(n.y<-.5)c=vec3(.10,.095,.09)*(warm*(gl*2.+.25)+vec3(.05,.05,.08)+uDay*4.2);
  else{float br=0.;vec2 q=vec2((n.x!=0.?p.z:p.x)/.42,p.y/.14);q.x+=.5*mod(floor(q.y),2.);br=max(line(q.x,.03),line(q.y,.06));
    c=vec3(.33,.17,.12)*(.75+.35*h2(floor(q)))*(1.-.45*br)*(warm*(gl*2.+.22)+vec3(.05,.05,.08)+uDay*vec3(1.35,1.32,1.28));}
  c*=corner(p,lo,hi,n);if(n.y>.5)c+=vec3(.05,.06,.12)*exp(-(p.z+5.5)*.5);
  float bt=t;vec3 bn;int bm=0;for(int i=0;i<4;i++)box(e,d,vec3(0,1.78,-4.6+float(i)*2.2),vec3(4.6,.12,.10),1,bt,bn,bm);
  vec3 so=vec3(3.4,-1.5,-2.2);box(e,d,so+vec3(0,.24,0),vec3(.62,.24,1.25),2,bt,bn,bm);box(e,d,so+vec3(.52,.52,0),vec3(.14,.52,1.25),2,bt,bn,bm);box(e,d,so+vec3(0,.36,1.2),vec3(.62,.36,.13),2,bt,bn,bm);box(e,d,so+vec3(0,.36,-1.2),vec3(.62,.36,.13),2,bt,bn,bm);
  box(e,d,vec3(0,-1.17,-2.3),vec3(.75,.03,.42),3,bt,bn,bm);box(e,d,vec3(0,-1.35,-2.3),vec3(.5,.15,.06),3,bt,bn,bm);
  if(bm>0){t=bt;p=e+d*t;vec3 l=lamp-p;float q=dot(l,l);c=(bm==1?vec3(.10,.065,.045):bm==2?vec3(.20,.24,.27):vec3(.24,.14,.08))*(warm*(max(dot(bn,l/sqrt(q)),0.)*2.6/(1.+q*.5)+.14)+vec3(.05,.06,.11)*(1.+max(bn.z*-1.,0.))+uDay*vec3(1.2)*(.45+.35*max(bn.y,0.)+.35*max(-bn.x,0.)))*(bm==2?.6+.4*smoothstep(-1.5,-.8,p.y):1.);}
  vec3 w=lamp-e;float k=max(dot(w,d),0.);float s=length(w-d*k);if(k<t+.4)c+=warm*(smoothstep(.17,.15,s)*1.1+.10/(.12+s*s*3.));
  return c;}

vec3 zen(vec3 e,vec3 d){
  vec3 c=mix(vec3(.022,.05,.058),vec3(.006,.009,.013),smoothstep(0.,.5,abs(d.y)))*(.4+uDim);
  float ha=atan(d.x,-d.z),hy=d.y/length(d.xz);vec3 md=normalize(vec3(-.55,.42,-1.));float mk=dot(normalize(d*vec3(1,sign(d.y),1)),md);
  c+=vec3(.55,.75,.75)*(smoothstep(.9985,.9988,mk)*step(0.,d.y)*.8+pow(max(mk,0.),60.)*.10)*(.3+uDim);
  if(d.y>0.){c+=stars(d)*.22;for(int i=2;i>=0;i--){float f=float(i),hh=.03+.05*f+.05*vn(vec2(ha*(3.+f)+f*9.,f))+.02*vn(vec2(ha*11.+f,3.));c=mix(c,mix(vec3(.007,.014,.017),vec3(.025,.055,.062),f*.5)*(.4+uDim),smoothstep(.004,-.004,hy-hh));}}
  if(uDay>.001){vec3 w=mix(vec3(.93,.95,.96),vec3(.62,.76,.90),smoothstep(0.,.9,d.y));if(d.y>0.){w+=vec3(.5,.42,.3)*pow(max(mk,0.),220.);for(int i=2;i>=0;i--){float f=float(i),hh=.03+.05*f+.05*vn(vec2(ha*(3.+f)+f*9.,f))+.02*vn(vec2(ha*11.+f,3.));w=mix(w,mix(vec3(.62,.70,.76),vec3(.80,.86,.90),f*.5),smoothstep(.004,-.004,hy-hh));}}
    else{vec3 p=e+d*((-1.5-e.y)/min(d.y,-.002));float r=length(p.xz);w=mix(vec3(.86,.88,.89),vec3(.93,.95,.96),smoothstep(4.,22.,r));w-=vec3(.30,.27,.25)*max(line(p.x,.008),line(p.z,.008))*exp(-r*.13);}
    c=mix(c,w,uDay);}
  if(d.y<-.002){vec3 p=e+d*((-1.5-e.y)/d.y);float r=length(p.xz);
    float g=max(line(p.x,.008),line(p.z,.008));c+=vec3(.16,.55,.53)*g*exp(-r*.16)*(.35+uDim)*(1.-uDay);
    c+=vec3(.10,.30,.30)*exp(-r*r*.12)*.35*uDim*(1.-uDay);}
  return c;}

vec3 space(vec3 e,vec3 d){
  vec3 c=vec3(.004,.006,.014)+stars(d);
  vec3 pc=vec3(.8,-1.35,-1.75);float R=1.45,b=dot(pc,d),q=dot(pc,pc)-R*R,disc=b*b-q;      // planet, far away
  vec3 sun=normalize(vec3(-.55,.62,.35));
  float lim=sqrt(max(dot(pc,pc)-b*b,0.))-R;
  if(disc>0.&&b>0.){vec3 n=normalize(d*(b-sqrt(disc))-pc);float l=max(dot(n,sun),0.);vec3 g=n*4.5+vec3(uTime*.004,0,0);
    float f=0.,a=.5;for(int i=0;i<5;i++){f+=a*(sin(g.x+1.7*sin(g.y*1.3))*sin(g.y+1.3*sin(g.z))*.5+.5);g=g*1.93+g.yzx*.35+2.1;a*=.5;}
    vec3 s=mix(vec3(.02,.12,.27),vec3(.14,.24,.13),smoothstep(.50,.56,f));s=mix(s,vec3(.85),smoothstep(.56,.72,fract(f*3.7))*.7);
    float rim=pow(1.-max(dot(n,-d),0.),3.);c=s*(l*1.25+.015)+vec3(.25,.55,1.)*rim*l*.9;}
  else if(b>0.)c+=vec3(.2,.5,1.)*exp(-lim*22.)*.7;
  return c;}
vec3 station(vec3 e,vec3 d){
  vec3 n;float t=room(e,d,vec3(-3.4,-1.6,-4.6),vec3(3.4,1.9,5.),n);vec3 p=e+d*t,c;
  vec3 amb=vec3(.55,.68,.8)*(.10+.55*uDim)+uDay*vec3(1.35);float win=0.;
  if(n.z>.5){float s=rbox(p.xy-vec2(0,.25),vec2(2.9,1.3),.6);win=fill(s);c=vec3(.30,.32,.35)*amb*(1.-.4*line(p.x/1.1,.01));c=mix(c,vec3(.05),fill(abs(s-.06)-.06));win*=1.-line((p.x)/1.95+.5,.018);}
  else if(abs(n.x)>.5){float z=p.z/1.9;float s=rbox(vec2((fract(z)-.5)*1.9,p.y-.35),vec2(.62,.62),.3);win=fill(s);
    c=vec3(.36,.38,.41)*amb*(1.-.5*line(z,.008))*(1.-.35*line(p.y/.7,.012));c=mix(c,vec3(.06),fill(abs(s-.05)-.05));}
  else if(n.y>.5){vec2 g=p.xz/.7;c=vec3(.15,.16,.18)*amb*(1.-.6*max(line(g.x,.015),line(g.y,.015)));c+=vec3(.3,.8,1.)*uDim*.5*smoothstep(.05,.02,abs(abs(p.x)-3.));}
  else{c=vec3(.28,.30,.33)*amb*(1.-.4*line(p.z/1.2,.01));float s=abs(abs(p.x)-1.6);c+=vec3(.85,.95,1.)*uDim*(smoothstep(.10,.07,s)+.18*exp(-s*3.));}
  c*=corner(p,vec3(-3.4,-1.6,-4.6),vec3(3.4,1.9,5.),n)*corner(p,vec3(-3.4,-1.6,-4.6),vec3(3.4,1.9,5.),n);
  if(n.y>.5){vec2 g=(p.xz-vec2(.5,-3.1))/vec2(2.2,1.3);c+=vec3(.10,.17,.26)*exp(-dot(g,g));}                    // planet light on the floor
  return mix(c,space(e*.02,d),win);}

// ---------- rainy cabin ----------
vec3 forest(vec3 d){
  float a=atan(d.x,-d.z),y=d.y/length(d.xz);vec3 md=normalize(vec3(-1.,.62,-.55));
  vec3 mist=mix(vec3(.105,.165,.235),vec3(.60,.66,.69),uDay),c=mix(mist,mix(vec3(.022,.036,.07),vec3(.42,.50,.57),uDay),smoothstep(-.05,1.1,y));
  c+=vec3(.20,.27,.34)*pow(max(dot(d,md),0.),9.)*.55;c*=.85+.3*vn(vec2(a*2.+uTime*.01,y*3.));
  for(int i=3;i>=0;i--){float f=float(i),s=3.2+f*2.6,u=a*s+f*7.3,id=floor(u),r=h1(id+f*31.),x=fract(u)-.5-(r-.5)*.35;
    float top=(.62-.12*f)*(.55+.6*r),k=(top-y)*s*.20;float saw=.62+.55*fract(y*(17.+f*9.)+r*5.);
    float in_=smoothstep(.02+f*.01,-.02,abs(x)-k*saw)*step(y,top);in_=max(in_,smoothstep(.02,-.02,y+.10+.03*f-.05*vn(vec2(u*1.5,f))));
    c=mix(c,mix(mix(vec3(.008,.016,.026),vec3(.045,.095,.060),uDay),mist*.8,f*.26+.10*smoothstep(.2,-.2,y)),in_);}
  for(int i=0;i<2;i++){float f=float(i),u=a*(46.+f*50.)+y*2.,r=h1(floor(u)+f*77.);float v=fract(y*(1.1+f*.5)+uTime*(1.5+r*.7)+r*9.);c+=vec3(.30,.40,.50)*.20*smoothstep(.16,.0,abs(fract(u)-.5))*smoothstep(.0,.05,v)*smoothstep(.22,.06,v);}
  return c;}
// water on the glass: xy bends the view, z is the bright edge of a drop
vec3 wet(vec2 p){vec3 o=vec3(0);
  for(int i=0;i<2;i++){float f=float(i),s=1.+f*.7;vec2 g=p*vec2(8.,2.4)*s;float cr=h1(floor(g.x)+f*17.);g.y+=uTime*(.10+.32*cr)+cr*9.;vec2 c=floor(g),q=fract(g)-.5;float r=h2(c+f*5.);
    float x=(r-.5)*.55+.07*sin(g.y*6.+r*20.),dy=-.28+.2*sin(uTime*(.6+r)+r*30.);vec2 v=(q-vec2(x,dy))*vec2(1.,3.3);float on=step(.35,r),b=on*smoothstep(.17,.04,length(v));
    float tr=on*smoothstep(.055,.0,abs(q.x-x))*smoothstep(dy,dy+.12,q.y)*smoothstep(.5,.1,q.y);o.xy+=v*b*3.2+vec2(tr*(q.x-x)*4.,0);o.z+=b*smoothstep(-.02,.12,v.y)*.6+tr*.10;}
  vec2 g=p*26.,c=floor(g);float r=h2(c);vec2 v=fract(g)-.5-(vec2(r,h2(c+9.))-.5)*.5;float life=fract(uTime*.06+r*7.);float b=step(.45,r)*smoothstep(.26*r,.04,length(v))*(1.-life);o.xy+=v*b*1.6;o.z+=b*smoothstep(0.,.14,v.y)*.45;
  return o;}
vec3 pane(vec3 d,vec2 p,vec3 ax,vec3 ay){vec3 w=wet(p);vec3 c=forest(normalize(d+ax*w.x*.55+ay*w.y*.55));return c+vec3(.42,.52,.60)*w.z*.42+vec3(.10,.05,.018)*uDim*.35;}
vec3 planks(vec2 p,float w,vec3 col){float x=p.x/w,i=floor(x),r=h1(i+3.);float g=vn(vec2(p.x*55.,p.y*2.2+r*40.))*.6+vn(vec2(p.x*160.,p.y*5.))*.4;float kn=smoothstep(.10,.0,length(vec2(fract(x)-.5,(fract(p.y*.45+r*3.)-.5)*3.)))*step(.55,r);return col*(.68+.45*r)*(.72+.5*g)*(1.-.5*kn)*(1.-.65*line(x,.022));}
float rb3(vec3 p,vec3 b,float r){vec3 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-r;}
float smin(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return min(a,b)-h*h*k*.25;}
float chair(vec3 p){float c=.82,s=.57;p.xz=vec2(c*p.x-s*p.z,s*p.x+c*p.z);float a=rb3(p-vec3(0,.34,.02),vec3(.36,.15,.38),.09);vec3 q=p-vec3(0,.66,-.36);q.z+=q.y*.22;a=smin(a,rb3(q,vec3(.40,.48,.12),.11),.05);
  q=vec3(abs(p.x)-.44,p.y-.40,p.z);a=smin(a,rb3(q,vec3(.11,.25,.42),.10),.04);q=vec3(abs(p.x)-.36,p.y-.07,abs(p.z)-.30);return min(a,rb3(q,vec3(.03,.10,.03),.01));}
vec3 cabin(vec3 e,vec3 d){
  // walls and the two roof slopes
  float t=1e9;vec3 n;int f=0;
  #define PL(N,D,I) {float k=dot(d,N);if(k>1e-5){float x=(D-dot(e,N))/k;if(x<t){t=x;n=-(N);f=I;}}}
  PL(vec3(0,-1,0),1.5,1) PL(vec3(-1,0,0),3.6,2) PL(vec3(1,0,0),3.6,3) PL(vec3(0,0,-1),5.,4) PL(vec3(0,0,1),4.,5) PL(vec3(-.482,.876,0),2.979,6) PL(vec3(.482,.876,0),2.979,7)
  int m=0;vec3 bn=n;float shell=t;
  for(int i=0;i<4;i++){float z=-4.1+float(i)*2.1;box(e,d,vec3(0,1.42,z),vec3(3.6,.10,.10),1,t,bn,m);box(e,d,vec3(0,2.35,z),vec3(.08,.95,.08),1,t,bn,m);}
  box(e,d,vec3(0,3.28,0),vec3(.11,.14,5.),1,t,bn,m);box(e,d,vec3(-3.5,-.05,-4.9),vec3(.13,1.5,.13),1,t,bn,m);box(e,d,vec3(3.5,-.05,-4.9),vec3(.13,1.5,.13),1,t,bn,m);
  if(d.x>-.2*abs(d.z)){                                      // bunk loft on the right
    box(e,d,vec3(2.45,.18,-3.7),vec3(1.12,.07,1.28),1,t,bn,m);box(e,d,vec3(2.5,.34,-3.75),vec3(1.0,.10,1.12),2,t,bn,m);box(e,d,vec3(2.5,.44,-3.35),vec3(1.02,.05,.70),3,t,bn,m);box(e,d,vec3(2.5,.50,-4.55),vec3(.62,.09,.22),4,t,bn,m);
    box(e,d,vec3(2.45,-1.12,-3.7),vec3(1.12,.10,1.28),1,t,bn,m);box(e,d,vec3(2.5,-.95,-3.75),vec3(1.0,.09,1.12),2,t,bn,m);box(e,d,vec3(2.5,-.86,-3.35),vec3(1.02,.05,.70),3,t,bn,m);box(e,d,vec3(2.5,-.80,-4.55),vec3(.62,.09,.22),4,t,bn,m);
    box(e,d,vec3(1.37,-.35,-2.48),vec3(.06,1.15,.06),1,t,bn,m);box(e,d,vec3(1.37,-.35,-4.92),vec3(.06,1.15,.06),1,t,bn,m);box(e,d,vec3(3.5,-.35,-2.48),vec3(.06,1.15,.06),1,t,bn,m);
    box(e,d,vec3(1.37,.74,-3.7),vec3(.035,.035,1.2),1,t,bn,m);box(e,d,vec3(1.37,.54,-3.7),vec3(.025,.025,1.2),1,t,bn,m);
    box(e,d,vec3(1.62,-.45,-2.36),vec3(.03,1.05,.035),1,t,bn,m);box(e,d,vec3(2.06,-.45,-2.36),vec3(.03,1.05,.035),1,t,bn,m);for(int i=0;i<5;i++)box(e,d,vec3(1.84,-1.2+float(i)*.34,-2.36),vec3(.20,.022,.03),1,t,bn,m);}
  box(e,d,vec3(-1.05,-.98,-3.55),vec3(.27,.025,.27),1,t,bn,m);box(e,d,vec3(-1.05,-1.25,-3.55),vec3(.04,.25,.04),1,t,bn,m);        // side table
  vec3 co=vec3(-2.15,-1.5,-3.25);{float mt=0.;vec3 cn=vec3(0);int cm=0;float bt=t;box(e,d,co+vec3(0,.62,0),vec3(.78,.64,.78),9,bt,cn,cm);
    if(cm==9){mt=bt;for(int i=0;i<34;i++){float x=chair(e+d*mt-co);if(x<.004||mt>t)break;mt+=x;}if(mt<t&&chair(e+d*mt-co)<.012){t=mt;m=5;vec3 q=e+d*t-co;vec2 h=vec2(.008,0);bn=normalize(vec3(chair(q+h.xyy)-chair(q-h.xyy),chair(q+h.yxy)-chair(q-h.yxy),chair(q+h.yyx)-chair(q-h.yyx)));}}}
  vec3 p=e+d*t,c,alb;n=bn;float glassy=0.,blue=1.;
  vec3 wood=vec3(.42,.215,.095),dark=vec3(.115,.062,.036);
  if(m==1)alb=dark*(.65+.7*vn(vec2(dot(p.xy,vec2(1.3,1))*3.+p.z*3.,(abs(n.y)>.5?p.x+p.z:p.y+p.z)*38.)));
  else if(m==2)alb=vec3(.52,.47,.40);else if(m==4)alb=vec3(.62,.56,.47);
  else if(m==3){vec2 g=p.xz*5.;alb=mix(vec3(.36,.06,.045),vec3(.07,.05,.055),.55*step(.5,fract(g.x))+.35*step(.5,fract(g.y)));}
  else if(m==5)alb=vec3(.30,.115,.05)*(.8+.3*vn(p.xy*50.));
  else if(f==1){alb=planks(p.xz,.19,vec3(.30,.155,.075));vec2 q=p.xz-vec2(-.3,-2.4);float r=rbox(q,vec2(1.55,1.05),.08);float k=fill(r);vec2 z=abs(fract(q*2.2)-.5);alb=mix(alb,mix(vec3(.30,.05,.04),vec3(.42,.30,.18),smoothstep(.02,-.0,abs(z.x+z.y-.45)-.04))*(.75+.3*vn(p.xz*70.))*(1.-.5*smoothstep(-.12,-.10,r)),k);}
  else if(f==2){vec2 q=vec2(p.z+1.35,p.y-.17);float s=rbox(q,vec2(3.15,1.08),.02);alb=planks(p.yz,.17,wood);
    if(s<0.){glassy=1.;c=pane(d,p.zy,vec3(0,0,1),vec3(0,1,0));float fr=max(line(q.x/2.1+.5,.022),line((q.y+.0)/2.4+.72,.012));if(fr>.5||s>-.05){glassy=0.;alb=dark;}}else if(s<.13)alb=dark*1.3;}
  else if(f==6){float u=(length(vec2(p.x,p.y-3.4))-1.75);vec2 q=vec2(p.z+1.1,u);vec2 w=vec2(mod(q.x+1.05,2.1)-1.05,u);float s=max(rbox(w,vec2(.84,1.05),.03),abs(q.x)-3.15);alb=planks(vec2(u,p.z),.16,wood*.85);
    if(s<0.){glassy=1.;c=pane(d,vec2(p.z,u*-1.),vec3(0,0,1),vec3(-.876,-.482,0));if(s>-.05){glassy=0.;alb=dark;}}else if(s<.09)alb=dark*1.2;}
  else if(f==7)alb=planks(vec2(length(vec2(p.x,p.y-3.4)),p.z),.16,wood*.85);
  else alb=planks(f==3?p.yz:p.yx,.17,wood);
  if(glassy<.5){
    vec3 L[6];L[0]=vec3(.15,.62,-4.78);L[1]=vec3(3.38,.75,-1.55);L[2]=vec3(-1.05,-.66,-3.55);L[3]=vec3(-3.42,-.70,-.9);L[4]=vec3(.75,1.02,-2.0);L[5]=vec3(2.5,-.1,-4.7);
    c=vec3(0);for(int i=0;i<6;i++){vec3 l=L[i]-p;float q=dot(l,l),fl=.88+.12*sin(uTime*(7.+float(i)*1.7)+sin(uTime*(3.1+float(i)))*2.);c+=vec3(1.,.50,.17)*fl*(.22+.78*max(dot(n,l/sqrt(q)),0.))*(i==2||i==3?.55:i==5?.4:1.)/(.22+q);}
    c*=uDim*2.1;c+=vec3(1.,.55,.25)*.035*uDim;
    float sky=max(dot(n,normalize(vec3(-1.,.7,0.))),0.);c+=vec3(.10,.16,.25)*(.10+.9*sky)*exp(-(p.x+3.6)*.34)*(1.-uDay);c=mix(c,c*.55+vec3(.92,.97,1.)*(.42+1.1*sky)*(.40+.75*exp(-(p.x+3.6)*.30)),uDay);
    c*=alb*1.6;
    vec3 a=min(vec3(3.6-abs(p.x),p.y+1.5,min(p.z+5.,4.-p.z)),vec3(9.))+abs(n)*9.;if(m==0){vec3 k=1.-.5*exp(-a*3.);c*=k.x*k.y*k.z;}
    if(m==0&&f==1){vec3 q=p-co;c*=1.-.65*exp(-dot(q.xz,q.xz)*2.2);q=p-vec3(2.45,0,-3.7);c*=1.-.5*exp(-dot(q.xz,q.xz)*.7);vec3 rf=reflect(d,n);if(rf.x<0.)c+=forest(rf)*.05*exp(-(p.x+3.6)*.4);}
  }
  // candle flames, sconces and a hanging lantern: small bright cores with a halo
  for(int i=0;i<9;i++){vec3 l=i==0?vec3(.15,.62,-4.82):i==1?vec3(3.42,.75,-1.55):i==2?vec3(-1.05,-.74,-3.55):i==3?vec3(-.93,-.80,-3.47):i==4?vec3(-3.46,-.78,-.9):i==5?vec3(-3.46,-.70,-1.12):i==6?vec3(.75,1.02,-2.0):i==7?vec3(-3.46,-.80,-2.9):vec3(2.5,-.1,-4.85);
    vec3 w=l-e;float k=dot(w,d);if(k<0.||k>t+.25)continue;vec3 q=e+d*k-l;float fl=.86+.14*sin(uTime*(8.+float(i)*1.3)+sin(uTime*4.+float(i)*2.)*2.);bool big=i<2||i==6||i==8;
    if(big){float s=rbox(vec2(length(q.xz),q.y),vec2(.065,.11),.03);c=mix(c,vec3(1.,.60,.24)*(1.1+.7*exp(-dot(q,q)*160.))*(.25+uDim*1.4)*fl,fill(s));}
    else{float s=rbox(vec2(length(q.xz),q.y+.12),vec2(.028,.085),.01);c=mix(c,vec3(.95,.72,.45)*(.10+uDim*(.25+.8*smoothstep(-.2,-.04,q.y))),fill(s));vec2 z=vec2(length(q.xz)*(1.+max(q.y,0.)*9.),q.y*.42);c+=vec3(1.4,.85,.32)*smoothstep(.018,.004,length(z))*(.3+uDim)*fl;}
    float s=dot(q,q);c+=vec3(1.,.46,.13)*uDim*fl*(big?.034:.012)/(.03+s*2.2);}
  return c;}

void main(){
  vec3 l=vec3(vP*uView.zw+uView.xy,-1.);
  if(uEnv==9){vec2 uv=l.xy/uCamTan*.5+.5;vec2 k=step(vec2(0),uv)*step(uv,vec2(1));o=vec4(texture(uCam,vec2(uv.x,1.-uv.y)).rgb*k.x*k.y,uFade);return;}
  vec3 d=normalize(uRot*l)+vec3(1e-6);
  vec3 c=uEnv==0?cinema(uEye,d):uEnv==1?loft(uEye,d):uEnv==2?zen(uEye,d):uEnv==3?station(uEye,d):cabin(uEye,d);
  c=pow(max(c,0.),vec3(.58));c+=(h2(gl_FragCoord.xy)-.5)/200.;o=vec4(c,uFade);
}
