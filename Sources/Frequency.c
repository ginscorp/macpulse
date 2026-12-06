// Read-only Apple M1 frequency estimate from IOReport state residency.
// IOReport is undocumented: every symbol and table is validated at runtime.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <sys/sysctl.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdio.h>

typedef CFMutableDictionaryRef (*CopyGroup)(CFStringRef,CFStringRef,uint64_t,uint64_t,uint64_t);
typedef CFTypeRef (*Subscribe)(void*,CFMutableDictionaryRef,CFMutableDictionaryRef*,uint64_t,CFTypeRef);
typedef CFDictionaryRef (*Sample)(CFTypeRef,CFMutableDictionaryRef,CFTypeRef);
typedef CFDictionaryRef (*Delta)(CFDictionaryRef,CFDictionaryRef,CFTypeRef);
typedef CFStringRef (*ChannelName)(CFDictionaryRef);
typedef int32_t (*StateCount)(CFDictionaryRef);
typedef CFStringRef (*StateName)(CFDictionaryRef,int32_t);
typedef int64_t (*Residency)(CFDictionaryRef,int32_t);
typedef struct { double efficiencyMHz,performanceMHz,gpuMHz; } MPFrequencyResult;
typedef struct {
 void *library; CopyGroup group; Subscribe subscribe; Sample sample; Delta delta;
 ChannelName channelName; StateCount stateCount; StateName stateName; Residency residency;
 CFMutableDictionaryRef channels,gpuChannels; CFTypeRef subscription,gpuSubscription; CFDictionaryRef previous,gpuPrevious;
 double efficiency[5],performance[15],gpu[6]; int gpuTableValid;
} MPFrequencyProbe;

