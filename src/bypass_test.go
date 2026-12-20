package main

import "testing"

func TestBypassRules(t *testing.T) {
 d,n,e:=bypassRules("example.com, full:api.example.org", "192.0.2.0/24,192.0.2.1")
 if e!=nil || len(d)!=2 || d[0]!="domain:example.com" || d[1]!="full:api.example.org" || len(n)!=2 {t.Fatalf("unexpected rules: %v %v %v",d,n,e)}
 d,n,e=bypassRules("geosite:cn,keyword:example,regexp:^api\\.example\\.org$", "geoip:cn,geoip:us")
 if e!=nil || len(d)!=3 || d[0]!="geosite:cn" || len(n)!=2 || n[0]!="geoip:cn" {t.Fatalf("unexpected geo rules: %v %v %v",d,n,e)}
 for _,v:=range []string{"geosite:../cn","*.example.com","https://example.com","regexp:["} {if _,_,err:=bypassRules(v,"");err==nil {t.Fatalf("accepted invalid domain rule %q",v)}}
 if _,_,e=bypassRules("","not-a-cidr");e==nil {t.Fatal("accepted invalid CIDR")}
 for _,v:=range []string{"2001:db8::1","2001:db8::/32"} {if _,_,e=bypassRules("",v);e==nil {t.Fatalf("accepted IPv6 bypass rule %q",v)}}
}
