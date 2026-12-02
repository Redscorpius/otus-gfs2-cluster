output "iscsi_target_ips" {
  description = "Внешний и внутренний IP-адреса iSCSI-сервера"
  value = {
    external = yandex_compute_instance.iscsi_target.network_interface.0.nat_ip_address
    internal = yandex_compute_instance.iscsi_target.network_interface.0.ip_address
  }
}

output "gfs2_nodes_ips" {
  description = "Внешние и внутренние IP-адреса узлов кластера GFS2"
  value = {
    for node in yandex_compute_instance.gfs2_nodes :
    node.name => {
      external = node.network_interface.0.nat_ip_address
      internal = node.network_interface.0.ip_address
    }
  }
}
