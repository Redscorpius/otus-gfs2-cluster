terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.96.0"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.4.0"
    }
  }
  required_version = ">= 1.5.0"
}

#настройки провайдера
provider "yandex" {
  service_account_key_file = var.yc_service_account_key_file
  cloud_id                 = var.yc_cloud_id
  folder_id                = var.yc_folder_id
  zone                     = var.yc_zone
}

#Выбор семейства ОС
data "yandex_compute_image" "os_image" {
  family = var.vm_image_family
}

#Настройка сети
resource "yandex_vpc_network" "gfs2_net" {
  name = "gfs2-network"
}

#Настройка подсети
resource "yandex_vpc_subnet" "gfs2_subnet" {
  name           = "gfs2-subnet"
  zone           = var.yc_zone
  network_id     = yandex_vpc_network.gfs2_net.id
  v4_cidr_blocks = var.subnet_cidr
}

# Дополнительный диск iSCSI
resource "yandex_compute_disk" "iscsi_shared_disk" {
  name = "iscsi-shared-disk"
  type = var.vm_disk_type
  zone = var.yc_zone
  size = var.vm_disk_size
}

# Одна виртуальная машина с дополнительным iSCSI
resource "yandex_compute_instance" "iscsi_target" {
  name        = "iscsi-target"
  hostname    = "iscsi-target"
  platform_id = var.vm_platform_id
  zone        = var.yc_zone

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.os_image.id
      size     = var.vm_disk_size
      type     = var.vm_disk_type
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.iscsi_shared_disk.id
    device_name = "iscsi-data"
  }

  network_interface {
    subnet_id  = yandex_vpc_subnet.gfs2_subnet.id
    ip_address = "192.168.10.10"
    nat        = true
  }

  metadata = {
    ssh-keys = "${var.vm_user}:${trimspace(file(var.ssh_public_key_path))}"
  }
}

# Дополнительные диски для каждой из 3 виртуальных машин кластера GFS2
resource "yandex_compute_disk" "gfs2_node_disks" {
  count = var.gfs2_nodes_count
  name  = "gfs2-node-${count.index + 1}-extra-disk"
  type  = var.vm_disk_type
  zone  = var.yc_zone
  size  = var.vm_disk_size
}

# Три виртуальные машины для кластера GFS2
resource "yandex_compute_instance" "gfs2_nodes" {
  count       = var.gfs2_nodes_count
  name        = "gfs2-node-${count.index + 1}"
  hostname    = "gfs2-node-${count.index + 1}"
  platform_id = var.vm_platform_id
  zone        = var.yc_zone

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.os_image.id
      size     = var.vm_disk_size
      type     = var.vm_disk_type
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.gfs2_node_disks[count.index].id
    device_name = "node-extra-data"
  }

  network_interface {
    subnet_id  = yandex_vpc_subnet.gfs2_subnet.id
    ip_address = "192.168.10.1${count.index + 1}" # разные для количества указанного в var.gfs2_nodes_count (3)
    nat        = true
  }

  metadata = {
    ssh-keys = "${var.vm_user}:${trimspace(file(var.ssh_public_key_path))}"
  }
}

# Автоматическая генерация файла inventory для Ansible
resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../ansible/inventory.ini"
  content  = <<-EOT
    [iscsi]
    iscsi-target ansible_host=${yandex_compute_instance.iscsi_target.network_interface.0.nat_ip_address} internal_ip=${yandex_compute_instance.iscsi_target.network_interface.0.ip_address}

    [gfs2_nodes]
    %{for idx, node in yandex_compute_instance.gfs2_nodes~}
    ${node.name} ansible_host=${node.network_interface.0.nat_ip_address} internal_ip=${node.network_interface.0.ip_address} node_id=${idx + 1}
    %{endfor~}

    [all:vars]
    ansible_user=${var.vm_user}
    ansible_ssh_private_key_file=${var.ssh_private_key_path}
    ansible_ssh_common_args='-o StrictHostKeyChecking=no'
  EOT
}