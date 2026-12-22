#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# n64_memtime.py KIND OUT: the measurement loop of nemu64-test (src/tests/timing/mod.rs, 4e5d72c) around one body, as hex words
import sys
R = dict(zero=0,at=1,v0=2,v1=3,a0=4,a1=5,a2=6,a3=7,t0=8,t1=9,t2=10,t3=11,t4=12,t5=13,t6=14,t7=15,s0=16,s1=17,s2=18,
         s3=19,s4=20,s5=21,s6=22,s7=23,t8=24,t9=25,k0=26,k1=27,gp=28,sp=29,fp=30,ra=31)
def i(op,rs,rt,imm): return (op<<26)|(R[rs]<<21)|(R[rt]<<16)|(imm&0xffff)
def r(fn,rs,rt,rd,sa=0): return (R[rs]<<21)|(R[rt]<<16)|(R[rd]<<11)|(sa<<6)|fn
NOP=0
lui=lambda t,v:i(15,'zero',t,v); ori=lambda t,s,v:i(13,s,t,v); addiu=lambda t,s,v:i(9,s,t,v); andi=lambda t,s,v:i(12,s,t,v)
lw=lambda t,o,b:i(35,b,t,o); sw=lambda t,o,b:i(43,b,t,o); ld=lambda t,o,b:i(55,b,t,o); sd=lambda t,o,b:i(63,b,t,o)
lbu=lambda t,o,b:i(36,b,t,o)
beq=lambda a,b,o:i(4,a,b,o); bne=lambda a,b,o:i(5,a,b,o)
mv=lambda d,s:r(0x25,s,'zero',d); jr=lambda s:r(8,s,'zero','zero'); jalr=lambda d,s:r(9,s,'zero',d)
sub=lambda d,a,b:r(0x22,a,b,d); addu=lambda d,a,b:r(0x21,a,b,d); orr=lambda d,a,b:r(0x25,a,b,d)
mfc0=lambda t,c:(16<<26)|(R[t]<<16)|(c<<11); mtc0=lambda t,c:(16<<26)|(4<<21)|(R[t]<<16)|(c<<11)
cache=lambda op,o,b:(47<<26)|(R[b]<<21)|(op<<16)|(o&0xffff)
def la(t,a): return [lui(t,a>>16), ori(t,t,a&0xffff)]

def loop(pre):
    c=[sw('ra',64,'v1')]; l1=len(c)
    c+=[mv('k0','s2'),mv('a2','v0'),mv('a3','v1'),mv('t0','a0'),mv('t1','a1')]
    if pre: c+=[ld('s3',72,'v1'),jalr('ra','s3'),NOP,NOP]
    c+=[mfc0('s3',9),NOP,NOP,mtc0('s3',9),NOP,ori('s3','zero',2)]
    b=len(c); c+=[0,NOP,NOP]; c[b]=beq('s6','s3',len(c)-b-1)
    c+=[mfc0('s3',9),jalr('ra','t9'),NOP,mfc0('s5',9),ori('s1','zero',1)]
    b=len(c); c+=[0,NOP,mv('s5','k1')]; c[b]=bne('s1','s2',len(c)-b-1)
    c+=[mv('s7','t8'),sub('t8','s5','s3'),addiu('s6','s6',-1),ori('s3','zero',70)]
    c+=[bne('s3','zero',-1),addiu('s3','s3',-1)]
    c+=[bne('s6','zero',l1-len(c)-1),NOP,lw('ra',64,'v1'),jr('ra'),NOP]
    return c

TGT=0x20000                                  # the measured address, physical
BUF=0x24000                                  # 16k aligned callee buffer of the call test
def kind(k):
    c,u=0x80000000|TGT,0xA0000000|TGT
    P={'dfill': (la('t2',c)+[lw('zero',8192,'t2')], [lw('zero',0,'t2')]),
       'uncw':  (la('t2',u), [lw('zero',0,'t2')]),
       'uncd':  (la('t2',u), [ld('zero',0,'t2')]),
       'uncb':  (la('t2',u), [lbu('zero',0,'t2')]),
       'hit':   (la('t2',c)+[lw('zero',0,'t2')], [lw('zero',0,'t2')]),
       'dirty': (la('t2',c)+[sw('t2',8192,'t2')], [lw('zero',0,'t2')]),
       'uncw4': (la('t2',u), [lw('zero',4*n,'t2') for n in range(4)]),
       'sw1':   (la('t2',u), [sw('zero',0,'t2')]),
       'sw4':   (la('t2',u), [sw('zero',4*n,'t2') for n in range(4)]),
       'sw8':   (la('t2',u), [sw('zero',4*n,'t2') for n in range(8)]),
       'swlw':  (la('t2',u), [sw('zero',0,'t2'),lw('zero',4,'t2')])}
    if k in P: return P[k]
    inv=cache(0,0,'t2') if k=='icold' else NOP
    return ([addiu('t4','t9',0x2000),andi('t4','t4',0x3FE0),lui('t2',(0x80000000|BUF)>>16),ori('t2','t2',BUF&0xffff),
             orr('t2','t2','t4'),inv,NOP,NOP],[jalr('t3','t2'),NOP])
def program(k):
    m=[NOP]*(0x40000//4); org=0x1000
    def put(a,ws):
        for n,w in enumerate(ws): m[a//4+n]=w
    pre,body=kind(k); L=loop(True); prog=0x2400; bod=prog+4*len(L); pr=bod+4*(len(body)+2)
    put(prog, L+body+[jr('ra'),NOP]+pre+[jr('ra'),NOP])
    DM=0x30140
    put(DM+72, [0xffffffff,0x80000000|pr]); put(DM,[0xffffffff,0x80000000|DM])
    main=la('v1',0x80000000|DM)+la('a1',0xA0000000|DM)+la('fp',0xA0000000|0x3FF00)+la('t9',0x80000000|bod)
    main+=[ori('v0','zero',0),ori('a0','zero',0),ori('s2','zero',0),ori('gp','zero',0)]
    top=len(main)
    main+=[addiu('gp','gp',5),andi('gp','gp',31),mv('s4','gp'),bne('s4','zero',-1),addiu('s4','s4',-1)]  # vary the phase
    main+=la('t2',0x80000000|prog)+[ori('s6','zero',3),jalr('ra','t2'),NOP,addu('at','t8','s7'),addiu('at','at',-5)]
    main+=[NOP]*3+[sw('at',0,'fp')]
    main+=[beq('zero','zero',top-len(main)-1),NOP]
    put(org,main)
    for a in range(BUF,BUF+0x4000,32): put(a,[jr('t3'),NOP])
    return m
if __name__=='__main__':
    m=program(sys.argv[1])
    open(sys.argv[2],'w').write(''.join('%08X\n'%w for w in m[0x1000//4:]))
