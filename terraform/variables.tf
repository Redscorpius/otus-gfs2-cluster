# --- Идентификационные данные и доступ к Yandex Cloud ---

variable "yc_service_account_key_file" {
  description = "Путь к JSON-файлу ключа сервисного аккаунта"
  type        = string
  sensitive   = true
}

variable "yc_cloud_id" {
  description = "ID облака в Yandex Cloud"
  type        = string
  sensitive   = true
}

variable "yc_folder_id" {
  description = "ID каталога в Yandex Cloud"
  type        = string
  sensitive   = true
}

variable "yc_zone" {
  description = "Зона доступности по умолчанию"
  type        = string
  default     = "ru-central1-a"
}

# --- Параметры виртуальных машин и сети ---

variable "vm_platform_id" {
  description = "Тип аппаратной платформы ВМ"
  type        = string
  default     = "standard-v3"
}

variable "vm_cores" {
  description = "Количество ядер vCPU"
  type        = number
  default     = 2
}

variable "vm_memory" {
  description = "Объем оперативной памяти в ГБ"
  type        = number
  default     = 2
}

variable "vm_core_fraction" {
  description = "Гарантированная доля vCPU (%)"
  type        = number
  default     = 20
}

variable "vm_disk_size" {
  description = "Размер загрузочного диска в ГБ"
  type        = number
  default     = 10
}

variable "vm_disk_type" {
  description = "Тип загрузочного диска"
  type        = string
  default     = "network-hdd"
}

variable "vm_image_family" {
  description = "Семейство образа операционной системы"
  type        = string
  default     = "ubuntu-2204-lts"
}

variable "vm_user" {
  description = "Имя пользователя для подключения по SSH"
  type        = string
  default     = "ubuntu"
}

variable "ssh_public_key_path" {
  description = "Путь к публичному SSH-ключу"
  type        = string
}

variable "ssh_private_key_path" {
  description = "Путь к приватному SSH-ключу для Ansible"
  type        = string
}

variable "subnet_cidr" {
  description = "Диапазон IP-адресов для подсети"
  type        = list(string)
  default     = ["192.168.10.0/24"]
}

variable "gfs2_nodes_count" {
  description = "Количество узлов кластера GFS2"
  type        = number
  default     = 3
}