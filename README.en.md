<div align="center">

# 🐧 Linux SysAdmin Infrastructure in Bash

**Four Linux infrastructure labs, automated in Bash and tested against real services**

Coursework from my systems administration degree (ASIR, Spain), built and documented on virtual machines

[![CI](https://github.com/TrolleDev/Linux-Sysadmin-Bash/actions/workflows/ci.yml/badge.svg)](https://github.com/TrolleDev/Linux-Sysadmin-Bash/actions/workflows/ci.yml)
![Bash](https://img.shields.io/badge/Bash-5-4EAA25?logo=gnubash&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04-E95420?logo=ubuntu&logoColor=white)
![Debian](https://img.shields.io/badge/Debian-router-A81D33?logo=debian&logoColor=white)
[![MIT License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Versión en español](README.md)

<img src="assets/architecture.png" alt="Internet, nftables router, LAN with Samba AD, encrypted backups and RAID 1, and a DMZ with the published services">

</div>

## What it solves

A small company needs four things from its systems: one account per person, an internal network that an Internet attack cannot reach, data that can be recovered, and a broken disk that does not stop work. Each lab solves one of them with free software.

| | Lab | What it shows | Technologies | Checks |
|:---:|---|---|---|:---:|
| **01** | [**Active Directory with Samba**](labs/01-samba-active-directory) | A domain for Windows and Linux, bulk user creation, GPO, and a NAS with per-group permissions | Samba, Kerberos, LDAP, DNS, winbind | 22 |
| **02** | [**nftables DMZ**](labs/02-nftables-dmz) | A three-network router, and firewall changes that undo themselves if you lose access | nftables, SNAT, DNAT | 22 |
| **03** | [**Encrypted backups**](labs/03-duplicity-encrypted-backups) | The server creates backups that it cannot read itself, and they are restored after a disaster | Duplicity, GPG, SFTP, systemd | 19 |
| **04** | [**RAID 1 + LVM**](labs/04-raid1-lvm-recovery) | A disk failure and a hot replacement with no data loss | mdadm, LVM, ext4 | 19 |

The lab guides, script messages and comments are in Spanish.

## Tested for real

The tests do not inspect the text of the files: **they start the services and use them**. This one creates a domain controller, joins a second machine, and tries to open the NAS with and without permission:

<p align="center"><img src="assets/demo-domain.gif" width="760" alt="Full domain test: server, client, login and permissions"></p>

They have also been checked against deliberate mistakes: they fail with open permissions, a firewall without its drop policy, unencrypted backups, or a new disk that never joins the array.

```bash
git clone https://github.com/TrolleDev/Linux-Sysadmin-Bash.git
cd Linux-Sysadmin-Bash
make                # list of commands
make test-samba     # needs Docker
make test-dmz       # needs root
make test-backups   # needs duplicity, python3-paramiko and openssh-server
make test-raid      # needs root, mdadm, lvm2 and a kernel with RAID 1
```

The tests use temporary containers, network namespaces and virtual disks. They do not change your machine's configuration. GitHub Actions runs all four labs on every change.

## From class exercise to something maintainable

I first built these labs by hand in VirtualBox, during ASIR, a Spanish higher vocational degree in network systems administration. Then I reviewed them with another question in mind: *would I run this in a company?*

| | First version | Now |
|---|---|---|
| **Backups** | The decryption key was on the server being backed up | The server only has the public key |
| **Firewall** | The router accepted any connection from the Internet | Everything is blocked except what is needed |
| **DMZ** | A web server on the internal network was also published | Only DMZ servers are published |
| **Domain** | Windows 2008 R2 level, without knowing it | 2016 level, with a test that checks it |
| **RAID** | The machine had to be powered off to change the disk | The disk is replaced while the service runs |

Each guide explains its **technical decisions**, **known problems** and **limits**: what would still be missing for production.

## About this project

I did these labs during my **ASIR** degree and an **Offensive and Defensive Cybersecurity course**, with the help of official documentation and YouTube videos. The screenshots are from my own virtual machines.

## Author

**Lucas Trolle Valle** — SysAdmin · Cloud & DevOps · Cybersecurity · [@TrolleDev](https://github.com/TrolleDev)

[MIT](LICENSE) license.
