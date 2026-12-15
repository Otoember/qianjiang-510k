"""Original Qianjiang 510K score. Run from project root with numpy, scipy and ffmpeg."""
from pathlib import Path
import subprocess
import numpy as np
from scipy import signal
from scipy.io.wavfile import write

OUT = Path('assets/audio')
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(51019)
R = 32000
pi = np.pi
def time(d):
    return np.arange(round(R*d))/R
def noise(t, lo, hi):
    x = signal.sosfilt(signal.butter(2, (lo, hi), 'bandpass', fs=R, output='sos'),rng.standard_normal(len(t)))
    return x/(x.std()+1e-8)
def hz(n):
    return 440*2**((n-69)/12)
def tone(n, d, kind):
    t = time(d)
    f = hz(n)
    p = 2*pi*f*t
    a = lambda k: 1-np.exp(-k*t)
    end = np.clip((d-t)/min(.15,d*.4),0,1)
    if kind=='reed':
        q=p+.46*np.sin(32*t)*a(3)-2.2*a(48)
        y=np.sin(q)+.24*np.sin(2*q+.3)+.11*np.sin(3*q)+.044*np.sin(5*q)
        return (y+.065*noise(t,1550,5300))*a(27)*end*(.74+.13*np.sin(16*t))*np.exp(-t*.28)
    if kind=='silk':
        y=sum(np.sin(p*h*(1+detune)+h*.7)/h**1.45 for detune in (-.003,.003) for h in range(1,6))
        return .48*y*a(4)*np.sin(pi*t/d)**.55
    if kind=='bass':
        return (np.sin(p)+.34*np.sin(2*p)+.085*np.sin(3*p))*a(140)*end*np.exp(-2.6*t)
    if kind=='wood':
        return a(1000)*end*(np.sin(p)*np.exp(-15*t)+.31*np.sin(p*2.76)*np.exp(-42*t)+.19*noise(t,600,2700)*np.exp(-96*t))
    metallic=kind=='bell'
    y=np.zeros_like(t)
    for h,w in enumerate([1,.39,.21,.13,.045] if metallic else [1,.62,.13,.25,.18,.065,.12],1):
        q=p*h*(1+.00027*h*h)+.5*(1-np.exp(-50*t))
        y+=w*(np.sin(q)+.32*np.sin(q*1.0037))*np.exp(-t*(1.2+.7*h if metallic else 2.45+1.95*h))
    return (y+.22*noise(t,1100,6200)*np.exp(-75*t))*end*a(1100)
def drum(big=False):
    t=time(.49)
    return (np.sin(2*pi*((65 if big else 104)*t+3.2*(1-np.exp(-46*t))))*np.exp(-10*t)+.4*noise(t,190,1800)*np.exp(-52*t))*(1-np.exp(-850*t))
def hit(y,start,x,gain,pan=0):
    idx=round(start*R)%len(y)
    z=x[:,None]*np.sqrt([1-pan,1+pan])*gain
    n=min(len(y)-idx,len(x))
    y[idx:idx+n]+=z[:n]
    if n<len(x): y[:len(x)-n]+=z[n:]
def mix(y,level=.15,room=.12,loop=False):
    for k in range(2):
        t=time(1.55)
        ir=noise(t,190,6700)*np.exp(-4.6*t)*(t>.032)
        ir*=room/np.linalg.norm(ir)
        ir[int(R*(.219+.046*k))]+=room*.72
        wet=signal.oaconvolve(y[:,1-k],ir)
        y[:,k]+=wet[:len(y)]
        if loop: y[:len(ir)-1,k]+=wet[len(y):]
    y=signal.sosfilt(signal.butter(2,38,'highpass',fs=R,output='sos'),y,axis=0)
    y=np.tanh(y*level/(np.sqrt(np.mean(y*y))+1e-7))*.91
    if not loop:
        y[-500:]*=np.linspace(1,0,500)[:,None]
    return np.int16(np.clip(y,-1,1)*32766)
def render(name,y):
    write(OUT/(name+'.wav'),R,y)
def encode(name,y):
    subprocess.run(['ffmpeg','-loglevel','error','-y','-f','s16le','-ar',str(R),'-ac','2','-i','-','-c:a','libmp3lame','-b:a','128k',str(OUT/(name+'.mp3'))],input=y.tobytes(),check=True)

