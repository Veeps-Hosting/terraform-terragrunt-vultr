# compute

A Vultr virtual server plus its forward A record and IPv4/IPv6 PTR records, and optionally a
reserved IP used as the server's main IP.

## Reserved IPs (`4.2`+)

`reserved_ip = true` creates an unattached `vultr_reserved_ip` and passes it to the instance as
`reserved_ip_id`, which Vultr uses as the **main IP at create time**. The A and PTR records
follow `main_ip`, so they land on the reserved IP with no extra wiring.

Before `4.2` this variable created a reserved IP and attached it to the running instance, which
Vultr adds as a *secondary* address on the main NIC — nothing pointed at it. No leaf ever used it.

### Existing servers

The flag alone does nothing to an instance that already exists: `reserved_ip_id` is ForceNew and
is only written at create, and the module carries `ignore_changes = [reserved_ip_id]` so that
adding the flag cannot destroy and rebuild a live host.

To give an existing server a reserved IP, convert its main IP out of band and import the result:

```
curl -s -X POST https://api.vultr.com/v2/reserved-ips/convert \
  -H "Authorization: Bearer $VULTR_API_KEY" -H "Content-Type: application/json" \
  -d '{"ip_address":"<main_ip>","label":"<hostname>-reserved-ip"}'

terragrunt import 'vultr_reserved_ip.reserved_ip[0]' <reserved-ip-uuid>
```

Converting does not change the address and does not require a restart. Never leave a
`reserved_ip = true` leaf unimported: any apply in that window creates a second, unattached
reserved IP and blocks the import.

### Guardrails

- `prevent_destroy = true` on the reserved IP. A destroy, or flipping the flag back to `false`,
  fails at plan time rather than stripping a live host's main IP. Releasing an IP is a deliberate
  `terragrunt state rm` followed by `DELETE /v2/reserved-ips/<id>`.
- `reserved_ip_type` accepts `v4` only; the instance create field is `ReservedIPv4`.
- `reserved_ip_label` overrides the default label `<hostname>-reserved-ip`, for addresses that
  were converted by hand under another name.
- Never add `create_before_destroy` to the instance: two instances cannot hold one reserved IP.

Reserved IPs are region-locked and billed per IP whether attached or not.

## Reserved IPv6 (`4.3`+)

`reserved_ipv6 = true` reserves the instance's IPv6 /64 so the **allocation** survives a rebuild.

It is not the v6 equivalent of `reserved_ip`, because there is no v6 equivalent to have:
`InstanceCreateReq` carries only `reserved_ipv4`, so a reserved /64 can never be a main IP.
Attaching is the only mode Vultr offers for v6, so unlike the v4 resource this one **does** set
`instance_id` — and that is what re-attaches the subnet to the replacement instance after a
rebuild.

What you get, and what you do not:

- The /64 **prefix** survives a rebuild. The instance keeps its own RA-assigned /64 as
  `v6_main_ip`, and the reserved one comes back as a `secondary_ip`.
- The EUI-64 address inside the reserved /64 **changes**, because it derives from the new
  instance's MAC. Only the prefix is stable. Pin a static address (`<prefix>::10`) if you need
  a stable /128.
- The module's IPv6 PTR still follows `v6_main_ip`, i.e. the ephemeral address.
- **The guest OS does not configure the reserved subnet.** Vultr's router only advertises the
  ephemeral prefix, so a host with an attached reserved /64 and no netplan entry cannot use it —
  verified: the address does not answer. On this fleet that means adding a static address to
  `netplan::ethernets` in Hiera.

For an existing server, convert its current /64 and import the result, exactly as for v4:

```
curl -s -X POST https://api.vultr.com/v2/reserved-ips/convert \
  -H "Authorization: Bearer $VULTR_API_KEY" -H "Content-Type: application/json" \
  -d '{"ip_address":"<v6_network>","label":"<hostname>-reserved-ipv6"}'

terragrunt import 'vultr_reserved_ip.reserved_ipv6[0]' <reserved-ip-uuid>
```

Converting a live /64 does not change the address and does not reboot the host.

## adopt_existing

`adopt_existing = true` leaves `ssh_key_ids` and `script_id` unmanaged so the module can take
over an instance created outside it. Both are ForceNew, so managing them would rebuild the
server. Such an instance has no startup script, and a `-replace` on it boots with no bootstrap.

## attach_ssh_key

`attach_ssh_key = false` sends no `ssh_key_ids` and skips the `ssh_key` lookup, while still
attaching `startup_script`. Use it for Windows images (`os_id = "2514"`), where Vultr SSH keys
only apply to Linux/FreeBSD. It defaults to `true`, so existing leaves are unchanged. Like
`ssh_key_ids` itself, changing it on a running instance is ForceNew.

`tofu test` in this directory covers the default, the Windows and the adopted cases with a mock
provider.

## backups

`backups = "disabled"` drops the `backups_schedule` block. The provider refuses a create that
sends a schedule with backups disabled ("Backups are set to disabled please remove
backups_schedule"). Use it for plans with no automated backups, such as VX1
(`vx1-*`), where Vultr has them disabled. The default stays `"enabled"` with the schedule from
`backups_schedule_hour` / `backups_schedule_type`, so existing leaves are unchanged.

## Backup schedule day-of-week (`5.12`+)

`backups_schedule_dow` selects the weekday for `backups_schedule_type = "weekly"`.
Provider numbering, not cron's: **1 = Sunday, 2 = Monday ... 5 = Thursday, 7 = Saturday**.
The default `0` is what the Vultr API reports for every non-weekly schedule, so no
existing leaf changes when it bumps to this tag. Confirm the day after an apply by
reading `next_scheduled_time_utc` from `GET /v2/instances/<id>/backup-schedule`;
the provider does not echo it back.
