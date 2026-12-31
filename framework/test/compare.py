#!/usr/bin/env python3
# compare.py RAILS BLOOD: the same requests to both; statuses, headers and bodies must agree, but for tokens, ids and times
import http.client,re,sys,urllib.parse as U,html,email.utils as EU,gzip,hashlib,subprocess
# A packed body (Content-Encoding gzip or br) is compared unpacked, and its bytes too: Brotli's must be the same on both
# sides, gzip's the same but for the four bytes of the time in its header, which each side takes from its own clock.
# A page that carries something new in every answer (a nonce, a token, a time) cannot be the same bytes twice: of such
# a page only what is unpacked is compared.
NEW=re.compile(r'name="authenticity_token" value|name="csrf-token" content|name="csp-nonce" content| nonce="|\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d')
def unpacked(raw,how):
    if how not in ("gzip","br"): return raw.decode("utf8","replace")
    t=(gzip.decompress(raw) if how=="gzip" else subprocess.run(["brotli","-dc"],input=raw,capture_output=True,check=True).stdout).decode("utf8","replace")
    if NEW.search(t): return t+"\n#bytes of a page that is new each time"
    return t+"\n#bytes "+hashlib.sha256(raw[:4]+b"\0\0\0\0"+raw[8:] if how=="gzip" else raw).hexdigest()
ports={"rails":int(sys.argv[1]),"blood":int(sys.argv[2])}
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
class C:
    def __init__(s,p): s.p=p; s.jar={}; s.last=""
    def ask(s,m,path,form=None,h={},json=None):
        c=http.client.HTTPConnection("127.0.0.1",s.p,timeout=20)
        hs={"Host":"blog.test","X-Forwarded-Proto":"https","User-Agent":UA,"Accept":"text/html,application/xhtml+xml,*/*;q=0.8"}; hs.update(h)
        if s.jar: hs["Cookie"]="; ".join(f"{k}={v}" for k,v in s.jar.items())
        b=None
        if form is not None: b=U.urlencode(form); hs["Content-Type"]="application/x-www-form-urlencoded"
        if json is not None: b=json; hs["Content-Type"]="application/json"
        c.request(m,path,body=b,headers=hs); r=c.getresponse(); t=unpacked(r.read(),r.getheader("content-encoding")); H=[(k.lower(),v) for k,v in r.getheaders()]
        for k,v in H:
            if k=="set-cookie": n,x=v.split(";")[0].split("=",1); s.jar[n]=x
        if "<form" in t: s.last=t
        return r.status,H,t
    def token(s,action):
        i=s.last.find(f'action="{action}"'); m=re.search(r'name="authenticity_token" value="([^"]+)"',s.last[i:]); return html.unescape(m[1]) if i>=0 and m else "none"
def clean(t): return re.sub(r'\d{4}-\d\d-\d\d([T ])\d\d:\d\d:\d\d(\.\d+)?',r'TIME\1',re.sub(r'(name="authenticity_token" value|name="csrf-token" content|name="csp-nonce" content| nonce)="[^"]*"',r'\1=""',t))
# The nonce of a content security policy is new for every answer, but the header and the page must name the same one.
def nonces(r): return set(re.findall(r"'nonce-([^']+)'"," ".join(v for k,v in r[1] if k.startswith("content-security-policy")))+re.findall(r'name="csp-nonce" content="([^"]*)"',r[2])+[html.unescape(x) for x in re.findall(r' nonce="([^"]*)"',r[2])])
SKIP={"date","server","x-request-id","x-runtime","etag","content-length","connection","keep-alive","transfer-encoding"}
def heads(h): return sorted((k,re.sub(r"'nonce-[^']+'","'nonce-..'",re.sub(r"=[^;]{30,}","=..",v)).strip()) for k,v in h if k not in SKIP)
# The end of a cookie is counted from the moment its side answers, each by its own clock: two ends agree when they are
# seconds apart, and everything else on the line agrees to the letter.
def ends(h): return [EU.parsedate_to_datetime(d).timestamp() for k,v in h if k=="set-cookie" for d in re.findall(r"expires=([^;]+)",v)]
def unended(h): return [(k,re.sub(r"expires=[^;]+","expires=..",v) if k=="set-cookie" else v) for k,v in h]
def agree(x,y): return x==y or (unended(x)==unended(y) and all(abs(p-q)<=5 for p,q in zip(ends(x),ends(y))))
A,B=C(ports["rails"]),C(ports["blood"]); same=diff=0
def go(name,f):
    global same,diff
    a,b=f(A),f(B); w=[]
    if a[0]!=b[0]: w.append(f"status {a[0]} {b[0]}")
    for who,r in(("rails",a),("blood",b)):
        if len(nonces(r))>1: w.append(f"{who}: more than one nonce in an answer {nonces(r)}")
    if len(nonces(a))!=len(nonces(b)): w.append(f"nonces: rails {len(nonces(a))}, blood {len(nonces(b))}")
    ha,hb=heads(a[1]),heads(b[1])
    if not agree(ha,hb): w.append(f"rails {[x for x in ha if x not in hb]}\n   blood {[x for x in hb if x not in ha]}")
    x,y=clean(a[2]),clean(b[2])
    if x!=y: i=next((i for i,(p,q) in enumerate(zip(x,y)) if p!=q),min(len(x),len(y))); w.append(f"body at {i}\n     rails {x[max(0,i-70):i+90]!r}\n     blood {y[max(0,i-70):i+90]!r}")
    if w: diff+=1; print("DIFFERENT",name,*w,sep="\n   ")
    else: same+=1
    return a,b
exec(open(sys.argv[3]).read())
print(same,"the same,",diff,"different"); sys.exit(diff>0)
