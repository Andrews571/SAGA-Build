typedef unsigned long u64; typedef long s64;
static long sc(long n,long a,long b,long c,long d,long e,long f){
  register long x8 __asm__("x8")=n, x0 __asm__("x0")=a, x1 __asm__("x1")=b, x2 __asm__("x2")=c, x3 __asm__("x3")=d, x4 __asm__("x4")=e, x5 __asm__("x5")=f;
  __asm__ volatile("svc 0":"+r"(x0):"r"(x8),"r"(x1),"r"(x2),"r"(x3),"r"(x4),"r"(x5):"memory"); return x0; }
void *memset(void*p,int c,u64 n){unsigned char*q=p;while(n--)*q++=c;return p;}
void *memcpy(void*d,const void*s,u64 n){unsigned char*a=d;const unsigned char*b=s;while(n--)*a++=*b++;return d;}
static u64 slen(const char*s){u64 n=0;while(s[n])n++;return n;}
static void out(const char*s){sc(64,1,(long)s,slen(s),0,0,0);}
static void num(long v){char b[24];int i=23;b[i]=0;if(!v)b[--i]='0';int neg=v<0;if(neg)v=-v;while(v){b[--i]='0'+v%10;v/=10;}if(neg)b[--i]='-';out(b+i);}
static void wfile(const char*path,const char*s){long fd=sc(56,-100,(long)path,1/*O_WRONLY*/,0,0,0);if(fd>=0){sc(64,fd,(long)s,slen(s),0,0,0);sc(57,fd,0,0,0,0,0);}}
static void mk(const char*p){sc(34,-100,(long)p,0755,0,0,0);}
static u64 rs=1234567890123456789UL;
static u64 rnd(void){rs^=rs<<13;rs^=rs>>7;rs^=rs<<17;return rs;}
static void nap(u64 ns){u64 ts[2]={ns/1000000000UL,ns%1000000000UL};sc(101,(long)ts,0,0,0,0,0);}
static long fork_(void){return sc(220,17/*SIGCHLD*/,0,0,0,0,0);}
static void utoa(long v,char*b){char t[24];int i=0;if(!v)t[i++]='0';while(v){t[i++]='0'+v%10;v/=10;}int j=0;while(i)b[j++]=t[--i];b[j]=0;}
static char cg[12][64]; static const char*G[]={"g1","g2","g3","g4"}; static const char*S[]={"a","b","c"};
static void join(int idx){char pid[24],path[96];utoa(sc(172,0,0,0,0,0,0),pid);int n=0;const char*pre="/sys/fs/cgroup/";for(;pre[n];n++)path[n]=pre[n];int k=0;while(cg[idx][k])path[n++]=cg[idx][k++];const char*suf="/cgroup.procs";for(k=0;suf[k];k++)path[n++]=suf[k];path[n]=0;wfile(path,pid);}
static long pids[512]; static int npids;
#ifndef SYSMODE
#define SYSMODE 2
#endif
static void sysctl(int v){ if(SYSMODE==0) v=0; if(SYSMODE==1) v=1; if(SYSMODE==3) return; wfile("/proc/sys/kernel/sched_delay_dequeue",v?"1":"0");}

/* ---- PI futex stress (-DPIFUTEX): CFS holders that sleep while holding a PI lock
 * inside throttled cgroups, plus SCHED_FIFO waiters that boost them. This is the
 * rt_mutex_setprio() path that dequeues a task that may be sitting *delayed*. ---- */
#ifdef PIFUTEX
static int futex_(int *u,int op,int val){return (int)sc(98,(long)u,op,val,0,0,0);}
static void pi_lock(int *l){int tid=(int)sc(178,0,0,0,0,0,0); if(__sync_val_compare_and_swap(l,0,tid)==0)return; int r=futex_(l,6/*LOCK_PI*/,0); static int once; if(r&&!once){once=1;out("[test] LOCK_PI ret=");num(r);out("\n");}}
static void pi_unlock(int *l){int tid=(int)sc(178,0,0,0,0,0,0); if(__sync_val_compare_and_swap(l,tid,0)==tid)return; futex_(l,7/*UNLOCK_PI*/,0);}
static void set_fifo(int prio){
#ifndef PIRT
  (void)prio; return; /* RT waiters can starve the CFS init on 4 vCPUs: opt-in with -DPIRT */
#endif
  int pr[2]={prio,0};long r=sc(119,0,1/*SCHED_FIFO*/,(long)pr,0,0,0); if(r){out("[test] setscheduler ret=");num(r);out("\n");}}
