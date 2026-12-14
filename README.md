# ad-lab

A small Active Directory built entirely from code: an **analysis lab** for taking AD and
Windows-network techniques apart. Not a practice range. The domain comes up clean; each
technique turns on exactly one misconfiguration, so you can see the misconfiguration, the
attack, the traffic on the wire, how the defender sees it, and how to fix it.

Companion to the blog series at [blog.bielzao.dev](https://blog.bielzao.dev/), starting
with *Building an analysis lab for Active Directory techniques*.

**Principles:**
- The domain comes up **clean**. Each misconfiguration enters per technique and knows how
  to undo itself (ADR 0006).
- The lab is vulnerable on purpose, so it lives on an **isolated network**: nothing gets
  out to the LAN, the internet or services on the host, and that is tested (ADR 0004).
- VMs are disposable; the truth is in this repo. Nothing is configured by hand.

> **Language:** this README is in English. The ADRs (`docs/decisoes/`), code comments
> and command names are in Portuguese. The command list below says what each one does.

## Layout

| Path | What |
|---|---|
| `vm/lab.sh` | Libvirt side: `rede`, `pool`, `estado`, `isolamento`, `base`, `testa-base`, `deps`, `dc`, `volta`, `apaga-dc` |
| `vm/rede.xml` | Isolated network `ad-lab` (bridge `virbr-adlab`, `10.66.0.0/24`) |
| `vm/imagem.env` | Pinned ISOs (Windows and virtio-win: name + SHA-256) |
| `vm/windows/` | Windows base: `autounattend.xml`, `provisao.ps1`, `sysprep-unattend.xml`, `SetupComplete.cmd` (ADR 0009) |
| `ansible/` | Controller: pinned `requirements.{in,txt,yml}` (ADR 0010), `inventario.yml`, `group_vars/`, `dc.yml` (ADR 0011) |
| `secrets/` | Not in git: `provisao.env` (created by the first `base`), `dominio/dsrm` and `usuarios/<sam>` (created by the first `dc`) |
| `vm/teste/` | Isolation test (cloud-init for the throwaway VM) |
| `docs/decisoes/` | ADRs: one decision per file |

## Network

| Address | Who |
|---|---|
| `10.66.0.1` | host (bridge `virbr-adlab`, capture point) |
| `10.66.0.10` | `DC01`, DC and DNS for `lab.internal` (NetBIOS `LAB`) |
| `10.66.0.11`–`.49` | members and domain-joined Linux, fixed IPs |
| `10.66.0.100`–`.199` | DHCP: attacker VM and throwaway VMs |

## Host requirements

- System KVM/libvirt (`qemu:///system`), user in the `libvirt` group (no sudo day to day).
- **Host firewall:** with a `policy drop` input chain, `virbr-adlab` needs
  `iifname "virbr-adlab" udp dport 67 accept` (DHCP only), or the VMs get no address.
  Nothing else, and no forward rule for it.
- `lab.sh isolamento` needs the Debian 13 cloud image
  ([debian-13-generic-amd64.qcow2](https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2))
  in a libvirt pool, passed as `DEBIAN_BASE=<path>`.
- Windows Server 2022 evaluation ISO, en-US (Microsoft Evaluation Center, requires
  registration) and the virtio-win 0.1.302 ISO, in a libvirt pool named `ISOs`. `lab.sh
  base` checks both against `vm/imagem.env`. The ISOs are attached **without relabeling**
  (libvirt would change their owner to `libvirt-qemu` and not always give it back); QEMU
  reads them through an ACL that `lab.sh` sets (`setfacl -m u:libvirt-qemu:r`). The
  folder needs `x` for `libvirt-qemu`.
- `xorriso` (config CD), `virt-install`, `curl`. `virt-viewer` to look at a console.
- `python3` with `venv`. Ansible and `pywinrm` come from `lab.sh deps`, not from the
  system (ADR 0010).

## Usage

```bash
./vm/lab.sh rede          # create the isolated network (once; autostart)
./vm/lab.sh pool          # create the ad-lab storage pool (once)
./vm/lab.sh isolamento    # prove the isolation (~1 min); rerun after any firewall change
./vm/lab.sh estado        # status of the lab
./vm/lab.sh base          # sealed Windows base image (~20-40 min, headless); MANTER=1 to debug
./vm/lab.sh testa-base    # thin clone check: DHCP, QEMU agent, WinRM (~5 min)
./vm/lab.sh deps          # Ansible venv (once; again if the lock changes)
./vm/lab.sh dc            # DC01 in lab.internal + "limpo" (clean) snapshot (~20 min); idempotent
./vm/lab.sh volta         # revert DC01 to the clean snapshot and boot it (~25 s)
./vm/lab.sh apaga-dc      # delete the DC01 VM, disk and snapshots
```

The Ansible account is `LAB\provisao`, the lab's provisioning account. It shows up in
enumeration and on port 5985 in captures; it is not part of any scenario.

## Status

- Stage 0 (foundation): repo, ADRs 0001–0007, isolated network tested, pool, pinned ISO.
- Stage 1 (Windows image): sealed base built entirely by script (~40 min) and checked by
  `testa-base`. ADRs 0008 (WinRM over HTTP/NTLM) and 0009 (sealed base).
- Stage 2 (DC): `DC01` in `lab.internal` (`10.66.0.10`), DNS with reverse zone,
  OUs/groups/5 generic users, no misconfiguration. From scratch ~20 min, second run
  `changed=0`, revert in ~25 s. ADRs 0010 and 0011.
- Next: capture on the bridge, then the first technique (AS-REP roasting).

## License

MIT, see [LICENSE](LICENSE). The Windows Server evaluation ISO and the virtio-win
drivers are not part of this repo and keep their own licenses.
