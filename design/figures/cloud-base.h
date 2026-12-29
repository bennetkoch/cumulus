// Cumulus · original relief renderer for four cloud families. Coordinates in a 100 × 100 box.
#include <array>
#include <algorithm>
#include <vector>
#include <fstream>
#include <cmath>
#include <string>
#include <iostream>
#include <cstdint>
using namespace std;
struct Bulge {double x,y,w,h,z,d;};
struct Col{double r,g,b;Col operator+(const Col &a)const{return{r+a.r,g+a.g,b+a.b};}Col operator*(double a)const{return{r*a,g*a,b*a};}};
struct Pixel{uint8_t r,g,b,a;};
inline double sat(double t){return clamp(t,0.,1.);}
inline double smooth(double a,double b,double t){t=sat((t-a)/(b-a));return t*t*(3-2*t);}
inline double mix(double a,double b,double t){return a*(1-t)+b*t;}
inline Col blend(Col a,Col b,double t){return a*(1-sat(t))+b*sat(t);}
inline double hash2(int x,int y){
 uint32_t a=uint32_t(x)*0x3fc3e35b+uint32_t(y)*0x9e3779b1;
 a^=a>>16;a*=0x7feb352du;a^=a>>15;a*=0x846ca68bu;a^=a>>16;
 return 2.*double(a)/4294967295.-1;
}
inline double noise(double x,double y){
 int i=floor(x),j=floor(y);double a=smooth(i,i+1,x),b=smooth(j,j+1,y);
 return mix(mix(hash2(i,j),hash2(i+1,j),a),mix(hash2(i,j+1),hash2(i+1,j+1),a),b);
}
inline double fBm(double x,double y,int n){
 double sum=0,a=0.63;
 for(int i=0;i<n;i++){sum+=a*noise(x,y);double xx=x*1.77+y*1.12+16.1; y=y*1.77-x*1.12+31.72;x=xx;a*=.50;}
 return sum;
}
inline double join(double a,double b,double w){double t=max(w-abs(a-b),0.)/w;return max(a,b)+t*t*w*.25;}
