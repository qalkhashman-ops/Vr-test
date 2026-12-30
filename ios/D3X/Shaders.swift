// Made from the Android app's shaders, so both apps look the same.
enum GLSL {
static let QUAD_VS = #"""
#version 300 es
uniform mat3 uRot; uniform vec3 uEye,uC,uR,uU; uniform vec4 uView; uniform vec2 uSlice,uGrow; uniform mat4 uST; out vec2 vP,vUv;
void main(){ vP=vec2(float(gl_VertexID&1)*2.-1.,float(gl_VertexID>>1)*2.-1.)*uGrow;
 vec3 p=transpose(uRot)*(uC+uR*vP.x+uU*vP.y-uEye); gl_Position=vec4((p.xy+uView.xy*p.z)/uView.zw,0.,-p.z);
 vUv=(uST*vec4(uSlice.x+(vP.x*.5+.5)*uSlice.y,vP.y*.5+.5,0.,1.)).xy; }
"""#
static let PANEL_FS = #"""
#version 300 es
precision highp float; in vec2 vP,vUv; out vec4 o; uniform sampler2D uTex; uniform sampler2D uRoom; uniform vec2 uHalf,uHot; uniform float uRad,uHover,uHeld,uTime,uAlpha,uPlate,uPlain,uFar,uDay; uniform vec2 uSize,uBend; uniform float uLite; uniform vec4 uSolid[24]; uniform int uSolids;
uniform mat4 uST; uniform vec2 uSlice,uLag,uGrab,uRip; uniform vec4 uBlob[12],uBtn; uniform int uBlobs; uniform float uBase,uK,uRing,uShow,uGlow,uBtnA,uBtnR;
vec3 room(vec2 s){ vec3 c=textureLod(uRoom,s,2.2).rgb*.24; vec2 r=4.6/uSize; for(int i=0;i<4;i++){ float a=float(i)*1.5708+.3; c+=textureLod(uRoom,s+vec2(cos(a),sin(a))*r*1.4,2.7).rgb*.19; } return c; }
float box(vec2 p,vec2 h,float r){ vec2 q=abs(p)-h+r; return length(max(q,0.))+min(max(q.x,q.y),0.)-r; }
float melt(float a,float b,float k){ float h=max(k-abs(a-b),0.)/k; return min(a,b)-h*h*k*.25; }
float body(vec2 p){ float d=uBase>.5?box(p,uHalf,uRad):9.; for(int i=0;i<uBlobs;i++)d=melt(d,length(p-uBlob[i].xy)-uBlob[i].z,uK); return d; }
float field(vec2 p){ float d=body(p); if(uRip.x>0.)d+=uRip.x*(sin(p.x*15./uFar+uRip.y)+sin(p.y*19./uFar-uRip.y*1.2))*.5; return d; }
void main(){ vec3 ink=vec3(1.-uDay*.96); vec3 c=vec3(0.); vec2 at=vP*uHalf;
 if(uPlain>.5){ vec2 dx=dFdx(vUv)*.25,dy=dFdy(vUv)*.25; c=(texture(uTex,vUv+dx+dy).rgb+texture(uTex,vUv+dx-dy).rgb+texture(uTex,vUv-dx+dy).rgb+texture(uTex,vUv-dx-dy).rgb)*.25; float a=max(c.r,max(c.g,c.b))*step(max(abs(vP.x),abs(vP.y)),1.)*uAlpha*uShow; o=vec4(ink*a,a); return; }
 vec2 rel=(at-uGrab*uHalf)/(uHalf.x+uHalf.y); vec2 p=at+uLag*(1.-exp(-dot(rel,rel)*3.5)); float d=field(p); vec2 n=vec2(dFdx(d),dFdy(d)); float f=abs(n.x)+abs(n.y)+1e-5; n/=max(length(n),1e-7); if(d>.166*uFar)discard;
 vec2 in01=p/uHalf; float see=uShow*step(max(abs(in01.x),abs(in01.y)),1.); if(uBase<.5){ float m=9.; vec2 z=vec2(0.); for(int i=0;i<uBlobs;i++){ float q=length(p-uBlob[i].xy)/max(uBlob[i].z,1e-4); if(q<m){ m=q; see=uBlob[i].w; z=uBlob[i].xy; } } if(length(z)>1e-4)in01+=z*(uRing/length(z)-1.)/uHalf; see*=step(max(abs(in01.x),abs(in01.y)),1.); }
 vec2 uv=(uST*vec4(uSlice.x+(in01.x*.5+.5)*uSlice.y,in01.y*.5+.5,0.,1.)).xy; vec2 dx=dFdx(uv)*.25,dy=dFdy(uv)*.25;
 // the glow: a bright line of light close to the edge and a wide soft one, a little brighter where it slowly travels round, with a touch of the room's own light. In a bright place light on light cannot be seen, so there a soft shadow sets the edge off
 float pulse=uHeld*(.30+.18*sin(uTime*5.)); float e=d/uFar; float gl=0.,bright=0.; vec3 tint=vec3(1.);
 if(e>-.10){ vec3 rl=textureLod(uRoom,gl_FragCoord.xy/uSize,5.5).rgb; bright=smoothstep(.30,.85,dot(rl,vec3(.3,.6,.1))); tint=mix(vec3(1.),rl/(max(rl.r,max(rl.g,rl.b))+.04),.30); float run=.76+.24*cos(atan(p.y/uHalf.y,p.x/uHalf.x)-uTime*.55); gl=(uGlow*run*(1.+.45*uHover)+pulse*.7)*(1.-.62*bright); }
 float far=max(e,0.); float end=1.-smoothstep(.09,.165,far); float halo=gl*(.46*exp(-far*80.)+.20*exp(-far*18.))*end; float dark=bright*min(uGlow+.25,1.)*.34*exp(-far*26.)*end;
 if(d>0.){ o=vec4(tint*halo,dark)*uAlpha; return; }                       // outside there is only light and shadow
 if(uPlate<.5)c=(texture(uTex,uv+dx+dy).rgb+texture(uTex,uv+dx-dy).rgb+texture(uTex,uv-dx+dy).rgb+texture(uTex,uv-dx-dy).rgb)*.25;
 float v=max(c.r,max(c.g,c.b))*see; float a=1.-smoothstep(-f*1.5,0.,d);
 float b=clamp(1.+d/(.075*uFar),0.,1.); float bend=b*b*b; vec2 s=gl_FragCoord.xy/uSize-n*bend*.075*uBend;
 vec3 g=uLite>.5?textureLod(uRoom,s,3.).rgb:room(s); if(bend>.02&&uLite<.5){ g.r=mix(g.r,textureLod(uRoom,s-n*bend*.008*uBend,2.).r,.7); g.b=mix(g.b,textureLod(uRoom,s+n*bend*.008*uBend,2.).b,.7); }
 float lum=dot(g,vec3(.3,.6,.1)); g=mix(g,vec3(lum)*vec3(1.08,.98,.88),.35*smoothstep(.35,.9,lum))/(1.+(.60-.45*uDay)*max(lum-.35,0.));
 g=mix(g*.86+.055,g*.42+.55,uDay); g+=.05*smoothstep(-.4,1.,vP.y)*(1.-uDay)+.10*bend;
 vec2 h=(vP*.5+.5-uHot)*uHalf*2./uFar; g+=.09*uHover*exp(-dot(h,h)*30.);
 if(uBtnA>.01){ float k=box(p-uBtn.xy,uBtn.zw,min(uBtnR,min(uBtn.z,uBtn.w))); g+=uBtnA*(.10*(1.-smoothstep(-f,f,k))+.34*exp(-abs(k)/(.0030*uFar))+.10*exp(-max(k,0.)/(.014*uFar))); }
 float solid=0.; for(int i=0;i<uSolids;i++){ vec4 z=uSolid[i]; vec2 w=abs(p-z.xy*uHalf)-z.zw*uHalf+.014*uFar; float e=length(max(w,0.))+min(max(w.x,w.y),0.)-.014*uFar; solid=max(solid,1.-smoothstep(-f,0.,e)); } solid*=see;
 c=mix(mix(g,ink,v),c,solid);
 float lit=.42+.58*pow(abs(dot(n,normalize(vec2(-.55,.83)))),1.5); float str=lit*(.62+.38*uHover)+pulse+.35*uGlow; float rim=exp(-pow((e+.0022)/.0021,2.)); c=mix(c,vec3(1.),clamp(rim*str,0.,1.)*(1.-solid*.5));
 c+=tint*gl*.22*exp(e*46.)*(1.-solid*.6); o=vec4(c*a+tint*halo*(1.-a),a+dark*(1.-a))*uAlpha; }
"""#
static let HAND_FS = #"""
#version 300 es
precision highp float; in vec2 vP,vUv; out vec4 o; uniform vec2 uPt[21]; uniform vec2 uHalf; uniform float uS,uAlpha; uniform int uStyle;
float seg(vec2 p,vec2 a,vec2 b,float r,float s){ vec2 v=b-a; float h=clamp(dot(p-a,v)/max(dot(v,v),1e-8),0.,1.); return length(p-a-v*h)-mix(r,s,h); }
float smin(float a,float b,float k){ float h=max(k-abs(a-b),0.)/k; return min(a,b)-h*h*k*.25; }
void main(){ vec2 p=vP*uHalf; float s=uS; vec2 w[7]=vec2[7](uPt[0],uPt[1],uPt[2],uPt[5],uPt[9],uPt[13],uPt[17]);
 float d=dot(p-w[0],p-w[0]),g=1.; for(int i=0,j=6;i<7;j=i,i++){ vec2 e=w[j]-w[i],v=p-w[i]; vec2 b=v-e*clamp(dot(v,e)/max(dot(e,e),1e-8),0.,1.); d=min(d,dot(b,b)); bvec3 c=bvec3(p.y>=w[i].y,p.y<w[j].y,e.x*v.y>e.y*v.x); if(all(c)||all(not(c)))g*=-1.; }
 float palm=g*sqrt(d)-.105*s;
 vec2 mid=(uPt[5]+uPt[9]+uPt[13]+uPt[17])*.25,arm=normalize(uPt[0]-mid+1e-6); 
 palm=smin(palm,length(p-uPt[0]+arm*.06*s)-.215*s,.20*s);
 float all_=palm,inner=0.,bone=1e3,knot=1e3;
 if(uStyle==3){ bone=min(min(seg(p,uPt[0],uPt[1],0.,0.),seg(p,uPt[0],uPt[5],0.,0.)),min(seg(p,uPt[0],uPt[17],0.,0.),min(seg(p,uPt[5],uPt[9],0.,0.),min(seg(p,uPt[9],uPt[13],0.,0.),seg(p,uPt[13],uPt[17],0.,0.))))); for(int i=0;i<21;i++)knot=min(knot,length(p-uPt[i])); }
 for(int f=0;f<5;f++){ int b=1+f*4; float r=(f==0?.140:f==4?.098:.118)*s; vec2 A=uPt[b],B=uPt[b+1],C=uPt[b+2],D=uPt[b+3];
  float tip=min(seg(p,B,C,r*.97,r*.88),seg(p,C,D,r*.88,r*.74)); float x=smin(seg(p,A,B,r*1.12,r*.97),tip,.03*s);
  inner=max(inner,exp(-pow(tip/(.018*s),2.))*smoothstep(.12*s,.32*s,distance(p,B))*step(palm,-.03*s));
  if(uStyle==3)bone=min(bone,min(seg(p,A,B,0.,0.),min(seg(p,B,C,0.,0.),seg(p,C,D,0.,0.))));
  all_=min(all_,smin(palm,x,.10*s)); }
 float aa=fwidth(all_)+1e-6; float in_=1.-smoothstep(-aa,aa,all_); float rim=smoothstep(-.030*s,-.010*s,all_)*in_; float along=dot(p-uPt[0],arm);
 float fade=1.-smoothstep(-.02*s,.20*s,along); vec3 body=mix(vec3(.150,.128,.120),vec3(.225,.195,.182),smoothstep(-.26*s,0.,all_)); 
 float hl=max(rim*.78,inner*.28); float soft=exp(-max(all_,0.)/(.02*s))*.20*(1.-in_);
 vec3 c=mix(body,vec3(.80,.76,.73),hl); float al=max(in_*mix(.80,.92,hl),soft)*fade; if(in_<=.01)c=vec3(.80,.76,.73);
 if(uStyle==1){ float e=smoothstep(-.20*s,0.,all_); float shine=smoothstep(.55,1.,dot(normalize(p-mid+1e-5),vec2(-.55,.83)))*smoothstep(-.10*s,-.02*s,all_); c=vec3(.93,.96,1.); al=in_*clamp(.10+.26*e*e+.85*rim+.25*inner+.30*shine,0.,1.)*fade+exp(-max(all_,0.)/(.03*s))*.18*(1.-in_)*fade; }
 else if(uStyle==2){ float l=max(rim,inner*.55); c=vec3(1.); float dark=exp(-pow(all_/(.05*s),2.))*.35; al=max(l,dark)*fade; c=mix(vec3(0.),vec3(1.),l/max(al,1e-3)*fade); }
 else if(uStyle==3){ float f2=fwidth(bone)*1.2+1e-6; float a1=1.-smoothstep(.020*s,.020*s+f2,bone),a2=1.-smoothstep(.052*s,.052*s+f2,knot),k=max(a1,a2); float sh=max(1.-smoothstep(.0,.055*s,bone-.02*s),1.-smoothstep(.0,.055*s,knot-.052*s))*.45; c=vec3(mix(.86,1.,a2)*k/max(max(k,sh),1e-3)); al=max(k*.96,sh); }
 else if(uStyle==4){ float h=sqrt(clamp(-all_/(.12*s),0.,1.)); c=mix(vec3(.50,.51,.54),vec3(.95,.95,.96),h)-inner*.22; al=in_*.97*fade; }
 o=vec4(c,al*uAlpha); }
"""#
/// The real room: each eye looks through the camera's picture as if it hung one metre away, turned to where the head was when it was taken. So the room stands still although the picture is a moment old.
static let SEE_FS = #"""
#version 300 es
precision highp float; in vec2 vP; out vec4 o; uniform sampler2D uTex; uniform mat3 uTurn; uniform vec4 uView; uniform vec3 uEye,uCam; uniform vec2 uTan; uniform float uFade;
void main(){ vec3 p=uTurn*(vec3(vP*uView.zw+uView.xy,-1.)+uEye)-uCam; vec2 q=p.xy/max(-p.z,1e-3)/uTan; vec2 k=smoothstep(vec2(0.),vec2(.09),1.-abs(q)); vec2 s=vec2(.5+q.x*.5,.5-q.y*.5);
 o=vec4(texture(uTex,clamp(s,.002,.998)).rgb*k.x*k.y*step(p.z,0.)*uFade,1.); }
"""#
static let COPY_FS = #"""
#version 300 es
precision highp float; in vec2 vP; out vec4 o; uniform sampler2D uTex; void main(){ o=vec4(texture(uTex,vP*.5+.5).rgb,1.); }
"""#
static let DOT_FS = #"""
#version 300 es
precision highp float; in vec2 vP,vUv; out vec4 o; uniform float uRing,uAlpha,uFill,uGrip,uWay;
void main(){ float r=length(vP),f=fwidth(r)*1.5+1e-4,disc=1.-smoothstep(1.-f,1.,r);
 if(uWay!=0.){ vec2 q=vec2(abs(vP.x),vP.y*uWay); float d=abs(q.x*.75+q.y-.25)-.17,g=fwidth(d)*1.5+1e-4; o=vec4(vec3(1.),(1.-smoothstep(-g,g,d))*(1.-smoothstep(.80,.86,q.x))*uAlpha); return; }
 if(uRing>.5){ o=vec4(vec3(1.),disc*smoothstep(.86-f,.86,r)*uAlpha); return; }
 float edge=smoothstep(.80-f,.80,r); float a=atan(vP.x,vP.y)/6.2832; a=a<0.?a+1.:a; float pie=step(a,uFill)*edge*step(.001,uFill);
 vec3 c=mix(vec3(.60+.32*uGrip)+.10*vP.y,vec3(.07),edge); c=mix(c,vec3(1.),pie); o=vec4(c,disc*mix(.62+.3*uGrip,.88,edge)*uAlpha); }
"""#
static let FULL_VS = #"""
#version 300 es
out vec2 vP; void main(){ vec2 p=vec2(float(gl_VertexID&1)*4.-1.,float(gl_VertexID>>1)*4.-1.); vP=p; gl_Position=vec4(p,0.,1.); }
"""#
static let LENS_FS = #"""
#version 300 es
precision highp float; out vec4 o; uniform sampler2D uTex; uniform vec2 uMid,uScale,uK; uniform vec4 uView; uniform vec3 uTone;
void main(){ vec2 p=(gl_FragCoord.xy-uMid)*uScale; float r=dot(p,p); vec2 q=(p*(1.+uK.x*r+uK.y*r*r)-uView.xy)/uView.zw; vec2 f=fwidth(q)*1.5,e=smoothstep(vec2(0.),f,1.-abs(q)); float m=e.x*e.y;
 o=vec4(m>0.?texture(uTex,q*.5+.5).rgb*m*uTone:vec3(0.),1.); }
"""#
}
