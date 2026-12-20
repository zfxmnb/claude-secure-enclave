package main

import (
 "encoding/json"
 "errors"
 "fmt"
 "net"
 "os/exec"
 "regexp"
 "strings"
)

var dnsLabel = regexp.MustCompile(`^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$`)
var geoTag = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]*(?:@[a-z0-9!_-]+)*$`)

// Rules are comma-separated; GeoSite and GeoIP refer to the bundled Xray data.
func bypassRules(domains, networks string) ([]string, []string, error) {
 var ds, ns []string
 for _, raw := range strings.Split(domains, ",") {
  s := strings.TrimSpace(raw)
  if s == "" { continue }
  switch {
  case strings.HasPrefix(s, "geosite:"):
   tag := strings.ToLower(strings.TrimPrefix(s, "geosite:"))
   if !geoTag.MatchString(tag) { return nil, nil, errors.New("invalid geosite category") }
   s = "geosite:" + tag
  case strings.HasPrefix(s, "keyword:"):
   if strings.TrimPrefix(s, "keyword:") == "" { return nil, nil, errors.New("empty domain keyword") }
  case strings.HasPrefix(s, "regexp:"):
   pattern := strings.TrimPrefix(s, "regexp:")
   if pattern == "" { return nil, nil, errors.New("empty domain regexp") }
   if _, err := regexp.Compile(pattern); err != nil { return nil, nil, errors.New("invalid domain regexp") }
  default:
   s = strings.ToLower(s)
   prefix := "domain:"
   if strings.HasPrefix(s, "domain:") { s = strings.TrimPrefix(s, "domain:") } else if strings.HasPrefix(s, "full:") { prefix = "full:"; s = strings.TrimPrefix(s, "full:") } else if strings.Contains(s, ":") { return nil, nil, errors.New("unsupported bypass domain rule") }
   s = strings.TrimSuffix(s, ".")
   if len(s) > 253 || s == "" { return nil, nil, errors.New("invalid bypass domain") }
   for _, label := range strings.Split(s, ".") { if !dnsLabel.MatchString(label) { return nil, nil, errors.New("invalid bypass domain") } }
   s = prefix + s
  }
  ds = append(ds, s)
  if len(ds) > 256 { return nil, nil, errors.New("too many bypass domains") }
 }
 for _, raw := range strings.Split(networks, ",") {
  s := strings.TrimSpace(raw)
  if s == "" { continue }
  if strings.HasPrefix(s, "geoip:") {
   tag := strings.ToLower(strings.TrimPrefix(s, "geoip:"))
   if !geoTag.MatchString(tag) || strings.Contains(tag, "@") { return nil, nil, errors.New("invalid geoip category") }
   ns = append(ns, "geoip:" + tag)
  } else if ip := net.ParseIP(s); ip != nil { if ip.To4() == nil { return nil, nil, errors.New("IPv6 bypass addresses are not supported") }; ns = append(ns, ip.String())
  } else if _, network, e := net.ParseCIDR(s); e == nil { if network.IP.To4() == nil { return nil, nil, errors.New("IPv6 bypass networks are not supported") }; ns = append(ns, network.String())
  } else { return nil, nil, fmt.Errorf("invalid bypass IP/CIDR or geoip category") }
  if len(ns) > 256 { return nil, nil, errors.New("too many bypass networks") }
 }
 return ds, ns, nil
}

// Ask Xray itself to load the specified categories before replacing a container.
func validateBypassData(ds, ns []string) error {
 rules := []any{}
 if len(ds) > 0 { rules = append(rules, map[string]any{"type":"field", "domain":ds, "outboundTag":"direct"}) }
 if len(ns) > 0 { rules = append(rules, map[string]any{"type":"field", "ip":ns, "outboundTag":"direct"}) }
 if len(rules) == 0 { return nil }
 cfg := map[string]any{"log":map[string]any{"loglevel":"none"}, "outbounds":[]any{map[string]any{"tag":"direct", "protocol":"freedom"}}, "routing":map[string]any{"rules":rules}}
 data, err := json.Marshal(cfg)
 if err != nil { return err }
 cmd := exec.Command("/usr/local/bin/xray", "run", "-test", "-config", "stdin:")
 cmd.Stdin = strings.NewReader(string(data))
 if out, err := cmd.CombinedOutput(); err != nil { return fmt.Errorf("Xray rejected bypass rules: %s", strings.TrimSpace(string(out))) }
 return nil
}
