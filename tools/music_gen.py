"""Generate music cues in the selected audio.json with ACE-Step 1.5 (MIT), then cut seamless loops and write music/*.ogg.

Usage: ACESTEP_DIR=/path/to/ACE-Step-1.5 python3 tools/music_gen.py [cue1,cue2] [seed]
Needs ffmpeg and oggenc (vorbis-tools). Raw output goes to build/music (git-ignored).
"""
import json, subprocess, sys, wave, os, glob
import numpy as np
import theme_pack
REPO=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ACE=os.environ.get('ACESTEP_DIR') or sys.exit('Set ACESTEP_DIR to an ACE-Step 1.5 checkout (uv sync done)')
S=os.environ.get('MUSIC_WORK_DIR',os.path.join(REPO,'build','music'))
pack, args = theme_pack.selected()
music_dir = theme_pack.audio_dir(pack) / 'music'
cues = theme_pack.content(pack, 'audio.json')['music']
only = args[0].split(',') if args else list(cues)
seed = int(args[1]) if len(args)>1 else 11
XF=3.0
def toml_str(s): return json.dumps(s, ensure_ascii=False)
def read_wav(p):
    with wave.open(p) as w:
        sr,ch,n=w.getframerate(),w.getnchannels(),w.getnframes()
        a=np.frombuffer(w.readframes(n),dtype=np.int16).reshape(-1,ch).astype(np.float32)/32768
    return sr,a
def write_wav(p,sr,a):
    with wave.open(p,'wb') as w:
        w.setnchannels(a.shape[1]); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes((np.clip(a,-1,1)*32767).astype(np.int16).tobytes())
for cid in only:
    c=cues[cid]; out=f'{S}/raw/{cid}_{seed}'; os.makedirs(out,exist_ok=True)
    loop=c.get('loop',True)
    dur=c['duration_s']+(25 if loop else 0)
    dur=max(dur,10)
    key=c['key'].replace(' Dorian',' minor')  # model takes major/minor only
    cfg=f'''config_path = "acestep-v15-turbo"
lm_model_path = "acestep-5Hz-lm-1.7B"
save_dir = {toml_str(out)}
audio_format = "wav"
caption = {toml_str(c['caption'])}
lyrics = {toml_str(c.get("structure","[Instrumental]"))}
instrumental = true
duration = {dur}
bpm = {c['bpm']}
keyscale = {toml_str(key)}
seed = {seed}
batch_size = 1
lm_negative_prompt = {toml_str(c.get('negative','vocals, singing, lyrics'))}
'''
    open(f'{out}/cfg.toml','w').write(cfg)
    if os.path.exists(f'{ACE}/instruction.txt'): os.remove(f'{ACE}/instruction.txt')  # CLI reuses a stale draft otherwise
    r=subprocess.run(['uv','run','python','cli.py','-c',f'{out}/cfg.toml'],cwd=ACE,capture_output=True,text=True,input='\n'*20)
    open(f'{out}/log.txt','w').write(r.stdout+r.stderr)
    wavs=sorted(glob.glob(f'{out}/**/*.wav',recursive=True))
    if r.returncode or not wavs: print(cid,'FAILED',r.returncode); continue
    sr,a=read_wav(wavs[-1])
    if loop:
        # model fades its own ending: cut while still at full level, on a bar line
        x=int(XF*sr); h=sr//2; m=a.mean(1)
        rms=np.array([np.sqrt((m[i:i+h]**2).mean()) for i in range(0,len(m)-h,h)])
        ok=np.nonzero(rms>0.5*np.median(rms))[0]; end_ok=(ok[-1]+1)*h
        bar=int(4*60/c['bpm']*sr)
        L=min(int(c['duration_s']*sr),end_ok-x)//bar*bar
        fade=np.linspace(0,1,x)[:,None]
        body=a[:L].copy(); body[:x]=a[L:L+x]*(1-fade)+a[:x]*fade
        a=body
    else:
        f=int(0.4*sr); a[-f:]*=np.linspace(1,0,f)[:,None]
    peak=np.abs(a).max() or 1; a=a/peak*0.89
    tmp=f'{out}/final.wav'; write_wav(tmp,sr,a)
    music_dir.mkdir(parents=True, exist_ok=True)
    subprocess.run(['ffmpeg','-y','-loglevel','error','-i',tmp,'-ar','44100',f'{out}/final44.wav'],check=True)
    subprocess.run(['oggenc','-Q','-q','4','-o',music_dir / f'{cid}.ogg',f'{out}/final44.wav'],check=True)
    print(cid,'OK',round(len(a)/sr,1),'s')
