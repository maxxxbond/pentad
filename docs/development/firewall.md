# Firewall

Pentad shows and changes firewalld from Settings → Network → Firewall, and offers a fix where a closed
firewall breaks one of its own features. Nothing is needed beyond firewalld itself and a polkit agent
(Pentad's own, or any other) for the administrator password.

- **Where.** The Firewall card on the Network page: the switch (firewalld started and enabled, or
  stopped and disabled), "This network" (the connection that carries the default route, in firewalld's
  `home` or `public` zone), the apps let in on it, rules opened by hand with Remove, and "Let in a port"
  for a port or a range over TCP, UDP or both. Every change is made for now and permanently, in the zone
  of the current connection.
- **The send card.** When KDE Connect runs, no phone is in reach and the firewall keeps KDE Connect out,
  the send card in the island's panel says "Blocked by the firewall" in amber with "Let in". After the
  change Pentad asks KDE Connect to look for phones again (`pentad_phone.py discover`). With Settings →
  Network → Sending files set to LocalSend the card keeps showing LocalSend instead.
- **Doctor.** `pentad doctor` lists "Firewall settings" under Features and adds a heads-up for every
  installed app (KDE Connect, LocalSend) the running firewall keeps out on the current network.
- **Service.** `services/Firewall.qml` (`services.firewall`, withheld from widgets because it opens the
  computer to the network) reads nothing until something acquires it: the Firewall card while it exists,
  and the island's panel only while it is open with KDE Connect running and no phone in reach. While held
  it re-reads every 30 seconds and after each change. Preview mode shows a sample firewall; safe mode only
  reads.
- **Helper.** `tools/pentad_firewall.py` answers one JSON request (`status`, `service`, `ports`, `zone`,
  `running`). Reads use `firewall-cmd`, `ip` and `nmcli`. Rule changes use firewalld's own Python client
  in that one process, so polkit asks for the password once per change instead of once per
  `firewall-cmd` run (it falls back to `firewall-cmd` where the client does not load); the zone goes to
  NetworkManager (`connection.zone`) and to firewalld; the switch is `systemctl enable|disable --now
  firewalld.service`. Services must be ones firewalld knows, ports are checked as `1-65535[/-range]/tcp|udp`.
  Tests: `tests/tools/test_pentad_firewall.py`.
- **Logic.** `logic/firewall.mjs` holds the app list (firewalld services, or plain ports for LocalSend),
  parses the status, tells which apps are let in, which rules were opened by hand and whether an app is
  blocked, and parses a typed port. Tests: `tests/quickshell/firewall.test.mjs`.

Other firewalls (ufw, plain nftables) are not supported yet: without firewalld the card says so.

## Reading without a password

firewalld's stock polkit policy (the "server" choice, which Arch keeps) wants an administrator even to
list a zone's services and ports (`org.fedoraproject.FirewallD1.config.info`). A status poll through
`firewall-cmd --list-services` therefore opened a password dialog every 30 seconds. The helper now
asks polkit first, with `pkcheck` and no dialog, and leaves the rules out (`"rules": false`) when the
answer is no; the panel then shows **Show rules**, which installs
`packaging/polkit/49-pentad-firewall.rules` into `/etc/polkit-1/rules.d/` with one `pkexec` password.
The packages ship the same rule in `/usr/share/polkit-1/rules.d/`. It grants reading only, as
firewalld's own "desktop" policy does; every change still asks. The on/off switch runs systemctl
through one `pkexec`, since plain systemctl asks once for the unit files and again for the unit.
