"""Fake ElevenLabs realtime server, stdlib. args: port mode [x]. Words are c<conn>n<k>, one per 0.35 s of voice."""
import socket,threading,hashlib,base64,json,struct,sys,time,array,math
port,mode=int(sys.argv[1]),sys.argv[2]; X=float(sys.argv[3]) if len(sys.argv)>3 else 0
T0=time.time(); conns=[0]; gone=[0]
def log(*a): print("%.3f"%time.time(),*a,flush=True)
def rx(c,n):
    b=b''
    while len(b)<n:
        d=c.recv(n-len(b))
        if not d: raise EOFError
        b+=d
    return b
def handle(c):
    conns[0]+=1; me=conns[0]
    away=mode=='gone' and gone[0] and time.time()-gone[0]<X or mode=='absent' and time.time()-T0<X
    h=b''
    while b'\r\n\r\n' not in h: h+=c.recv(4096)
    if mode=='reject' or away: c.sendall(b'HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n'); c.close(); log('reject',me); return
    k=[l.split(b': ',1)[1] for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key')][0]
    a=base64.b64encode(hashlib.sha1(k+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
    c.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+a+b'\r\n\r\n')
    if b'/api/alpha/' in h: assert b'keyterms' not in h and b'uthorization: Bearer' in h and b'scribe-v3-live' in h   # what OpenRouter refuses
    lock=threading.Lock()
    def send(o,delay=0):
        def go():
            d=json.dumps(o).encode(); hd=b'\x81'+(bytes([len(d)]) if len(d)<126 else b'\x7e'+struct.pack('>H',len(d)))
            try:
                with lock: c.sendall(hd+d)
            except OSError: pass
        if delay: threading.Timer(delay,go).start()
        else: go()
    log('conn',me)
    send({"message_type":"session_started"})
    if mode=='quota':
        send({"message_type":"quota_exceeded","error":"You have exceeded your quota"}); time.sleep(.05); c.close(); return
    voice=quiet=heard=0.; n=0; seg=[]; lat=X if mode=='slow' else 2.5 if mode=='stall' and X<2 and me>1 else .15   # after a freeze the words come when the question is over
    dead=False
    try:
        while True:
            b0,b1=rx(c,2); L=b1&127
            if L==126: L=struct.unpack('>H',rx(c,2))[0]
            elif L==127: L=struct.unpack('>Q',rx(c,8))[0]
            m=rx(c,4); d=bytes(x^m[i%4] for i,x in enumerate(rx(c,L)))
            if b0&15==8: log('client closed',me); break
            if b0&15==9: continue
            j=json.loads(d)
            s=array.array('h',base64.b64decode(j.get('audio_base_64') or '')); dur=len(s)/16000; heard+=dur
            if mode=='die' and me==1 and heard>X: log('KILL'); c.shutdown(2); c.close(); return
            if mode=='gone' and me==1 and heard>4: log('GONE'); gone[0]=time.time(); c.shutdown(2); c.close(); return
            if mode=='limit' and heard>X: log('LIMIT'); send({"message_type":"session_time_limit_exceeded","error":"limit"}); time.sleep(.05); c.close(); return
            if mode=='stall' and me==1 and heard>X:
                if not dead: log('STALL'); dead=True
                continue
            if mode=='noread' and me==1 and heard>X and not dead: log('NOREAD 8s'); dead=True; time.sleep(8); log('reads again')
            rms=math.sqrt(sum(x*x for x in s)/max(1,len(s)))/32768
            if rms>.004: voice+=dur; quiet=0
            else: quiet+=dur
            if voice>=.35: voice=0; n+=1; seg.append('c%dn%d'%(me,n)); send({"message_type":"partial_transcript","text":' '.join(seg)},lat)
            if mode=='nofinal' and me==1 and j.get('commit') and seg: log('NOFINAL'); c.shutdown(2); c.close(); return
            if j.get('commit'):
                cd=lat+(X if mode=='latecommit' else .1)
                log('commit',j.get('commit'),' '.join(seg)); send({"message_type":"committed_transcript","text":' '.join(seg)},cd); seg=[]
    except (EOFError,OSError) as e: log('gone',me,e)
S=socket.socket(); S.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); S.bind(('127.0.0.1',port)); S.listen(9)
while True:
    c,_=S.accept(); threading.Thread(target=handle,args=(c,),daemon=True).start()