static void pi_start(void){
  int *L=(int*)sc(222,0,4096,3,0x21/*SHARED|ANON*/,-1,0); if((long)L<0&&(long)L>-4096){out("[test] mmap failed\n");return;}
  for(int i=0;i<12;i++){
    int *lk=&L[(i%4)*16];
    for(int k=0;k<2;k++){ long p=fork_(); if(!p){ join(i); rs^=sc(172,0,0,0,0,0,0)*2654435761UL;
        for(;;){ pi_lock(lk); nap(50000+rnd()%600000); pi_unlock(lk); nap(20000+rnd()%200000);} } pids[npids++]=p; }
    if(i<4){ long p=fork_(); if(!p){ set_fifo(10+i); rs^=sc(172,0,0,0,0,0,0)*40503UL;
        for(;;){ pi_lock(lk); nap(10000+rnd()%50000); pi_unlock(lk); nap(100000+rnd()%700000);} } pids[npids++]=p; }
  }
}
#endif

#ifdef PIBUSY
/* PIBUSY: starve a tiny quota on purpose so the PI holder is asleep (and DELAYED) inside a
 * throttled cfs_rq when an RT waiter boosts it -> rt_mutex_setprio() on a delayed task. */
static void pibusy_start(void){
  int *L=(int*)sc(222,0,4096,3,0x21,-1,0); if((long)L<0&&(long)L>-4096)return;
  wfile("/sys/fs/cgroup/g3/cpu.max","2000 100000");
  for(int i=0;i<12;i++){
    int *lk=&L[i*16];
    for(int k=0;k<2;k++){ long p=fork_(); if(!p){ join(i); rs^=sc(172,0,0,0,0,0,0)*2654435761UL;
        for(;;){ pi_lock(lk);
          for(volatile u64 x=0;x<(150000+rnd()%450000);x++){ }
          nap(200000+rnd()%800000); pi_unlock(lk); } } pids[npids++]=p; }
    { long p=fork_(); if(!p){ set_fifo(20+(i%5)); rs^=sc(172,0,0,0,0,0,0)*40503UL;
        for(;;){ nap(300000+rnd()%2500000); pi_lock(lk); pi_unlock(lk);} } pids[npids++]=p; }
  }
}
#endif
void _start_c(void){
  mk("/proc"); mk("/sys"); mk("/tmp");
  sc(40,(long)"none",(long)"/proc",(long)"proc",0,0,0);
  sc(40,(long)"none",(long)"/sys",(long)"sysfs",0,0,0);
  mk("/sys/fs/cgroup");
  sc(40,(long)"none",(long)"/sys/fs/cgroup",(long)"cgroup2",0,0,0);
  wfile("/sys/fs/cgroup/cgroup.subtree_control","+cpu");
  int idx=0;
  for(int g=0;g<4;g++){char p[64];int n=0;const char*pre="/sys/fs/cgroup/";for(;pre[n];n++)p[n]=pre[n];p[n++]='g';p[n++]='1'+g;p[n]=0;mk(p);
    char q[96];int m=0;for(;p[m];m++)q[m]=p[m];const char*sf="/cgroup.subtree_control";for(int k=0;sf[k];k++)q[m++]=sf[k];q[m]=0;wfile(q,"+cpu");
    for(int s=0;s<3;s++){char r[96];int o=0;for(;p[o];o++)r[o]=p[o];r[o++]='/';r[o++]='a'+s;r[o]=0;mk(r);
      int z=0;const char*pp="g";cg[idx][z++]=pp[0];cg[idx][z++]='1'+g;cg[idx][z++]='/';cg[idx][z++]='a'+s;cg[idx][z]=0;idx++;}}
  wfile("/sys/fs/cgroup/g1/cpu.weight","20"); wfile("/sys/fs/cgroup/g2/cpu.weight","500");
  #ifndef NOTHR
  wfile("/sys/fs/cgroup/g3/cpu.max","20000 100000");
#endif

  out("[test] dbg proc/self fd=");{long f=sc(56,-100,(long)"/proc/self/stat",0,0,0,0);num(f);}out(" sched_bore fd=");{long f=sc(56,-100,(long)"/proc/sys/kernel/sched_bore",0,0,0,0);num(f);}out(" osrelease fd=");{long f=sc(56,-100,(long)"/proc/sys/kernel/osrelease",0,0,0,0);num(f);}out("\n[test] cgroups ready, sysctl present=");
  long fd=sc(56,-100,(long)"/proc/sys/kernel/sched_delay_dequeue",0,0,0,0);num(fd>=0);out("\n");if(fd>=0)sc(57,fd,0,0,0,0,0);
  { char vb[4]={0,0,0,0}; long f2=sc(56,-100,(long)"/proc/sys/kernel/sched_delay_dequeue",0,0,0,0); if(f2>=0){ sc(63,f2,(long)vb,2,0,0,0); sc(57,f2,0,0,0,0,0);} out("[test] default sched_delay_dequeue="); out(vb); }
  sysctl(1);
  for(int i=0;i<12;i++){
    for(int k=0;k<4;k++){ long p=fork_(); if(!p){ join(i); rs^=sc(172,0,0,0,0,0,0)*2654435761UL; for(;;){ nap(100000+rnd()%4000000);} } pids[npids++]=p; }
    { long p=fork_(); if(!p){ join(i); for(volatile u64 x=0;;x++){ if((x&0xfffff)==0) nap(1000000);} } pids[npids++]=p; }
    { int pf[2],pb[2]; sc(59,(long)pf,0,0,0,0,0); sc(59,(long)pb,0,0,0,0,0);
      long p=fork_(); if(!p){ join(i); char c; for(;;){ if(sc(63,pf[0],(long)&c,1,0,0,0)<=0)break; sc(64,pb[1],(long)&c,1,0,0,0);} sc(93,0,0,0,0,0,0);} pids[npids++]=p;
      p=fork_(); if(!p){ join(i); char c='x'; for(;;){ sc(64,pf[1],(long)&c,1,0,0,0); if(sc(63,pb[0],(long)&c,1,0,0,0)<=0)break; } sc(93,0,0,0,0,0,0);} pids[npids++]=p; }
  }
#ifdef PIFUTEX
  pi_start();
#endif
#ifdef PIBUSY
  pibusy_start();
#endif
#ifndef NOMOVE
  { long p=fork_(); if(!p){ for(;;){ int a=rnd()%npids,b=rnd()%12;join(b); (void)a; 
        char pid[24],path[96];utoa(pids[a],pid);int n=0;const char*pre="/sys/fs/cgroup/";for(;pre[n];n++)path[n]=pre[n];int k=0;while(cg[b][k])path[n++]=cg[b][k++];const char*suf="/cgroup.procs";for(k=0;suf[k];k++)path[n++]=suf[k];path[n]=0;wfile(path,pid); nap(500000);} } }
#endif
#ifdef RCUSYNC
  /* ---- synchronize_rcu() stress (-DRCUSYNC): membarrier(GLOBAL) == synchronize_rcu() in 6.1.
   * 6 background loopers + 1 bench process that alternates rcutree.rcu_normal_wake_from_gp 0/1
   * every 4 s and prints calls/s for each setting. ---- */
  for(int i=0;i<6;i++){ long p=fork_(); if(!p){ for(;;) sc(283,1,0,0,0,0,0); } }
  { long p=fork_(); if(!p){
      for(int ph=0;ph<12;ph++){
        int v=ph&1; wfile("/sys/module/rcutree/parameters/rcu_normal_wake_from_gp",v?"1":"0");
        u64 ts0[2],ts1[2]; long n=0; sc(113,1,(long)ts0,0,0,0,0);
        do{ sc(283,1,0,0,0,0,0); n++; sc(113,1,(long)ts1,0,0,0,0);}while(ts1[0]-ts0[0]<4);
        out("[rcu] wake_from_gp="); num(v); out(" calls/4s="); num(n); out("\n");
      }
      out("[rcu] bench done\n"); for(;;) nap(1000000000UL);
  } }
#endif
  if(SYSMODE==2){ long p=fork_(); if(!p){ for(;;){ sysctl(1); nap(700000000); sysctl(0); nap(100000000);} } }
  for(int t=1;t<=90;t++){ nap(1000000000UL); out("[test] t=");num(t);out(" alive\n"); }
  out("DD_OK\n"); sc(142,0xfee1dead,672274793,0x4321fedc,0,0,0); for(;;);
}
__asm__(".global _start\n_start:\n bl _start_c\n");
