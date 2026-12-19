package main

import (
 "encoding/base64"
 "encoding/json"
 "errors"
 "fmt"
 "net"
 "net/url"
 "os"
 "strconv"
 "strings"
)

func decode64(s string) ([]byte,error) {
 for _, e := range []*base64.Encoding{base64.RawURLEncoding,base64.URLEncoding,base64.RawStdEncoding,base64.StdEncoding} { if b,err:=e.DecodeString(s); err==nil { return b,nil } }; return nil,errors.New("invalid base64")
}
func text(m map[string]any,k string) string { if v,ok:=m[k];ok { return fmt.Sprint(v) }; return "" }
func outbound(raw string) (map[string]any,error) {
 o:=map[string]any{"tag":"proxy"}; var host, port, id, typ, security, sni, path, wsHost, service, fp, pbk, sid, flow, method, password, alter, alpn string
 if strings.HasPrefix(raw,"vmess://") {
  b,e:=decode64(strings.TrimPrefix(raw,"vmess://")); if e!=nil{return nil,e}; m:=map[string]any{}; if e=json.Unmarshal(b,&m);e!=nil{return nil,e}; allowed:=map[string]bool{"v":true,"ps":true,"add":true,"port":true,"id":true,"aid":true,"net":true,"type":true,"host":true,"path":true,"tls":true,"sni":true,"fp":true,"scy":true,"alpn":true};for k:=range m {if !allowed[k] {return nil,fmt.Errorf("unsupported VMess parameter %q",k)}};if h:=text(m,"type");h!=""&&h!="none" {return nil,fmt.Errorf("unsupported VMess header type %q",h)};typ="vmess";host=text(m,"add");port=text(m,"port");id=text(m,"id");alter=text(m,"aid"); security=text(m,"tls");sni=text(m,"sni");path=text(m,"path");wsHost=text(m,"host");service=text(m,"path"); method=text(m,"scy"); if method=="" {method="auto"}; if text(m,"net")!="" {o["_transport"]=text(m,"net")};fp=text(m,"fp");alpn=text(m,"alpn")
 } else {
  u,e:=url.Parse(raw);if e!=nil{return nil,errors.New("invalid URI format")}; typ=strings.ToLower(u.Scheme)
  if typ=="ss" && u.Hostname()=="" { return nil,errors.New("unsupported Shadowsocks URI") }
  if typ=="ss" && u.User==nil {
   if u.RawQuery!="" {return nil,errors.New("unsupported Shadowsocks URI parameters")};b,e:=decode64(u.Host);if e!=nil{return nil,errors.New("invalid Shadowsocks base64")}; u,e=url.Parse("ss://"+string(b));if e!=nil{return nil,errors.New("invalid Shadowsocks URI")}
  }
  host=u.Hostname();port=u.Port(); q:=u.Query()
  allowed:=map[string]bool{"security":true,"sni":true,"path":true,"host":true,"serviceName":true,"fp":true,"pbk":true,"sid":true,"flow":true,"type":true,"encryption":true,"alpn":true}
  for key,values:=range q {if !allowed[key] {return nil,fmt.Errorf("unsupported URI parameter %q",key)};if len(values)!=1{return nil,fmt.Errorf("duplicate URI parameter %q",key)}}
  security=q.Get("security");sni=q.Get("sni");path=q.Get("path");wsHost=q.Get("host");service=q.Get("serviceName");fp=q.Get("fp");pbk=q.Get("pbk");sid=q.Get("sid");flow=q.Get("flow");alpn=q.Get("alpn");o["_transport"]=q.Get("type")
  if q.Get("plugin")!="" || q.Get("encryption")!="" && q.Get("encryption")!="none" {return nil,errors.New("unsupported plugin or encryption")}
  if u.User==nil{return nil,errors.New("missing credentials")}; id=u.User.Username()
  if typ=="ss" { if pw,ok:=u.User.Password();ok {method=id;password=pw} else {b,e:=decode64(id);if e!=nil{return nil,e}; parts:=strings.SplitN(string(b),":",2);if len(parts)!=2{return nil,errors.New("invalid Shadowsocks credentials")};method,password=parts[0],parts[1]} } else if typ=="trojan" {password=id}
 }
 if host=="" || port=="" {return nil,errors.New("missing server or port")}; n,e:=strconv.Atoi(port);if e!=nil||n<1||n>65535{return nil,errors.New("invalid port")};o["type"]=typ;o["server"]=host;o["server_port"]=n
 switch typ {case "vless": if id=="" {return nil,errors.New("missing UUID")};o["uuid"]=id;if flow!="" {o["flow"]=flow}
 case "vmess": if id=="" {return nil,errors.New("missing UUID")};o["uuid"]=id;o["security"]=method;if alter!="" {i,e:=strconv.Atoi(alter);if e!=nil{return nil,e};o["alter_id"]=i}
 case "trojan":if password=="" {return nil,errors.New("missing password")};o["password"]=password;if security=="" {security="tls"}
 case "ss":if method==""||password=="" {return nil,errors.New("missing Shadowsocks method/password")};o["type"]="shadowsocks";o["method"]=method;o["password"]=password
 default:return nil,fmt.Errorf("unsupported URI scheme %q",typ)}
 transport,_:=o["_transport"].(string);delete(o,"_transport");switch transport {case "","tcp","raw":case "ws","websocket":t:=map[string]any{"type":"ws"};if path!="" {t["path"]=path};if wsHost!="" {t["headers"]=map[string]string{"Host":wsHost}};o["transport"]=t
 case "grpc":t:=map[string]any{"type":"grpc"};if service!="" {t["service_name"]=service};o["transport"]=t
 default:return nil,fmt.Errorf("unsupported transport %q",transport)}
 switch security {case "","none":if alpn!=""||sni!=""||fp!=""||pbk!=""||sid!="" {return nil,errors.New("TLS parameters require TLS or Reality")};case "tls","reality":t:=map[string]any{"enabled":true};if sni!="" {t["server_name"]=sni} else if net.ParseIP(host)==nil {t["server_name"]=host};if alpn!="" {t["alpn"]=strings.Split(alpn,",")};if fp!="" {t["utls"]=map[string]any{"enabled":true,"fingerprint":fp}};if security=="reality" {if pbk=="" {return nil,errors.New("missing Reality public key")};if fp=="" {t["utls"]=map[string]any{"enabled":true,"fingerprint":"chrome"}};t["reality"]=map[string]any{"enabled":true,"public_key":pbk,"short_id":sid}};o["tls"]=t
 default:return nil,fmt.Errorf("unsupported security %q",security)}
 return o,nil
}
func main(){
 if len(os.Args)>1 && os.Args[1]=="validate-bypass" {ds,ns,e:=bypassRules(os.Getenv("PROXY_BYPASS_DOMAINS"),os.Getenv("PROXY_BYPASS_CIDRS"));if e==nil {e=validateBypassData(ds,ns)};if e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)};fmt.Println("Bypass rules accepted");return}
 raw:=os.Getenv("PROXY_URI"); if raw=="" {fmt.Fprintln(os.Stderr,"PROXY_URI is empty");os.Exit(2)}
 var o,xout map[string]any;var host string;var port int;var e error
 parsed,parseErr:=url.Parse(raw);isXHTTP:=parseErr==nil && parsed.Scheme=="vless" && parsed.Query().Get("type")=="xhttp"
 if isXHTTP {host,port,xout,e=xhttpOutbound(raw)} else {o,e=outbound(raw);if e==nil {host=o["server"].(string);port=o["server_port"].(int);xout,e=convertOutbound(o)}}
 if e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)}
 bypassDomains,bypassNetworks,e:=bypassRules(os.Getenv("PROXY_BYPASS_DOMAINS"),os.Getenv("PROXY_BYPASS_CIDRS"));if e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)}
 if len(os.Args)==1 {fmt.Println("URI accepted");return}
 if os.Args[1]!="generate" {fmt.Fprintln(os.Stderr,"unknown command");os.Exit(2)}
 addresses,e:=net.LookupIP(host);if e!=nil {fmt.Fprintln(os.Stderr,"cannot resolve proxy server:",e);os.Exit(2)}
 var addr string;for _,ip:=range addresses {if v:=ip.To4();v!=nil {addr=v.String();break}};if addr=="" {fmt.Fprintln(os.Stderr,"proxy server has no IPv4 address");os.Exit(2)}
 if e=os.MkdirAll("/run/uri-proxy",0700);e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)}
 if len(bypassDomains)>0 || len(bypassNetworks)>0 {if e=os.WriteFile("/run/uri-proxy/bypass-enabled",[]byte("1\n"),0600);e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)}} else {_ = os.Remove("/run/uri-proxy/bypass-enabled")}
 xout["settings"].(map[string]any)["address"]=addr;xout["tag"]="proxy"
 tun:=map[string]any{"tag":"tun-in","protocol":"tun","settings":map[string]any{"name":"sb-tun","mtu":1500}}
 rules:=[]any{map[string]any{"type":"field","inboundTag":[]string{"tun-in"},"port":"53","network":"tcp,udp","outboundTag":"dns-out"}}
 outs:=[]any{xout,map[string]any{"tag":"dns-out","protocol":"dns"}}
 if len(bypassDomains)>0 || len(bypassNetworks)>0 {
  if len(bypassDomains)>0 {tun["sniffing"]=map[string]any{"enabled":true,"destOverride":[]string{"http","tls","quic"},"routeOnly":true};rules=append(rules,map[string]any{"type":"field","inboundTag":[]string{"tun-in"},"domain":bypassDomains,"outboundTag":"direct"})}
  if len(bypassNetworks)>0 {rules=append(rules,map[string]any{"type":"field","inboundTag":[]string{"tun-in"},"ip":bypassNetworks,"outboundTag":"direct"})}
  outs=append(outs,map[string]any{"tag":"direct","protocol":"freedom","streamSettings":map[string]any{"sockopt":map[string]any{"mark":254}}})
 }
 cfg:=map[string]any{"log":map[string]any{"loglevel":"warning"},"dns":map[string]any{"servers":[]any{map[string]any{"address":"https://1.1.1.1/dns-query","timeoutMs":15000}},"queryStrategy":"UseIPv4"},"inbounds":[]any{tun},"outbounds":outs,"routing":map[string]any{"domainStrategy":"AsIs","rules":rules}}
 b,e:=json.Marshal(cfg);if e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)};if e=os.WriteFile("/run/uri-proxy/xray.json",b,0600);e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)};endpoint:=fmt.Sprintf("%s %d\n",addr,port);if e=os.WriteFile("/run/uri-proxy/endpoint",[]byte(endpoint),0600);e!=nil {fmt.Fprintln(os.Stderr,e);os.Exit(2)}
}
