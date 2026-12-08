#!/bin/bash
# Hardening check for the production server: reads the machine and prints, per section, each item as
#   OK        matches the guideline (CIS Ubuntu Level 1 Server, or the value decided in the plan)
#   FAILED    does not match: adjust it, or decide to accept it
#   ACCEPTED  differs on purpose, by a decision recorded in the plan (named after the value)
# Read only: changes nothing. Run as root: sudo bash tools/hardening-check.sh

[ "$(id -u)" = 0 ] || { echo "run as root: sudo bash $0"; exit 1; }
ok=0; failed=0; accepted=0

section() { printf '\n== %s\n' "$1"; }
# item NAME FOUND WANT [PLAN]: OK when FOUND equals WANT; with PLAN, a difference is ACCEPTED by that decision
item() {
  local name=$1 found=$2 want=$3 plan=$4
  if [ "$found" = "$want" ]; then printf '  OK        %-46s %s\n' "$name" "$found"; ok=$((ok + 1))
  elif [ -n "$plan" ]; then printf '  ACCEPTED  %-46s %s (plan %s)\n' "$name" "$found" "$plan"; accepted=$((accepted + 1))
  else printf '  FAILED    %-46s found %s, want %s\n' "$name" "${found:-nothing}" "$want"; failed=$((failed + 1)); fi
}
sshd_value() { sshd -T 2>/dev/null | awk -v k="$1" '$1 == k { $1 = ""; sub(/^ /, ""); print }'; }
mode() { stat -c '%a' "$1" 2>/dev/null; }
installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed' && echo yes || echo no; }
unit() { echo "$(systemctl is-enabled "$1" 2>/dev/null | head -1)/$(systemctl is-active "$1" 2>/dev/null | head -1)"; }
kernel() { sysctl -n "$1" 2>/dev/null; }

section "SSH access (plan 2.1.2)"
item "PermitRootLogin" "$(sshd_value permitrootlogin)" "no"
item "PasswordAuthentication" "$(sshd_value passwordauthentication)" "no"
item "PermitEmptyPasswords" "$(sshd_value permitemptypasswords)" "no"
item "IgnoreRhosts" "$(sshd_value ignorerhosts)" "yes"
item "HostbasedAuthentication" "$(sshd_value hostbasedauthentication)" "no"
item "PermitUserEnvironment" "$(sshd_value permituserenvironment)" "no"
item "LogLevel" "$(sshd_value loglevel)" "INFO"

section "SSH settings (plan 2.10.4.1)"
item "LoginGraceTime" "$(sshd_value logingracetime)" "60"
item "MaxAuthTries" "$(sshd_value maxauthtries)" "4"
item "MaxStartups" "$(sshd_value maxstartups)" "10:30:60"
item "MaxSessions" "$(sshd_value maxsessions)" "10"
item "ClientAliveInterval" "$(sshd_value clientaliveinterval)" "300"
item "ClientAliveCountMax" "$(sshd_value clientalivecountmax)" "3"
item "Banner set" "$([ "$(sshd_value banner)" != none ] && echo yes || echo no)" "yes"
item "AllowUsers set" "$([ -n "$(sshd_value allowusers)" ] && echo yes || echo no)" "yes"

section "SSH algorithms (plan 2.10.4.2)"
item "MACs" "$(sshd_value macs)" "hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512,hmac-sha2-256"
item "no weak cipher (cbc, 3des, arcfour)" "$(sshd_value ciphers | grep -q -E 'cbc|3des|arcfour' && echo no || echo yes)" "yes"
item "no SHA-1 key exchange" "$(sshd_value kexalgorithms | tr ',' '\n' | grep -q -E 'sha1$' && echo no || echo yes)" "yes"

section "File modes (plan 2.10.4.3)"
item "/etc/ssh/sshd_config" "$(mode /etc/ssh/sshd_config)" "600"
item "/etc/crontab" "$(mode /etc/crontab)" "600"
for d in /etc/cron.d /etc/cron.hourly /etc/cron.daily /etc/cron.weekly /etc/cron.monthly; do item "$d" "$(mode $d)" "700"; done
item "/var/log" "$(mode /var/log)" "755"
for f in /root/.bashrc /root/.profile; do item "$f" "$(mode $f)" "600"; done
item "/etc/passwd" "$(mode /etc/passwd)" "644"
item "/etc/shadow" "$(mode /etc/shadow)" "640"
item "/boot/grub/grub.cfg" "$(mode /boot/grub/grub.cfg)" "600"

