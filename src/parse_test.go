package main

import (
 "encoding/base64"
 "net/url"
 "testing"
)
func TestURIOutbounds(t *testing.T) {
 vm := base64.StdEncoding.EncodeToString([]byte(`{"v":"2","ps":"example","add":"192.0.2.1","port":"443","id":"11111111-1111-4111-8111-111111111111","aid":"0","net":"ws","path":"/ws","host":"example.com","tls":"tls","sni":"example.com"}`))
 ss := base64.RawURLEncoding.EncodeToString([]byte("aes-128-gcm:example-password"))
 cases:=[]struct{name,uri,want string}{
  {"vless","vless://11111111-1111-4111-8111-111111111111@192.0.2.1:443?security=tls&sni=example.com&type=ws&path=%2Fws","vless"},
  {"vmess","vmess://"+vm,"vmess"},
  {"trojan","trojan://example-password@192.0.2.1:443?sni=example.com","trojan"},
  {"ss","ss://"+ss+"@192.0.2.1:443","shadowsocks"},
 }
 for _,c:=range cases {t.Run(c.name,func(t *testing.T){o,e:=outbound(c.uri);if e!=nil{t.Fatal(e)};if o["type"]!=c.want {t.Fatalf("unexpected type %v",o["type"])}})}
}
func TestRejectUnsupported(t *testing.T) {for _,s:=range []string{"vless://a@192.0.2.1:443?type=xhttp","ss://YWVzLTEyOC1nY206cHc@192.0.2.1:443?plugin=foo"} {if _,e:=outbound(s);e==nil {t.Fatal("accepted unsupported settings")}}}
func TestXHTTP(t *testing.T) {
 extra:=url.QueryEscape(`{"xPaddingBytes":"100-1000","scMaxEachPostBytes":1000000}`)
 uri:="vless://11111111-1111-4111-8111-111111111111@192.0.2.1:443?type=xhttp&security=tls&sni=example.com&mode=packet-up&extra="+extra+"&insecure=0&allowInsecure=0"
 host,port,o,e:=xhttpOutbound(uri);if e!=nil {t.Fatal(e)};if host!="192.0.2.1"||port!=443||o["protocol"]!="vless" {t.Fatal("unexpected XHTTP settings")}
 if _,_,_,e=xhttpOutbound(uri+"&allowInsecure=1");e==nil {t.Fatal("accepted duplicate insecure setting")}
}
