package main

import (
 "errors"
 "fmt"
)

// convertOutbound maps the previously supported URI variants to Xray format.
func convertOutbound(o map[string]any) (map[string]any,error) {
 typ:=o["type"].(string); settings:=map[string]any{"address":o["server"],"port":o["server_port"]}
 switch typ {
 case "vless": settings["id"]=o["uuid"];settings["encryption"]="none";if v,ok:=o["flow"];ok{settings["flow"]=v}
 case "vmess": settings["id"]=o["uuid"];settings["security"]=o["security"];if v,ok:=o["alter_id"];ok && v.(int)!=0{return nil,errors.New("VMess alterId must be zero")}
 case "trojan": settings["password"]=o["password"]
 case "shadowsocks": settings["method"]=o["method"];settings["password"]=o["password"]
 default:return nil,fmt.Errorf("unsupported protocol %q",typ)
 }
 stream:=map[string]any{"method":"raw","security":"none","sockopt":map[string]any{"mark":255}}
 if t,ok:=o["transport"].(map[string]any);ok {switch t["type"] {
  case "ws": ws:=map[string]any{};if v,ok:=t["path"];ok{ws["path"]=v};if v,ok:=t["headers"];ok{ws["headers"]=v};stream["method"]="websocket";stream["wsSettings"]=ws
  case "grpc": grpc:=map[string]any{};if v,ok:=t["service_name"];ok{grpc["serviceName"]=v};stream["method"]="grpc";stream["grpcSettings"]=grpc
  default:return nil,errors.New("unsupported transport")}}
 if t,ok:=o["tls"].(map[string]any);ok {
  tls:=map[string]any{"useSystemCA":true};if v,ok:=t["server_name"];ok{tls["serverName"]=v};if v,ok:=t["alpn"];ok{tls["alpn"]=v};if u,ok:=t["utls"].(map[string]any);ok{tls["fingerprint"]=u["fingerprint"]}
  if reality,ok:=t["reality"].(map[string]any);ok {delete(tls,"useSystemCA");tls["publicKey"]=reality["public_key"];tls["shortId"]=reality["short_id"];stream["security"]="reality";stream["realitySettings"]=tls} else {stream["security"]="tls";stream["tlsSettings"]=tls}
 }
 return map[string]any{"tag":"proxy","protocol":typ,"settings":settings,"streamSettings":stream},nil
}
