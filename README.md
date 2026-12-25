
ZeroTier
=========

This Ansible role installs `zerotier-one` by running the upstream ZeroTier installer, after verifying its GPG signature against a pinned key fingerprint.
Depending on the provided variables this role can also authorize and configure the member in (existing) ZeroTier networks, and tell the member to join the network.
When both `zerotier_network_id` and `zerotier_api_accesstoken` are set, authorization and member configuration run on every role invocation as idempotent API upserts.
The node ID is read directly from `zerotier-cli` and no longer depends on local facts.

Forked from jakoberpf/ansible-role-zerotier, which again forked from m4rcu5nl/ansible-role-zerotier.

Requirements
------------

Technically this role has no requirements. If it's ran without any variables set it will only run the installation tasks. The following variables impact the role's behavior:

[**zerotier_network_id**](#zerotier_network_id): when set hosts are told to join this network.  
[**zerotier_api_accesstoken**](#zerotier_api_accesstoken): when set together with `zerotier_network_id`, the role authorizes and configures the member through the ZeroTier API on every run.  

The installation tasks require `curl`, `gpg` and `bash` on the target host.
GPG must support `--no-autostart`.

macOS is supported alongside Linux.
On macOS the role uses `/Library/Application Support/ZeroTier/One` as state directory, `/usr/local/bin/zerotier-cli` as CLI, and the `com.zerotier.one` launchd service.
The CLI is referenced by absolute path, so the installed custom fact does not depend on `PATH`.
The `community.general` collection must be installed on the controller, as the role uses `community.general.launchd` for service management on macOS.
The role does not escalate privileges itself, so the caller must run it with `become: true`.

Role Variables
--------------

### zerotier_gpg_url
*Type*: string  
*Default value*: `https://download.zerotier.com/contact@zerotier.com.gpg`  
*Description*: The URL the ZeroTier public key is downloaded from.  
It is defined in the role's `vars/main.yml`.

### zerotier_gpg_fingerprint
*Type*: string  
*Default value*: `74A5E9C458E1A431F1DA57A71657198823E52A61`  
*Description*: The full fingerprint of the primary key that must have signed the installer.  
It is defined in the role's `vars/main.yml`.  
The downloaded key file must contain exactly one primary key, and its fingerprint must equal this value, otherwise the installation fails.  
All GPG operations use a private temporary keyring, so the target's own GPG keyring is neither used nor modified.  
The installer is only executed after its signature has been verified by this key or one of its signing subkeys, and the signed content is what gets executed.  
Nothing is downloaded or verified when the ZeroTier binary already exists (`/usr/sbin/zerotier-one` on Linux, `/Library/Application Support/ZeroTier/One/zerotier-one` on macOS).

### zerotier_network_id
*Type*: string  
*Default value*:  
*Description*: The 16 character network ID of the network the new members should join. The node will not join any network if omitted.

### zerotier_member_register_short_hostname
*Type*: boolean  
*Default value*: `false`  
*Description*: By default `inventory_hostname` will be used to name a member in a network. If set to `true`, `inventory_hostname_short` will be used instead.

### zerotier_member_ip_assignments
*Type*: list  
*Default value*: `[]`  
*Description*: A list of IP addresses to assign this member. The member will be automatically assigned an address on the network if left out.

### zerotier_member_description
*Type*: string  
*Default value*: `""`  
*Description*: Optional description for a member.

### zerotier_api_accesstoken
*Type*: string  
*Default value*: `""`  
*Description*: The access token needed to authorize with the ZeroTier API. You can generate one in your account settings at https://my.zerotier.com/. If this is left out then the member will not be automatically authorized.

### zerotier_api_url
*Type*: string  
*Default value*: `https://my.zerotier.com`  
*Description*: The url where the Zerotier API lives. Must use HTTPS protocol.  

### zerotier_api_delegate
*Type*: string  
*Default value*: `localhost`  
*Description*: Option to delegate tasks for Zerotier API calls. This is useful in a situation where API calls can only be made from a white-listed management server, for example.

Example Playbook
----------------

```yaml
    - hosts: servers
      vars:
         zerotier_network_id: 1234567890qwerty
         zerotier_api_accesstoken: "{{ vault_zerotier_accesstoken }}"
         zerotier_register_short_hostname: true

      roles:
         - { role: m4rcu5nl.zerotier, become: true }
```

Example Inventory
----------------

```INI
    [servers]
    web1.example.com zerotier_member_ip_assignments='["192.168.195.1", "192.168.195.2"]'
    web2.example.com zerotier_member_ip_assignments='["192.168.195.3", "192.168.195.4"'
    db1.example.com zerotier_member_ip_assignments='["192.168.195.10"]'
    db2.example.com zerotier_member_ip_assignments='["192.168.195.11"]'
    db3.example.com zerotier_member_ip_assignments='["192.168.195.12"]'

    [webservers]
    web1.example.com
    web2.example.com

    [dbservers]
    db1.example.com
    db2.example.com
    db3.example.com

    [webservers:vars]
    zerotier_member_description='<AppName> webserver'

    [dbservers:vars]
    zerotier_member_description='<AppName> db cluster node'
```