section "Cron and at (plan 2.10.4.4)"
item "/etc/cron.allow exists" "$([ -f /etc/cron.allow ] && echo yes || echo no)" "yes"
item "/etc/at.allow exists" "$([ -f /etc/at.allow ] && echo yes || echo no)" "yes"

section "Packages and services"
for p in ftp tnftp telnet inetutils-telnet rsync; do item "client $p removed" "$([ "$(installed $p)" = no ] && echo yes || echo no)" "yes"; done
item "apport" "$(unit apport)" "masked/inactive"
item "rsync service" "$(unit rsync)" "masked/inactive"
item "apparmor-utils installed" "$(installed apparmor-utils)" "yes"

section "File integrity"
item "AIDE installed" "$(installed aide)" "yes"

section "Password policy"
item "libpam-pwquality installed" "$(installed libpam-pwquality)" "yes"
item "faillock in PAM" "$(grep -q pam_faillock /etc/pam.d/common-auth && echo yes || echo no)" "yes"
item "pwhistory in PAM" "$(grep -q pam_pwhistory /etc/pam.d/common-password && echo yes || echo no)" "yes"
item "no nullok in pam_unix" "$(grep -q -E 'pam_unix.so.*nullok' /etc/pam.d/common-auth && echo no || echo yes)" "yes"
item "PASS_MAX_DAYS at most 365" "$(awk '$1 == "PASS_MAX_DAYS" { print ($2 <= 365) ? "yes" : "no" }' /etc/login.defs)" "yes"
item "inactive accounts locked (INACTIVE)" "$(useradd -D | awk -F= '$1 == "INACTIVE" { print ($2 >= 0 && $2 <= 45) ? "yes" : "no" }')" "yes"
item "no account with an empty password" "$(awk -F: '$2 == "" { n++ } END { print n ? "no" : "yes" }' /etc/shadow)" "yes"
item "root's password locked" "$(passwd -S root | awk '{ print ($2 == "L") ? "yes" : "no" }')" "yes"
item "only root has UID 0" "$(awk -F: '$3 == 0 { n++ } END { print (n == 1) ? "yes" : "no" }' /etc/passwd)" "yes"

section "Shell defaults"
item "TMOUT at most 900" "$(grep -rh -E '^\s*(readonly\s+)?TMOUT=' /etc/profile /etc/profile.d/ /etc/bash.bashrc 2>/dev/null | grep -o -E '[0-9]+' | awk '{ print ($1 > 0 && $1 <= 900) ? "yes" : "no"; exit }')" "yes"
item "umask 027 in login.defs" "$(awk '$1 == "UMASK" { print $2 }' /etc/login.defs)" "027"

section "su and sudo"
item "su limited to a group (pam_wheel)" "$(grep -q -E '^\s*auth\s+required\s+pam_wheel.so' /etc/pam.d/su && echo yes || echo no)" "yes"
item "sudo timestamp_timeout set" "$(grep -rh -E '^\s*Defaults.*timestamp_timeout' /etc/sudoers /etc/sudoers.d/ 2>/dev/null | head -1 | grep -q . && echo yes || echo no)" "yes"
item "sudo use_pty" "$(grep -rh -E '^\s*Defaults.*use_pty' /etc/sudoers /etc/sudoers.d/ 2>/dev/null | head -1 | grep -q . && echo yes || echo no)" "yes"

section "Core dumps"
item "hard core limit 0" "$(grep -rh -E '^\s*\*\s+hard\s+core' /etc/security/limits.conf /etc/security/limits.d/ 2>/dev/null | awk '{ print $4; exit }')" "0"
item "fs.suid_dumpable" "$(kernel fs.suid_dumpable)" "0"

section "Kernel settings (plan 2.1.4.2)"
item "net.ipv4.ip_forward" "$(kernel net.ipv4.ip_forward)" "0" "2.1.4.2, Docker"
item "net.ipv4.conf.all.rp_filter" "$(kernel net.ipv4.conf.all.rp_filter)" "1" "2.1.4.2, as the image has it"
item "net.ipv4.conf.default.rp_filter" "$(kernel net.ipv4.conf.default.rp_filter)" "1" "2.1.4.2, as the image has it"
for k in net.ipv4.conf.all.accept_redirects net.ipv4.conf.default.accept_redirects net.ipv4.conf.all.send_redirects \
         net.ipv4.conf.default.send_redirects net.ipv4.conf.all.secure_redirects net.ipv4.conf.default.secure_redirects \
         net.ipv4.conf.all.accept_source_route net.ipv4.conf.default.accept_source_route; do item "$k" "$(kernel $k)" "0"; done