// Mean over active-state time. -1 denotes missing, never a fabricated zero.
double MPWeightedFrequency(const double *values,const int64_t *times,int32_t count){
 if(!values||!times||count<1||count>64)return -1;
 double weighted=0,total=0;
 for(int32_t i=0;i<count;i++){
  if(!isfinite(values[i])||values[i]<100||values[i]>6000||times[i]<0)return -1;
  weighted+=values[i]*(double)times[i];total+=(double)times[i];
 }
 return total>0 ? weighted/total : -1;
}
int MPFrequencySupportedModel(const char *brand){return brand && strcmp(brand,"Apple M1")==0;}
static int table(io_registry_entry_t entry,CFStringRef key,double *out,int expected){
 CFTypeRef prop=IORegistryEntryCreateCFProperty(entry,key,kCFAllocatorDefault,0);
 if(!prop)return 0;
 int ok=0;
 if(CFGetTypeID(prop)==CFDataGetTypeID()){
  CFDataRef d=(CFDataRef)prop;CFIndex n=CFDataGetLength(d);
  if(n==expected*8){const UInt8 *p=CFDataGetBytePtr(d);ok=1;
   for(int i=0;i<expected;i++){uint32_t hz=0;memcpy(&hz,p+i*8,4);out[i]=(double)hz/1000000.0;
    if(out[i]<100||out[i]>6000||(i>0&&out[i]<out[i-1]))ok=0;
   }
  }
 }
 CFRelease(prop);return ok;
}
int MPGPUFrequencyTable(const uint8_t *bytes,size_t length,double *out){
 if(!bytes||!out||length!=7*8)return 0;
 uint32_t first=1;memcpy(&first,bytes,4);if(first!=0)return 0;
 for(int i=0;i<6;i++){
  uint32_t hz=0;memcpy(&hz,bytes+(i+1)*8,4);out[i]=(double)hz/1000000.0;
  if(out[i]<100||out[i]>2000||(i>0&&out[i]<out[i-1]))return 0;
 }
 return 1;
}
static int gpuTable(io_registry_entry_t entry,double *out){
 CFTypeRef prop=IORegistryEntryCreateCFProperty(entry,CFSTR("voltage-states9"),kCFAllocatorDefault,0);
 if(!prop)return 0;
 int valid=CFGetTypeID(prop)==CFDataGetTypeID() && MPGPUFrequencyTable(CFDataGetBytePtr((CFDataRef)prop),(size_t)CFDataGetLength((CFDataRef)prop),out);
 CFRelease(prop);return valid;
}
void MPFrequencyDestroy(void *opaque){
 MPFrequencyProbe *p=opaque;if(!p)return;
 if(p->previous)CFRelease(p->previous);if(p->subscription)CFRelease(p->subscription);if(p->channels)CFRelease(p->channels);
 if(p->gpuPrevious)CFRelease(p->gpuPrevious);if(p->gpuSubscription)CFRelease(p->gpuSubscription);if(p->gpuChannels)CFRelease(p->gpuChannels);
 if(p->library)dlclose(p->library);free(p);
}
void *MPFrequencyCreate(void){
 char brand[128]={0};size_t n=sizeof(brand);
 if(sysctlbyname("machdep.cpu.brand_string",brand,&n,NULL,0)!=0||!MPFrequencySupportedModel(brand))return NULL;
 io_service_t entry=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceNameMatching("pmgr"));if(!entry)return NULL;
 MPFrequencyProbe *p=calloc(1,sizeof(*p));if(!p){IOObjectRelease(entry);return NULL;}
 int valid=table(entry,CFSTR("voltage-states1-sram"),p->efficiency,5)&&table(entry,CFSTR("voltage-states5-sram"),p->performance,15);
 p->gpuTableValid=gpuTable(entry,p->gpu);
 IOObjectRelease(entry);if(!valid){MPFrequencyDestroy(p);return NULL;}
 p->library=dlopen("/usr/lib/libIOReport.dylib",RTLD_LAZY|RTLD_LOCAL);if(!p->library){MPFrequencyDestroy(p);return NULL;}
 #define GET(field,name) p->field=(__typeof__(p->field))dlsym(p->library,name);if(!p->field){MPFrequencyDestroy(p);return NULL;}
 GET(group,"IOReportCopyChannelsInGroup");GET(subscribe,"IOReportCreateSubscription");GET(sample,"IOReportCreateSamples");GET(delta,"IOReportCreateSamplesDelta");
 GET(channelName,"IOReportChannelGetChannelName");GET(stateCount,"IOReportStateGetCount");GET(stateName,"IOReportStateGetNameForIndex");GET(residency,"IOReportStateGetResidency");
 #undef GET
 p->channels=p->group(CFSTR("CPU Stats"),CFSTR("CPU Complex Performance States"),0,0,0);if(!p->channels){MPFrequencyDestroy(p);return NULL;}
 CFMutableDictionaryRef subchannels=NULL;p->subscription=p->subscribe(NULL,p->channels,&subchannels,0,NULL);if(subchannels)CFRelease(subchannels);
 if(!p->subscription){MPFrequencyDestroy(p);return NULL;}
 if(p->gpuTableValid){
  p->gpuChannels=p->group(CFSTR("GPU Stats"),CFSTR("GPU Performance States"),0,0,0);
  if(p->gpuChannels){CFMutableDictionaryRef child=NULL;p->gpuSubscription=p->subscribe(NULL,p->gpuChannels,&child,0,NULL);if(child)CFRelease(child);}
 }
 return p;
}
double MPGPUFrequency(const double *frequencies,const int64_t *times,int32_t count){
 if(!frequencies||!times||count!=15)return -1;
 for(int i=0;i<count;i++)if(times[i]<0||(i>=6&&times[i]!=0))return -1;
 return MPWeightedFrequency(frequencies,times,6);
}
static double gpuValue(MPFrequencyProbe *p,CFDictionaryRef row){
 int count=p->stateCount(row);if(count!=16)return -1;
 CFStringRef off=p->stateName(row,0);if(!off||!CFEqual(off,CFSTR("OFF")))return -1;
 int64_t times[15]={0};
 for(int i=1;i<count;i++){
  char expected[8];snprintf(expected,sizeof(expected),"P%d",i);
  char actual[16]={0};CFStringRef name=p->stateName(row,i);
  if(!name||!CFStringGetCString(name,actual,sizeof(actual),kCFStringEncodingUTF8)||strcmp(actual,expected)!=0)return -1;
  int64_t ticks=p->residency(row,i);if(ticks<0)return -1;
  times[i-1]=ticks;
 }
 return MPGPUFrequency(p->gpu,times,15);
}
static double gpuSample(MPFrequencyProbe *p){
 if(!p->gpuSubscription||!p->gpuChannels)return -1;
 CFDictionaryRef current=p->sample(p->gpuSubscription,p->gpuChannels,NULL);if(!current)return -1;
 if(!p->gpuPrevious){p->gpuPrevious=current;return -1;}
 CFDictionaryRef delta=p->delta(p->gpuPrevious,current,NULL);CFRelease(p->gpuPrevious);p->gpuPrevious=current;if(!delta)return -1;
 double result=-1;CFArrayRef rows=CFDictionaryGetValue(delta,CFSTR("IOReportChannels"));
 if(rows&&CFGetTypeID(rows)==CFArrayGetTypeID()){
  CFIndex count=CFArrayGetCount(rows);if(count>64)count=64;
  for(CFIndex i=0;i<count;i++){
   CFDictionaryRef row=CFArrayGetValueAtIndex(rows,i);if(!row||CFGetTypeID(row)!=CFDictionaryGetTypeID())continue;
   CFStringRef name=p->channelName(row);if(name&&CFEqual(name,CFSTR("GPUPH"))){result=gpuValue(p,row);break;}
  }
 }
 CFRelease(delta);return result;
}
static double value(MPFrequencyProbe *p,CFDictionaryRef row,const double *frequencies,int expected){
 int count=p->stateCount(row);if(count<1||count>80)return -1;
 int64_t active[64];int found=0;
 for(int i=0;i<count;i++){
  CFStringRef name=p->stateName(row,i);if(!name)return -1;
  if(CFEqual(name,CFSTR("IDLE"))||CFEqual(name,CFSTR("DOWN"))||CFEqual(name,CFSTR("OFF")))continue;
  if(found>=expected)return -1;active[found++]=p->residency(row,i);
 }
 return found==expected ? MPWeightedFrequency(frequencies,active,found):-1;
}
int MPFrequencySample(void *opaque,MPFrequencyResult *result){
 MPFrequencyProbe *p=opaque;if(!p||!result)return 0;
 result->efficiencyMHz=-1;result->performanceMHz=-1;result->gpuMHz=gpuSample(p);
 CFDictionaryRef current=p->sample(p->subscription,p->channels,NULL);if(!current)return 0;
 if(!p->previous){p->previous=current;return 0;}
 CFDictionaryRef delta=p->delta(p->previous,current,NULL);CFRelease(p->previous);p->previous=current;if(!delta)return 0;
 CFArrayRef rows=CFDictionaryGetValue(delta,CFSTR("IOReportChannels"));
 if(rows&&CFGetTypeID(rows)==CFArrayGetTypeID()){
  CFIndex n=CFArrayGetCount(rows);if(n>64)n=64;
  for(CFIndex i=0;i<n;i++){
   CFDictionaryRef row=CFArrayGetValueAtIndex(rows,i);if(!row||CFGetTypeID(row)!=CFDictionaryGetTypeID())continue;
   CFStringRef name=p->channelName(row);if(!name)continue;
   if(CFEqual(name,CFSTR("ECPU")))result->efficiencyMHz=value(p,row,p->efficiency,5);
   else if(CFEqual(name,CFSTR("PCPU")))result->performanceMHz=value(p,row,p->performance,15);
  }
 }
 CFRelease(delta);return result->efficiencyMHz>=0||result->performanceMHz>=0||result->gpuMHz>=0;
}
