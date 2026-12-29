// Hand-drawn stroke paths in cap-height units, lit as clusters of cumulus.
#include "cloud-base.h"
#include <iomanip>
struct Point {
 double x=0,y=0;
 Point operator+(Point p) const {return {x+p.x,y+p.y};}
 Point operator*(double f) const {return {x*f,y*f};}
 Point operator-(Point p) const {return {x-p.x,y-p.y};}
 double length() const {return hypot(x,y);}
};
struct Puff {Point p; double r,z; };
struct Stem {
 Point pen; double r=8.9, left=0, gap=0; int index=0;
 vector<Puff> base, clouds;
 inline double rand(){return hash2(++index,174);}
 void sample(Point p,Point t,bool end=false) {
  t=t*(1/max(0.001,t.length()));
  Point normal={-t.y,t.x};
  base.push_back({p,r*.84,0});
  if (gap<=0 || end) {
   double k=r/9;
   double rad=(7.9+1.25*rand())*k;
   Point c=p+normal*(rand()*1.65*k);
   clouds.push_back({c,rad,(.8+rand()*1.6)*k});
   for(int dir : {-1,1}){
    double sr=(4.7+1.55*rand())*k;
    Point sm=p+normal*((8.75*k-sr+1.25*rand()*k)*dir)+t*(3.25*rand()*k);
    clouds.push_back({sm,sr,(.95+rand()*1.75)*k});
    Point d=sm+normal*(sr*.50*dir)+t*(sr*.64*rand());
    clouds.push_back({d,(2.35+.9*rand())*k,(1.1+rand())*k});
   }
   gap=(8.7+rand()*2.7)*k;
  }
 }
 void move(double x,double y,double radius=8.9){r=radius;pen={x,y};gap=0;}
 void curve(double ax,double ay,double bx,double by,double cx,double cy){
  Point p=pen,a={ax,ay},b={bx,by},c={cx,cy};
  int n=max(1,int(((a-p).length()+(b-a).length()+(c-b).length())*1.4));
  for(int i=0;i<=n;i++){
   double t=double(i)/n,u=1-t;
   Point f=p*(u*u*u)+a*(3*u*u*t)+b*(3*u*t*t)+c*(t*t*t);
   Point d=(a-p)*(u*u)+(b-a)*(2*u*t)+(c-b)*(t*t);
   gap-=(pen-f).length(); sample(f,d); pen=f;
  }
 }
 void line(double x,double y){auto a=pen*.667+Point{x,y}*.333,b=pen*.333+Point{x,y}*.667;curve(a.x,a.y,b.x,b.y,x,y);}
 void end(){sample(pen,{1,0},true);}
 void dot(double x,double y,double r){move(x,y,r);end();}
 void oval(double x,double y,double w,double h,double d){
  double a=w*.552285,b=h*.552285;
  move(x,y-h,d);curve(x+a,y-h,x+w,y-b,x+w,y);curve(x+w,y+b,x+a,y+h,x,y+h);
  curve(x-a,y+h,x-w,y+b,x-w,y);curve(x-w,y-b,x-a,y-h,x,y-h);
 }
 int draw(int id){
  index=1327+id*186;
  switch(id){
   case 0: oval(50,50,24,40,9.6);return 77;
   case 1: move(34,26);line(54,11);line(54,89);end();return 54;
   case 2: move(27,29);curve(30,5,71,1,72,29);curve(73,42,64,49,50,64);line(26,89);line(74,89);end();return 77;
   case 3: move(28,26);curve(35,2,72,5,72,28);curve(72,40,62,49,47,49);curve(64,49,75,56,75,69);curve(75,96,33,98,25,75);end();return 77;
   case 4: move(65,89,8.5);line(65,11);line(59,11);line(21,67);line(79,67);end();return 82;
   case 5: move(71,11);line(32,11);line(28,46);curve(44,33,74,39,74,65);curve(74,95,34,98,25,77);end();return 77;
   case 6: move(70,22);curve(60,3,25,4,25,55);curve(25,73,31,90,50,90);curve(82,90,83,41,51,41);curve(39,41,30,48,26,59);end();return 77;
   case 7: move(26,11);line(74,11);curve(60,34,45,57,37,89);end();return 72;
   case 8: oval(50,29,21,19.3,8.5);oval(50,69,24.5,21.5,8.7);return 78;
   case 9: move(29,77);curve(39,97,75,97,75,45);curve(75,27,68,10,50,10);curve(18,10,17,59,49,59);curve(61,59,70,52,74,41);end();return 77;
   case 10: move(76,17,8);curve(53,-1,33,15,33,49);curve(33,83,53,102,77,83);end();
    move(20,39,5.6);line(62,39);end();move(20,60,5.6);line(60,60);end();return 78;
   case 11: dot(50,89,10.5);return 34;
   case 12: dot(50,86,10); move(52,89,6.1);curve(52,96,49,103,43,108);end();return 36;
   case 13: move(27,54,8.1);line(73,54);end();return 72;
   case 14: move(27,54,8.1);line(73,54);end();move(50,31,8.1);line(50,77);end();return 72;
   case 15: move(22,88,6.3);line(78,12);end(); oval(26,28,12,17,6.5);oval(74,72,12,17,6.5);return 95;
   case 16: move(73,30,7.8);curve(68,7,27,11,27,31);curve(27,52,74,46,74,68);curve(74,90,32,93,26,70);end();
    move(50,6,4.7);line(50,94);end();return 77;
   case 17: move(74,26,8.7);curve(73,6,33,1,35,30);curve(36,58,45,75,24,89);line(76,89);end();move(22,53,6);line(57,53);end();return 78;
   case 18: move(23,11,8.2);line(50,50);line(77,11);end(); move(50,50,8);line(50,89);end();
    move(24,49,5.5);line(76,49);end();move(24,68,5.5);line(76,68);end();return 82;
   case 19: move(33,92,7);line(67,8);end();return 59;
  }
  return 0;
 }
};
const int S=3,W=100*S,H=128*S;
struct Relief {
 double h,d;
};
struct Field{
 vector<Puff> a[16][16],b[16][16];int id;
 void add(Puff q,bool body){
   for(int y=max(0,int((q.p.y+10-q.r-6)/8));y<=min(15,int((q.p.y+10+q.r+6)/8));y++)
    for(int x=max(0,int((q.p.x-q.r-6)/8));x<=min(15,int((q.p.x+q.r+6)/8));x++)
      (body?a[y][x]:b[y][x]).push_back(q);
 }
 Field(const Stem &s,int i):id(i){
  for(auto q:s.base)add(q,true);
  for(auto q:s.clouds)add(q,false);
 }
 Relief at(double x,double y) const{
  int i=clamp(int(x/8),0,15),j=clamp(int((y+10)/8),0,15);
  if(a[j][i].empty()&&b[j][i].empty())return {-20,-20};
  double u=x+id*175,v=y;
  Point c={x+1.13*fBm(u*.21,v*.21,4), y+1.13*fBm(u*.19+18,v*.25,4)};
  double d=-32,h=-32;
  auto puff=[&](const Puff&q,bool body){
   auto p=c-q.p;
   double l=p.x*p.x+p.y*p.y;
   if(l>(q.r+5)*(q.r+5))return;
   double dist=q.r-sqrt(l);
   double height=q.z+sqrt(max(0.,q.r*q.r-l));
   if(dist<0) height+=dist*2;
   if(body){d=max(d,dist);h=max(h,height*.83);}
   else{d=join(d,dist,.65);h=join(h,height,1.43);}
  };
  for(auto &q:a[j][i])puff(q,true);
  for(auto &q:b[j][i])puff(q,false);
  h+=1.1*fBm(u*.23,v*.25+2,4)+.24*fBm(u*.87,v*.87,3);
  return {h,d};
 }
};
static Relief r[H][W];
static Pixel rgba[H][W];
int main(int argc,char**argv){
 if(argc<2 || argc>3)return 2;
 const bool small=argc>2;
 for(int id=0;id<20;id++) {
  Stem pen;
  int advance=pen.draw(id);
  // Optical weight. Open the counters as the stems grow, with thinner currency bars.
  const int space[20]={9,6,8,9,9,9,10,9,10,10,10,4,4,7,7,4,9,10,9,5};
  advance+=space[id];
  for(auto cluster:{&pen.base,&pen.clouds})for(auto &q:*cluster){
    double fat=id==15?1.10:(id==11||id==12)?1.18:id==8?1.25:id==10||id==18?1.21:1.30;
    q.r*=fat;
    q.z*=1.16;
    if(id<=10 || (id>=16 && id<=18)){
      q.p.x=50+(q.p.x-50)*(id==1?1.02:1.058);
      q.p.y=50+(q.p.y-50)*.961;
    }
  }
  Field field(pen,id);
  cout<<id<<"\t"<<advance<<"\n";
  for(int j=0;j<H;j++)for(int i=0;i<W;i++) r[j][i]=field.at((i+.5)/S,(j+.5)/S-10);
  for(int j=0;j<H;j++)for(int i=0;i<W;i++){
    double x=(i+.5)/S,y=(j+.5)/S-10;
    auto near=[&](int u,int v){return r[clamp(j+v,0,H-1)][clamp(i+u,0,W-1)];};
    auto [height,d]=near(0,0);
    double a=smooth(-.42,.44,d);
    // Keep the light on the cloud itself. Outside the silhouette the cast
    // shadow is short and diffuse, even on pale, warm backgrounds.
    double sh=(small ? .145 : .115)*smooth(-4.7,2.7,near(0,-S).d);
    if(a+sh==0){rgba[j][i]={0,0,0,0};continue;}
    auto gradient=[&](int dx,int dy){return (near(dx,dy).h-near(-dx,-dy).h)*S/(2.*(abs(dx)+abs(dy)));};
    double dx=.60*gradient(3,0)+.32*gradient(6,0)+.08*gradient(1,0);
    double dy=.60*gradient(0,3)+.32*gradient(0,6)+.08*gradient(0,1);
    double light=(.44*dx+.84*dy+.34)/sqrt(1.+dx*dx+dy*dy);
    double occl=0.;
    for(int n:{5,11,18,29}) occl+=max(0.,near(-n/2,-n).h-height-.12*n)/16.;
    double lum=small ? .346+.59*light+.21*(height/9.-.5)+.15*(.55-y/100)-.28*occl : .385+.55*light+.21*(height/9.-.5)+.15*(.55-y/100)-.28*occl;
    double edge=small ? smooth(-.25,3.9,d) : smooth(-.5,3.0,d);
    lum=small ? lum*(.52+.48*edge)-.046*(1.-edge) : lum*(.63+.37*edge)-.022*(1.-edge);
    Col low={93,111,135}, middle={177,194,213},shine={246,250,255},sun={255,252,241};
    if(small){low={83,101,126};middle={165,182,202};}
    Col col=blend(low,middle,smooth(-.2,.35,lum));
    col=small ? blend(col,shine,smooth(.31,.8,lum)) : blend(col,shine,smooth(.28,.8,lum));
    col=blend(col,sun,smooth(.80,1.,lum));
    double alpha=a+(1-a)*sh;
    col=blend({100,130,158},col,a/alpha);
    rgba[j][i]={uint8_t(col.r),uint8_t(col.g),uint8_t(col.b),uint8_t(255*alpha)};
  }
  ofstream out(string(argv[1])+"/"+to_string(id)+".rgba",ios::binary);out.write((char*)rgba,sizeof rgba);
 }
 return 0;
}