for k in net.ipv4.conf.all.log_martians net.ipv4.conf.default.log_martians net.ipv4.icmp_echo_ignore_broadcasts \
         net.ipv4.icmp_ignore_bogus_error_responses net.ipv4.tcp_syncookies kernel.dmesg_restrict; do item "$k" "$(kernel $k)" "1"; done
item "kernel.randomize_va_space" "$(kernel kernel.randomize_va_space)" "2"
item "kernel.kptr_restrict at least 1" "$([ "$(kernel kernel.kptr_restrict)" -ge 1 ] && echo yes || echo no)" "yes"

section "Unused file systems"
for m in cramfs freevxfs hfs hfsplus jffs2 usb-storage; do
  item "$m blocked" "$(modprobe -n -v "$m" 2>/dev/null | grep -q -E 'install /bin/(false|true)' && echo yes || echo no)" "yes"
done

section "Mount options (plan 2.1.4.3)"
item "/tmp a mount of its own" "$(findmnt -n /tmp >/dev/null && echo yes || echo no)" "yes" "2.1.4.3, as the image has them"
item "/dev/shm noexec" "$(findmnt -n -o OPTIONS /dev/shm 2>/dev/null | grep -q noexec && echo yes || echo no)" "yes" "2.1.4.3, as the image has them"

section "Firewall (plan 2.1.3)"
item "ufw active" "$(ufw status | awk 'NR == 1 { print $2 }')" "active"
item "incoming denied by default" "$(ufw status verbose | grep -o -E 'deny \(incoming\)' | head -1)" "deny (incoming)"
item "outgoing denied by default" "$(ufw status verbose | grep -o -E '(allow|deny) \(outgoing\)' | head -1)" "deny (outgoing)" "2.1.3.2"
item "loopback allowed in" "$(ufw status | grep -q -E 'Anywhere on lo +ALLOW IN' && echo yes || echo no)" "yes"
item "DOCKER-USER rules present" "$(iptables -S DOCKER-USER 2>/dev/null | grep -c -- '-A DOCKER-USER' | awk '{ print ($1 > 1) ? "yes" : "no" }')" "yes"

section "Boot and AppArmor (plan 2.1.4.4)"
item "GRUB password" "$(grep -q -E '^\s*password' /boot/grub/grub.cfg 2>/dev/null && echo yes || echo no)" "yes"
item "AppArmor enabled" "$(aa-enabled 2>/dev/null)" "Yes"
item "no AppArmor profile unconfined" "$(aa-status 2>/dev/null | awk '/profiles are in unconfined mode/ { print ($1 == 0) ? "yes" : "no" }')" "yes" "2.1.4.4, as Ubuntu ships it"

section "Logging and time"
item "auditd" "$(unit auditd)" "enabled/active"
item "audit rules loaded" "$(auditctl -l 2>/dev/null | grep -c -v '^No rules' | awk '{ print ($1 > 0) ? "yes" : "no" }')" "yes"
item "journald ForwardToSyslog" "$(systemd-analyze cat-config systemd/journald.conf 2>/dev/null | awk -F= '/^ForwardToSyslog/ { v = $2 } END { print v }')" "yes"
item "time synchronized" "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" "yes"

section "From Lynis"
item "SSH X11Forwarding" "$(sshd_value x11forwarding)" "no"
item "SSH AllowAgentForwarding" "$(sshd_value allowagentforwarding)" "no"
item "SSH AllowTcpForwarding" "$(sshd_value allowtcpforwarding)" "no" "3.7.2.1, Grafana's fallback by SSH forwarding"
for m in dccp sctp rds tipc; do
  item "protocol $m blocked" "$(modprobe -n -v "$m" 2>/dev/null | grep -q -E 'install /bin/(false|true)' && echo yes || echo no)" "yes"
done

