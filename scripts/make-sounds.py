"""Makes the two chimes in kit/. Usage: python scripts/make-sounds.py kit

Kalimba-style tones: "done" rises and settles, "needs you" is a double tap that stays open.
"""
import math,array,wave,sys,os
R=44100
def render(notes,length):
    b=[0.0]*int(R*length)
    for t0,f,v,dec in notes:
        s=int(t0*R)
        for i in range(len(b)-s):
            t=i/R; a=min(1,t/0.004)
            x=math.sin(2*math.pi*f*t)*math.exp(-t/dec)
            x+=0.22*math.sin(2*math.pi*2*f*t)*math.exp(-t/(dec*.45))
            x+=0.16*math.sin(2*math.pi*5.42*f*t)*math.exp(-t/.035)   # tine "tick"
            b[s+i]+=v*a*x
    for d,g in ((.083,.20),(.131,.13),(.197,.08)):                    # small-room echo
        n=int(d*R)
        for i in range(len(b)-1,n-1,-1): b[i]+=g*b[i-n]
    fade=int(.12*R)
    for i in range(fade): b[-1-i]*=i/fade
    return b
def save(p,b,peak):
    m=max(map(abs,b)); q=array.array('h',[int(x/m*peak*32767) for x in b])
    w=wave.open(p,'wb'); w.setparams((1,2,R,0,'NONE','')); w.writeframes(q.tobytes()); w.close()
    rms=math.sqrt(sum(x*x for x in q)/len(q))/32767
    print(os.path.basename(p),'%.2fs peak=%.2f rms=%.3f maxstep=%.3f end=%d'%(len(q)/R,max(map(abs,q))/32767,rms,max(abs(q[i]-q[i-1]) for i in range(1,len(q)))/32767,q[-1]))
D,A,Fs,E,B=587.33,880.0,739.99,659.26,987.77
save(sys.argv[1]+'/sound-done.wav', render([(0,D,.8,.30),(.11,Fs,.8,.32),(.22,A,.9,.34),(.40,D*2,.65,.42)],1.5),.60)
save(sys.argv[1]+'/sound-needs-you.wav', render([(0,A,.9,.16),(.15,A,.7,.16),(.34,E*2,1,.34),(.62,A,.6,.16),(.76,E*2,.9,.38)],1.6),.72)
