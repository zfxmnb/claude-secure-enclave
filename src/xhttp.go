package main

import (
 "encoding/json"
 "errors"
 "fmt"
 "net"
 "net/url"
 "strconv"
 "strings"
)

// xhttpOutbound parses the deliberately limited VLESS/XHTTP share URI subset.
func xhttpOutbound(raw string) (string,int,map[string]any,error) {
 u,e:=url.Parse(raw);if e!=nil || u.Scheme!="vless" || u.User==nil {return "",0,nil,errors.New("invalid VLESS URI")}
 q:=u.Query(); allowed:=map[string]bool{"type":true,"security":true,"mode":true,"extra":true,"path":true,"host":true,"sni":true,"alpn":true,"fp":true,"encryption":true,"insecure":true,"allowInsecure":true}
 for k,v:=range q {if !allowed[k] {return "",0,nil,fmt.Errorf("unsupported XHTTP parameter %q",k)};if len(v)!=1{return "",0,nil,fmt.Errorf("duplicate XHTTP parameter %q",k)}}
 if q.Get("type")!="xhttp" || q.Get("security")!="tls" {return "",0,nil,errors.New("only XHTTP with TLS is supported")}
 if x:=q.Get("encryption");x!=""&&x!="none" {return "",0,nil,errors.New("unsupported VLESS encryption")}
 for _,k:=range []string{"insecure","allowInsecure"} {if x:=q.Get(k);x!=""&&x!="0"&&x!="false" {return "",0,nil,errors.New("insecure TLS is not supported")}}
 host:=u.Hostname();port,e:=strconv.Atoi(u.Port());if host==""||e!=nil||port<1||port>65535||u.User.Username()=="" {return "",0,nil,errors.New("missing or invalid server, port or user")}
 mode:=q.Get("mode");if mode=="" {mode="auto"};switch mode {case "auto","packet-up","stream-up","stream-one":default:return "",0,nil,errors.New("unsupported XHTTP mode")}
 xhttp:=map[string]any{"mode":mode};if v:=q.Get("host");v!="" {xhttp["host"]=v};if v:=q.Get("path");v!="" {xhttp["path"]=v}
 if value:=q.Get("extra");value!="" {var extra map[string]any;if e=json.Unmarshal([]byte(value),&extra);e!=nil || extra==nil {return "",0,nil,errors.New("invalid XHTTP extra JSON")};allowedExtra:=map[string]bool{"scMaxEachPostBytes":true,"xPaddingBytes":true,"xPaddingHeader":true,"xPaddingKey":true,"xPaddingMethod":true,"xPaddingObfsMode":true,"xPaddingPlacement":true,"scMinPostsIntervalMs":true,"noGRPCHeader":true,"xmux":true,"headers":true};for k:=range extra {if !allowedExtra[k] {return "",0,nil,fmt.Errorf("unsupported XHTTP extra field %q",k)}};xhttp["extra"]=extra}
 sni:=q.Get("sni");if sni=="" && net.ParseIP(host)==nil {sni=host};tls:=map[string]any{"useSystemCA":true};if sni!="" {tls["serverName"]=sni};if fp:=q.Get("fp");fp!="" {tls["fingerprint"]=fp};if alpn:=q.Get("alpn");alpn!="" {tls["alpn"]=strings.Split(alpn,",")}
 stream:=map[string]any{"method":"xhttp","security":"tls","xhttpSettings":xhttp,"tlsSettings":tls,"sockopt":map[string]any{"mark":255}}
 xout:=map[string]any{"protocol":"vless","settings":map[string]any{"address":host,"port":port,"id":u.User.Username(),"encryption":"none"},"streamSettings":stream}
 return host,port,xout,nil
}
