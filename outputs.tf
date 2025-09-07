output "vm_public_ip" {
  value = yandex_compute_instance.vm.network_interface[0].nat_ip_address
}

output "s3_bucket" {
  value = yandex_storage_bucket.bucket.bucket
}

output "ssh_hint" {
  value = "ssh ubuntu@${yandex_compute_instance.vm.network_interface[0].nat_ip_address}"
}

output "bench_command" {
  value = "sudo /usr/local/bin/disk-bench.sh && sudo tail -n +1 /var/log/disk-bench.txt"
}
