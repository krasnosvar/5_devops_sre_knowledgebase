output "active_scenario" {
  description = "Provisioned incident scenario."
  value       = var.scenario
}

output "diagnostic_commands" {
  description = "Commands from 1_sysadm_sre_devops_tools to investigate this incident."
  value = {
    pending_pods     = "KUBECONFIG=${path.module}/generated/kubeconfig python3 ${local.tools_dir}/python/k8s_why_pending.py --namespace payments"
    expired_tls      = "python3 ${local.tools_dir}/python/cert_inventory.py ${path.module}/generated/certs --warn-days 30"
    oom              = "ssh -i ${replace(var.ssh_public_key_path, ".pub", "")} lab@${local.vm_ip} 'journalctl -k -b' | python3 ${local.tools_dir}/python/oom_explain.py"
    flapping_systemd = "ssh -i ${replace(var.ssh_public_key_path, ".pub", "")} lab@${local.vm_ip} 'systemctl status orders-api.service'"
  }[var.scenario]
}
