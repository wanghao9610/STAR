# A strict JSON reader/writer and small tree API; no user text is evaluated.
# NUL strings are rejected because shell variables cannot preserve them.
{ if(!streaming) input = input $0 "\n" }
function a(i) { return i<=ENVIRON["STAR_JSON_ARG_COUNT"]+0 ? ENVIRON["STAR_JSON_ARG_" i] : "" }
function reset_json() { serial=0; split("",types); split("",values); split("",children); split("",keys); split("",sizes) }
function parse_error(message) { parse_failure=message; return 0 }
function die(message) { print "JSON: " message > "/dev/stderr"; exit 2 }
function node(type,value,    id) { id=++serial; types[id]=type; values[id]=value; return id }
function string(value) { return node("string",value) }
function number(value) { return node("number",value) }
function boolean(value) { return node("boolean",value ? "true" : "false") }
function null() { return node("null","null") }
function object() { return node("object","") }
function array() { return node("array","") }
function put(id,key,value) {
    if (!((id SUBSEP key) in children)) keys[id,++sizes[id]]=key
    children[id,key]=value; return id
}
function add(id,value) { return put(id,sizes[id]+0,value) }
function get(id,key) { return ((id SUBSEP key) in children) ? children[id,key] : 0 }
function val(id) { return values[id] }
function field(id,key,    x) { x=get(id,key); return type(x)=="null" ? "" : val(x) }
function size(id) { return sizes[id]+0 }
function type(id) { return types[id] }
function has(id,key) { return (id SUBSEP key) in children }
function at(id,path,    n,p,i,key) {
    gsub(/\[|\]/,".",path); sub(/^\./,"",path); n=split(path,p,".")
    for(i=1;i<=n;i++) if(p[i]!="") {
        key=p[i]; if(type(id)=="array" && key ~ /^-[0-9]+$/) key=size(id)+key
        id=get(id,key)
    }
    return id
}
function raw(id) { if(type(id)=="string") print val(id); else print json(id) }
function quote(text,    tlen,p,parts,np,buf,chunk,cpos,clen,rest,k,c,n,i,j) {
    tlen=length(text); p=1; np=0; buf="\""; chunk=""; cpos=1; clen=0
    while(p<=tlen) {
        if(cpos>clen) { chunk=substr(text,p,4096); clen=length(chunk); cpos=1 }
        rest=(cpos==1) ? chunk : substr(chunk,cpos)
        k=match(rest,/["\\[:cntrl:]]/)
        if(!k) {
            buf=buf rest; p+=length(rest); cpos=clen+1
            if(length(buf)>=4096) { parts[++np]=buf; buf="" }
            continue
        }
        if(k>1) { buf=buf substr(rest,1,k-1); p+=k-1; cpos+=k-1 }
        c=substr(chunk,cpos++,1); p++
        if(c=="\"" || c=="\\") buf=buf "\\" c
        else if(c=="\n") buf=buf "\\n"
        else if(c=="\r") buf=buf "\\r"
        else if(c=="\t") buf=buf "\\t"
        else if(c==sprintf("%c",8)) buf=buf "\\b"
        else if(c==sprintf("%c",12)) buf=buf "\\f"
        else {
            for(n=0;n<128;n++) if(c==sprintf("%c",n)) break
            buf=buf sprintf("\\u%04x",n)
        }
        if(length(buf)>=4096) { parts[++np]=buf; buf="" }
    }
    parts[++np]=buf "\""
    while(np>1) {
        j=0
        for(i=1;i<=np;i+=2) parts[++j]=(i<np ? parts[i] parts[i+1] : parts[i])
        np=j
    }
    return parts[1]
}
function json(id,    out,i,j,key,list,n,temp) {
    if(!id) return "null"
    if(type(id)=="string") return quote(val(id))
    if(type(id)!="array" && type(id)!="object") return val(id)
    n=size(id); for(i=1;i<=n;i++) list[i]=keys[id,i]
    if(type(id)=="object") for(i=2;i<=n;i++) {
        temp=list[i]; j=i-1
        while(j>0 && ("x" list[j]) > ("x" temp)) { list[j+1]=list[j]; j-- }
        list[j+1]=temp
    }
    out=type(id)=="array" ? "[" : "{"
    for(i=1;i<=n;i++) { key=list[i]; out=out (i>1 ? "," : "") (type(id)=="object" ? quote(key) ":" : "") json(get(id,key)) }
    return out (type(id)=="array" ? "]" : "}")
}
function equal(x,y,    i,key) {
    if(type(x)!=type(y)) return 0
    if(type(x)=="number") return val(x)+0==val(y)+0
    if(type(x)!="object" && type(x)!="array") return (val(x) "x")== (val(y) "x")
    if(size(x)!=size(y)) return 0
    for(i=1;i<=size(x);i++) {key=keys[x,i]; if(!has(y,key) || !equal(get(x,key),get(y,key))) return 0}
    return 1
}
function contains(id,value,    i) { for(i=0;i<size(id);i++) if(equal(get(id,i),value)) return 1; return 0 }
function less(x,y,fields,    f,n,i,left,right) {
    n=split(fields,f,",")
    if(fields=="") {left=type(x)=="string" ? val(x) : json(x); right=type(y)=="string" ? val(y) : json(y); return ("x" left)<("x" right)}
    for(i=1;i<=n;i++) {left=field(x,f[i]); right=field(y,f[i]); if((left "x")!=(right "x")) return ("x" left)<("x" right)}
    return 0
}
function sorted(id,fields,unique,    result,list,n,i,j,tmp) {
    n=size(id); for(i=1;i<=n;i++) list[i]=get(id,i-1)
    for(i=2;i<=n;i++) {tmp=list[i]; j=i-1; while(j>0 && less(tmp,list[j],fields)) {list[j+1]=list[j]; j--}; list[j+1]=tmp}
    result=array()
    for(i=1;i<=n;i++) if(!unique || i==1 || !equal(list[i],list[i-1])) add(result,list[i])
    return result
}
function merge(x,y,    result,i,key) {
    result=object()
    for(i=1;i<=size(x);i++) {key=keys[x,i]; put(result,key,get(x,key))}
    for(i=1;i<=size(y);i++) {key=keys[y,i]; put(result,key,get(y,key))}
    return result
}
function whitespace() { while(pos<=srclen && substr(source,pos,1) ~ /[ \t\r\n]/) pos++ }
function hex4(    text,i,c,n) {
    text=substr(source,pos,4); if(length(text)!=4 || text ~ /[^0-9a-fA-F]/) return parse_error("invalid Unicode escape")
    pos+=4; n=0; for(i=1;i<=4;i++) {c=tolower(substr(text,i,1)); n=n*16+index("0123456789abcdef",c)-1}; return n
}
function utf8(n) {
    if(n<128) return sprintf("%c",n)
    if(n<2048) return sprintf("%c%c",192+int(n/64),128+n%64)
    if(n<65536) return sprintf("%c%c%c",224+int(n/4096),128+int(n/64)%64,128+n%64)
    return sprintf("%c%c%c%c",240+int(n/262144),128+int(n/4096)%64,128+int(n/64)%64,128+n%64)
}
function readstring(    parts,np,buf,chunk,cstart,cpos,clen,rest,k,run,plain,c,n,low,i,j) {
    pos++; np=0; buf=""; chunk=""; cstart=0; cpos=1; clen=0
    while(pos<=srclen) {
        # Scan bounded 4 KB chunks and join output pieces pairwise so neither
        # substr(source, pos) nor string concatenation goes quadratic on long
        # strings with many escapes.
        if(cpos>clen) { cstart=pos; chunk=substr(source,pos,4096); clen=length(chunk); cpos=1 }
        rest=(cpos==1) ? chunk : substr(chunk,cpos)
        k=match(rest,/["\\]/)
        run=k ? substr(rest,1,k-1) : rest
        if(run ~ /[[:cntrl:]]/) { plain=run; gsub(/\177/,"",plain); if(plain ~ /[[:cntrl:]]/) return parse_error("unescaped control character") }
        if(run!="") { buf=buf run; pos+=length(run); cpos+=length(run) }
        if(!k) {
            if(length(buf)>=4096) { parts[++np]=buf; buf="" }
            continue
        }
        c=substr(chunk,cpos++,1); pos++
        if(c=="\"") {
            if(buf!="") parts[++np]=buf
            while(np>1) {
                j=0
                for(i=1;i<=np;i+=2) parts[++j]=(i<np ? parts[i] parts[i+1] : parts[i])
                np=j
            }
            return np ? parts[1] : ""
        }
        if(c=="\\") {
            if(pos>srclen) return parse_error("unclosed string")
            if(cpos>clen) { cstart=pos; chunk=substr(source,pos,4096); clen=length(chunk); cpos=1 }
            c=substr(chunk,cpos++,1); pos++
            if(c=="u") {
                n=hex4(); if(parse_failure!="") return ""; if(n==0) return parse_error("NUL strings cannot be represented by shell variables")
                if(n>=55296 && n<=56319) {
                    if(substr(source,pos,2)!="\\u") return parse_error("unpaired Unicode surrogate")
                    pos+=2; low=hex4(); if(parse_failure!="") return ""; if(low<56320 || low>57343) return parse_error("unpaired Unicode surrogate")
                    n=65536+(n-55296)*1024+low-56320
                } else if(n>=56320 && n<=57343) return parse_error("unpaired Unicode surrogate")
                c=utf8(n)
                cpos=pos-cstart+1
            } else if(c=="n") c="\n"; else if(c=="r") c="\r"; else if(c=="t") c="\t"
            else if(c=="b") c=sprintf("%c",8); else if(c=="f") c=sprintf("%c",12)
            else if(c!="\"" && c!="\\" && c!="/") return parse_error("invalid string escape")
        }
        buf=buf c
        if(length(buf)>=4096) { parts[++np]=buf; buf="" }
    }
    return parse_error("unclosed string")
}
function readvalue(depth,    c,id,key,value,token) {
    if(depth>128) return parse_error("nesting exceeds 128 levels")
    whitespace(); c=substr(source,pos,1)
    if(c=="\"") { token=readstring(); if(parse_failure!="") return 0; return string(token) }
    if(c=="{" || c=="[") {
        id=c=="{" ? object() : array(); pos++; whitespace()
        if(substr(source,pos,1)==(c=="{" ? "}" : "]")) {pos++; return id}
        while(1) {
            whitespace()
            if(c=="{") {if(substr(source,pos,1)!="\"") return parse_error("expected object key"); key=readstring(); if(parse_failure!="") return 0; whitespace(); if(substr(source,pos++,1)!=":") return parse_error("expected colon")}
            else key=size(id)
            value=readvalue(depth+1); if(!value) return 0; put(id,key,value); whitespace(); token=substr(source,pos++,1)
            if(token==(c=="{" ? "}" : "]")) return id
            if(token!=",") return parse_error("expected comma or closing delimiter")
        }
    }
    token=substr(source,pos,64)
    if(substr(token,1,4)=="true") {pos+=4; return boolean(1)}
    if(substr(token,1,5)=="false") {pos+=5; return boolean(0)}
    if(substr(token,1,4)=="null") {pos+=4; return null()}
    if(match(token,/^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/)) {
        if(RLENGTH==64 && pos+64<=srclen) { token=substr(source,pos); match(token,/^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/) }
        token=substr(token,1,RLENGTH); pos+=length(token); return number(token)
    }
    return parse_error("expected JSON value")
}
# srclen caches length(source): BWK awk recomputes a length on every call, and the
# parser asks once per character.
function tryparse(text,    id) { parse_failure=""; source=text; srclen=length(source); pos=1; id=readvalue(0); if(!id) return 0; whitespace(); if(pos<=srclen) return parse_error("extra JSON data"); return id }
function trystream(text,    result,value) { parse_failure=""; source=text; srclen=length(source); pos=1; result=array(); whitespace(); while(pos<=srclen) {value=readvalue(0); if(!value) return 0; add(result,value); whitespace()}; return result }
function parse(text,    id) { id=tryparse(text); if(!id) die(parse_failure); return id }
function stream(text,    result,value) { parse_failure=""; source=text; srclen=length(source); pos=1; result=array(); whitespace(); while(pos<=srclen) {value=readvalue(0); if(!value) die(parse_failure); add(result,value); whitespace()}; return result }
function document() { return parse(input) }
