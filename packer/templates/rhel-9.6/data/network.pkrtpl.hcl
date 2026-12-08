%{ if ip != null && ip != "" && gateway != null && gateway != "" ~}
network --device=${device != null && device != "" ? device : "link"} --bootproto=static --ip=${ip} --netmask=${cidrnetmask("${ip}/${netmask}")} --gateway=${gateway}%{ if length(dns) > 0 } --nameserver=${join(",", dns)}%{ endif } --onboot=on --noipv6
%{ else ~}
# Offline-safe network profile: do NOT pass --activate so Anaconda never blocks waiting for DHCP during air-gapped build
network --device=${device != null && device != "" ? device : "link"} --bootproto=dhcp --onboot=on --noipv6
%{ endif ~}