section "Docker daemon (plan 2.9)"
daemon() { python3 -I -c 'import json,sys; v=json.load(open("/etc/docker/daemon.json")).get(sys.argv[1]); print("" if v is None else str(v).lower())' "$1" 2>/dev/null; }
item "user namespaces (userns-remap)" "$([ -n "$(daemon userns-remap)" ] && echo yes || echo no)" "yes"
item "no-new-privileges" "$(daemon no-new-privileges)" "true"
item "icc off on the default bridge" "$(daemon icc)" "false"
item "userland proxy off" "$(daemon userland-proxy)" "false"
item "logs to a central place (log-driver)" "$(daemon log-driver)" "journald" "2.5.2, the app's logs to the journal and Loki"
item "authorization plugin" "$([ -n "$(daemon authorization-plugins)" ] && echo yes || echo no)" "yes" "2.9.2, only root reaches the socket"
item "docker.sock owner and mode" "$(stat -c '%U:%G %a' /var/run/docker.sock)" "root:docker 660"
item "nobody in the docker group" "$(getent group docker | awk -F: '{ print ($4 == "") ? "yes" : "no" }')" "yes"
item "/var/lib/docker a partition of its own" "$(findmnt -n /var/lib/docker >/dev/null && echo yes || echo no)" "yes" "2.3.1, one disk"
item "Swarm autolock" "$(docker info --format '{{.Swarm.Cluster.Spec.EncryptionConfig.AutoLockManagers}}' 2>/dev/null)" "true" "2.9.5.1"

section "Docker files audited"
for f in /usr/bin/dockerd /usr/bin/containerd /usr/bin/containerd-shim-runc-v2 /usr/bin/runc /run/containerd \
         /var/lib/docker /etc/docker /etc/default/docker /etc/containerd/config.toml \
         /usr/lib/systemd/system/docker.service /usr/lib/systemd/system/docker.socket /run/containerd/containerd.sock; do
  [ -e "$f" ] || continue  # not on this server: nothing to audit
  # too noisy to watch: every health check writes under /run/containerd, the containers under /var/lib/docker
  ex=""; case "$f" in /run/containerd|/var/lib/docker) ex="2.10.4.5, too noisy" ;; esac
  item "$f" "$(auditctl -l 2>/dev/null | grep -q -- "-w $f " && echo yes || echo no)" "yes" "$ex"
done

section "Containers"
for c in $(docker ps -q); do
  # the Swarm service's name where there is one (it stays the same across deploys), else the container's
  n=$(docker inspect -f '{{index .Config.Labels "com.docker.swarm.service.name"}}' "$c")
  [ -n "$n" ] || n=$(docker inspect -f '{{.Name}}' "$c" | sed 's#^/##')
  # cAdvisor reads the host: outside the user namespaces, with CAP_SYSLOG (plan 1.1.2.3)
  ex=""; case "$n" in *cadvisor*) ex="1.1.2.3, cAdvisor's exception" ;; esac
  item "$n: not root" "$(docker inspect -f '{{.Config.User}}' "$c" | grep -q -E '^(|0|root)(:.*)?$' && echo no || echo yes)" "yes" "$ex"
  item "$n: health check" "$(docker inspect -f '{{if .Config.Healthcheck}}yes{{else}}no{{end}}' "$c")" "yes"
  item "$n: not privileged" "$(docker inspect -f '{{.HostConfig.Privileged}}' "$c")" "false"
  item "$n: no added capability" "$(docker inspect -f '{{len .HostConfig.CapAdd}}' "$c")" "0" "$ex"
  item "$n: host's user namespace not shared" "$(docker inspect -f '{{.HostConfig.UsernsMode}}' "$c" | grep -q host && echo no || echo yes)" "yes" "$ex"
  item "$n: AppArmor profile" "$(docker inspect -f '{{.AppArmorProfile}}' "$c" | grep -q -E '^(|unconfined)$' && echo no || echo yes)" "yes"
  item "$n: ports on 127.0.0.1 only" "$(docker port "$c" 2>/dev/null | grep -v -E '127\.0\.0\.1:|\[::1\]:' | grep -q . && echo no || echo yes)" "yes" "$([ -n "$(docker inspect -f '{{index .Config.Labels "com.docker.swarm.service.name"}}' "$c")" ] && echo "3.1, the way in published by Swarm")"
done

section "Swarm networks"
for net in $(docker network ls --filter driver=overlay --format '{{.Name}}'); do
  item "$net encrypted" "$(docker network inspect -f '{{index .Options "encrypted"}}' "$net" | grep -q . && echo yes || echo no)" "yes" "2.9.5, one node: overlay traffic never leaves it"
done

printf '\n%d OK, %d FAILED, %d ACCEPTED\n' "$ok" "$failed" "$accepted"
[ "$failed" = 0 ]
