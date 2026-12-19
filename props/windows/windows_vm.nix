{ host }:
{
  domain = host.windows_vm_domain or null;
  boot_timeout = host.windows_vm_boot_timeout or 600;
}