# A B A' C. Each character marks an eighth note, '-' sustains and '.' rests.
scores=[
('lake',84,50,[0,7,9,4,5,0,2,7],
 '2-3-5--3 2-1-0--- .02-3-5- 6---5-3- 1-2-3--2 0--2-10- a-0-2-10 1----.01',
 '5--3-56- 8-6-5--- 6-8-9-86 5---.32- 3-5-6--5 2-3-5-32 1--0a-1- 0----...'),
('lantern',104,55,[0,5,0,7,9,4,5,7],
 '0-2.3-52 1-0-a--. 02.35-32 1--.a-1- 2-56.5-3 2-1-2--. 3-2-10a- 0---.a01',
 '5-5.6-85 3-21-3-- 5.68-652 3--.2-1- 0-2.56-5 2-1-.012 3-53-21- 0----.a-'),
('river',96,48,[9,5,0,7,9,2,5,7],
 'a-0-2.32 0--.1-0- 2-3-5--2 1---.0a- a.02-3-2 1--.a-0- 3-2-10a- 1----.0-',
 '2.35-6-5 3-2-3--. 5-68-652 1--.0-1- 2-35.6-8 6-5-3-21 0--2-10- a----...'),
('race',124,50,[9,9,5,7,9,0,2,4],
 'a.a02-0- a-02.3-2 0-3.5-32 1--.10a- a.02-5-2 0-2.35-2 1.32-10- a---.0-1',
 '2-56.85- 6.85-3-2 3-56-532 1--.3-5- 6-88.965 8-65-3-2 1-32.10- a---.0a.')]
def music(spec):
    name,bpm,root,chords,A,B=spec
    beat=60/bpm
    track=np.zeros((round(128*beat*R),2))
    def note(pos,n,d,kind,v,pan=0):
        hit(track,beat*pos,tone(n,d*beat,kind),v*rng.uniform(.91,1.06),pan)
    def degree(c):
        j='ba01235689'.index(c)-2
        return root+12+12*(j//5)+[0,2,4,7,9][j%5]
    for bar,line in enumerate((A+' '+B+' '+A+' '+B).split()):
        assert len(line)==8
        b=bar*4
        section=bar//8
        ch=chords[bar%8]
        bass=root+ch-12
        if bass>47:bass-=12
        triad=[bass+12,bass+12+(3 if ch in (2,4,9) else 4),bass+19,bass+26]
        for j in range(4):
            if triad[j]<root:triad[j]+=12
        triad.sort()
        if section!=2 or bar%8>=4:
            for j,n in enumerate(triad[:3]):
                note(b,n,4.1,'silk',.085,(j-1)*.48)
        for i in ([0,2.5] if name!='race' else [0,1.5,2,3.5]):
            note(b+i,bass+(7 if i in (2.5,3.5) else 0),1.42,'bass',.45)
        arp=[[0,2,1,3,2,1],[0,1,2,1,3,2],[0,2,3,1,2,3],[0,1,2,3,2,1]][section]
        for i,j in zip([0,.5,1.5,2,2.5,3.5],arp):
            if name=='lake' and i in (.5,2.5) and section==0:continue
            note(b+i+.018,triad[j],1.31,'bell' if section==2 else 'pluck',.16,-.43)
        for i,c in enumerate(line):
            if c in '.-':continue
            n=degree(c)
            d=.5
            while i+int(d*2)<8 and line[i+int(d*2)]=='-':d+=.5
            pos=b+i*.5+(.038 if i%2 else 0)
            flute=(section in (1,2)) != (name=='lake')
            if section==3 and bar%2==0:flute=True
            if d>=1 and i>0 and (bar+i)%3==0:note(pos-.102,n-2,.13,'reed' if flute else 'pluck',.20,.09)
            note(pos,n,d*.97 if flute else d+.55,'reed' if flute else 'pluck',.41 if flute else .38,.12)
            if section==3 and i%2==0:note(pos,n-12,1.1,'pluck',.18,-.12)
            if d>=1.5:
                for k in range(2):note(pos+.75+.32*k,triad[2-k]+12,.95,'bell',.12,.51)
        if name=='lake' and section==0:continue
        for i in ([0,2] if name!='race' else [0,1.5,2,3.25]):
            hit(track,(b+i)*beat,drum(True),.20 if name!='race' else .32)
        for i in [1,3]:
            note(b+i,71 if i==1 else 76,.38,'wood',.24,.37)
        for i in range(8):
            if i%2==0 and name!='race':continue
            t=time(.12)
            hit(track,(b+i*.5+.016)*beat,noise(t,4400,10800)*np.exp(-39*t),.046 if i%2 else .023,-.24)
        if bar%8==7:
            for j in range(4):hit(track,(b+3+.25*j)*beat,drum(),.075+.04*j,.32-.2*j)
    encode(name,mix(track,.145,.18,True))
    print(name,len(track)/R,flush=True)
def effects():
    def save(name,d,events,vol=.115,room=.08):
        y=np.zeros((round(R*d),2))
        for start,x,v,pan in events: hit(y,start,x,v,pan)
        render(name,mix(y,vol,room))
    def riff(name,notes,step,kind='bell',vol=.115):
        events=[]
        for i,n in enumerate(notes):
            start=i*step
            dur=.38 if step<.1 else .69
            if i==len(notes)-1:dur*=1.55
            events.append((start,tone(n,dur,kind),.6, .28*np.sin(i*2)))
            if step>=.14:
                events.append((start,tone(n-12,.63,'pluck'),.36,-.2))
                if i%2==0:events.append((start,drum(),.38,.1))
        save(name,start+dur+.14,events,vol,.14)
    for i,n in enumerate(['tap','pick','drop','tick','pass']):
        events=[(0,tone([79,85,74,88,69][i],.143,'wood'),1,0)]
        if i==4:events.append((.064,tone(64,.16,'wood'),.72,.12))
        save(n,.26 if i==4 else .17,events,.074,.035)
    def paper(d):
        t=time(d)
        return noise(t,1600,7100)*np.sin(pi*t/d)**1.3*(.36+.2*np.sin(173*t)+.17*np.sin(91*t))
    for name,num,step in [('deal',19,.054),('card',1,.03),('pair',2,.055),('triple',3,.045),('sweep',5,.039)]:
        events=[]
        for j in range(num):
            start=j*step
            pan=(j/max(1,num-1)-.5)*1.1 if num>1 else 0
            events.extend([(start,paper(.083),.29,pan),(start+.041,tone(51+j%5,.11,'wood'),.91,pan)])
        save(name,start+.21,events,.092,.04)
    for name,notes,step in [
        ('enter',[69,76,81],.087),('ready',[76,83],.074),('turn',[81,88],.089),
        ('hint',[74,78,81],.055),('run',[66,69,71,74],.054),('train',[62,66,69,74,78,81],.057),
        ('single',[88,81,88],.104),('double',[83,83],.109),('take',[81,85,90],.046),
        ('coins',[85,90,92,97,90,97],.076),('finish',[69,74,78,81],.104),
        ('pause',[74,69,66],.101),('back',[66,69,74],.095),
        ('win',[62,69,74,78,81,83,81,86],.164),('loss',[71,69,66,62,64],.197),
        ('draw',[69,74,76,74],.168),('endgame',[57,62,69,74],.105)]:
        riff(name,notes,step,'pluck' if name in ('loss','pass','run','train','endgame','pause') else 'bell',.088 if name in ('turn','take','hint','single','double') else .116)
    for k,name in enumerate(['mixed','suited','bomb4','bomb5','bomb6','bomb7','bomb8','joker','kings']):
        power=[1,2,1,2,3,4,5,3,6][k]
        t=time(.55+.106*power)
        body=noise(t,48,510)*np.exp(-t*(6-power*.42))+.21*noise(t,1000,8400)*np.exp(-23*t)
        body+=1.45*np.sin(2*pi*(54*t+4.2*(1-np.exp(-28*t))))*np.exp(-6*t)
        events=[(0,paper(.127),.83,-.28),(.09,body,.78,.04),(.082,drum(True),.96,0)]
        if name in ('suited','mixed','joker','kings'):
            for j,n in enumerate([[69,74,78],[74,78,81,86],[66,73,78,85],[62,69,74,81,86,93]][{'mixed':0,'suited':1,'joker':2,'kings':3}[name]]):
                events.append((.09+j*.085,tone(n,.68,'bell'),.73,.36*(-1)**j))
        else:
            for j in range(power):
                events.append((.17+.097*j,drum(j%2==0),.7,.32*(-1)**j))
                events.append((.165+.097*j,tone(50+5*j,.48,'pluck'),.71,-.29))
        save(name,1.38,events,.155,.16)
if __name__=='__main__':
    for spec in scores:music(spec)
    effects()
